#!/usr/bin/env python3
"""The stand-in model server of the pi smoke (scripts/ygg-smoke-pi.sh, pi adapter PI-T08).

It plays the two faces of the shared model server, with made-up replies, no model and no GPU. Python standard library
only; run it as `python3 -I standin.py`.

  the gate (--gate-port): what the sandbox reaches on the model network. It answers `POST /v1/chat/completions` as the
      model gate in front of llama-server does, and refuses everything else with 403: a method or path other than that,
      a body that is not one JSON object, a `model` that is not --model.
  the router (--router-port): what the operator's machine reaches on 127.0.0.1, as Odin does before a run.
      `GET /models` lists the model as loaded, `POST /models/load` says ok, and `GET /counts` is this script's own:
      what the gate saw (below). It is never on the gate's port.

The reply to a chat request depends on the last message of the conversation:
  - the last message is not a tool's, and the request lists a tool named `ygg_submit`: one call of `ygg_submit` with
    {"output": <the document of --submit-file>};
  - the last message is a tool's (the session went on after its submit): the text "the output is submitted", and the
    session is counted as `after_tool`: an adapter whose `terminate` works never sends that request;
  - the request lists no `ygg_submit`: the text "no ygg_submit tool", and the session is counted as `no_submit_tool`.
It answers as an event stream when the request says `"stream": true`, else as one JSON object.

A session is told by the text of its first user message, so the requests of one conversation are one session. The
counts, as JSON: {"model", "total", "refused", "sessions": [{"id", "requests", "last_roles", "tools", "streams",
"fields", "after_tool", "no_submit_tool"}]}, with the sessions in the order of their first request.
"""
import argparse
import hashlib
import json
import signal
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BODY = 8 << 20
USAGE = {"prompt_tokens": 120, "completion_tokens": 20, "total_tokens": 140}


class State:
    def __init__(self, model, submit):
        self.model, self.submit = model, submit
        self.lock = threading.Lock()
        self.sessions = {}  # id -> record, in insertion order
        self.refused = 0

    def refuse(self):
        with self.lock:
            self.refused += 1

    def note(self, body):
        """Counts one accepted chat request and returns what to answer: 'call', 'done' or 'none'."""
        msgs = body.get("messages") if isinstance(body.get("messages"), list) else []
        first = next((m for m in msgs if isinstance(m, dict) and m.get("role") == "user"), {})
        text = first.get("content")
        sid = hashlib.sha256((text if isinstance(text, str) else json.dumps(text, sort_keys=True)).encode()).hexdigest()[:12]
        tools = [t.get("function", {}).get("name") for t in body.get("tools") or [] if isinstance(t, dict)]
        last = msgs[-1].get("role") if msgs and isinstance(msgs[-1], dict) else None
        answer = "done" if last == "tool" else ("call" if "ygg_submit" in tools else "none")
        with self.lock:
            s = self.sessions.setdefault(sid, {"id": sid, "requests": 0, "last_roles": [], "tools": [], "streams": [],
                                               "fields": sorted(body), "after_tool": False, "no_submit_tool": False})
            s["requests"] += 1
            s["last_roles"].append(last)
            s["tools"] = tools
            s["streams"].append(bool(body.get("stream")))
            s["after_tool"] = s["after_tool"] or answer == "done"
            s["no_submit_tool"] = s["no_submit_tool"] or answer == "none"
        return answer

    def counts(self):
        with self.lock:
            return {"model": self.model, "total": sum(s["requests"] for s in self.sessions.values()),
                    "refused": self.refused, "sessions": list(self.sessions.values())}


def message(answer, submit):
    if answer == "call":
        call = {"id": "call_standin_1", "type": "function",
                "function": {"name": "ygg_submit", "arguments": json.dumps({"output": submit})}}
        return {"role": "assistant", "content": None, "tool_calls": [call]}, "tool_calls"
    return {"role": "assistant", "content": "the output is submitted" if answer == "done" else "no ygg_submit tool"}, "stop"


def make_gate(state):
    class Gate(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.0"  # the connection closes after the reply: no length is needed for a stream

        def log_message(self, *_):
            pass

        def send(self, code, body, ctype="application/json"):
            data = body if isinstance(body, bytes) else json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def deny(self, code, why):
            state.refuse()
            self.send(code, {"error": why})

        def do_GET(self):
            self.deny(403, "the gate answers POST /v1/chat/completions only")

        do_PUT = do_DELETE = do_PATCH = do_GET

        def do_POST(self):
            if self.path != "/v1/chat/completions":
                return self.deny(403, "the gate answers POST /v1/chat/completions only")
            try:
                n = int(self.headers.get("Content-Length", ""))
                if not 0 <= n <= MAX_BODY:
                    raise ValueError
                body = json.loads(self.rfile.read(n))
                if not isinstance(body, dict):
                    raise ValueError
            except ValueError:
                return self.deny(400, "the body is not one JSON object")
            if body.get("model") != state.model:
                return self.deny(403, "the model is not the allowed one")
            msg, finish = message(state.note(body), state.submit)
            if not body.get("stream"):
                return self.send(200, {"id": "chatcmpl-standin", "object": "chat.completion", "created": 0, "model": state.model,
                                       "choices": [{"index": 0, "message": msg, "finish_reason": finish}], "usage": USAGE})
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()

            def chunk(delta, reason=None, usage=None):
                c = {"id": "chatcmpl-standin", "object": "chat.completion.chunk", "created": 0, "model": state.model,
                     "choices": [] if usage else [{"index": 0, "delta": delta, "finish_reason": reason}]}
                if usage:
                    c["usage"] = usage
                self.wfile.write(b"data: " + json.dumps(c).encode() + b"\n\n")

            chunk({"role": "assistant", "content": ""})
            if msg.get("tool_calls"):
                call = msg["tool_calls"][0]
                chunk({"tool_calls": [{"index": 0, "id": call["id"], "type": "function",
                                       "function": {"name": call["function"]["name"], "arguments": ""}}]})
                chunk({"tool_calls": [{"index": 0, "function": {"arguments": call["function"]["arguments"]}}]})
            else:
                chunk({"content": msg["content"]})
            chunk({}, finish)
            chunk(None, usage=USAGE)
            self.wfile.write(b"data: [DONE]\n\n")

    return Gate


def make_router(state):
    class Router(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.0"

        def log_message(self, *_):
            pass

        def send(self, code, body):
            data = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.path == "/models":
                return self.send(200, {"object": "list", "data": [
                    {"id": state.model, "object": "model", "status": {"value": "loaded", "failed": False}}]})
            if self.path == "/counts":
                return self.send(200, state.counts())
            self.send(404, {"error": "not found"})

        def do_POST(self):
            if self.path == "/models/load":
                return self.send(200, {"success": True})
            self.send(404, {"error": "not found"})

    return Router


def main():
    ap = argparse.ArgumentParser(description="the stand-in model server of the pi smoke")
    ap.add_argument("--model", default="standin")
    ap.add_argument("--router-port", type=int, default=8080)
    ap.add_argument("--gate-port", type=int, default=8089)
    ap.add_argument("--submit-file", required=True, help="the JSON document the model submits")
    ap.add_argument("--bind", default="0.0.0.0")
    a = ap.parse_args()
    with open(a.submit_file, encoding="utf-8") as f:
        submit = json.load(f)
    state = State(a.model, submit)
    gate = ThreadingHTTPServer((a.bind, a.gate_port), make_gate(state))
    router = ThreadingHTTPServer((a.bind, a.router_port), make_router(state))
    for srv in (gate, router):
        srv.daemon_threads = True
        threading.Thread(target=srv.serve_forever, daemon=True).start()
    print(json.dumps({"router": router.server_address[1], "gate": gate.server_address[1]}), flush=True)
    stop = threading.Event()
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda *_: stop.set())
    stop.wait()
    return 0


if __name__ == "__main__":
    sys.exit(main())
