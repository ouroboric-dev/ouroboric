#!/usr/bin/env python3
"""A fake llama-server for model-logprobs.test.sh: canned OpenAI-style logprobs, no model.
  fake-logprobs-server.py VARIANT PORTFILE     VARIANT a or b; the chosen port is written to PORTFILE.
Like a router-mode llama-server, it answers HTTP 400 to a request with no "model". Variant b differs from a for prompts that contain "Go": another first token; and for "Python": the same first
token with other logprobs. Every request body is appended to PORTFILE.requests."""
import http.server
import json
import math
import sys

variant, portfile = sys.argv[1], sys.argv[2]


def top(pairs):
    return [{"token": t, "logprob": math.log(p)} for t, p in pairs]


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def reply(self, doc):
        b = json.dumps(doc).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        self.reply({"build_info": "fake-" + variant, "model_path": "/models/fake.gguf"})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        open(portfile + ".requests", "a").write(json.dumps(body) + "\n")
        if not body.get("model"):
            self.send_response(400)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        text = body["messages"][0]["content"]
        n = body["max_tokens"]
        first = [("The", 0.5), ("A", 0.3), ("An", 0.1), ("It", 0.05), ("One", 0.03)]
        if variant == "b" and "Go" in text:
            first = [("A", 0.5), ("The", 0.3), ("An", 0.1), ("It", 0.05), ("One", 0.03)]
        elif variant == "b" and "Python" in text:
            first = [("The", 0.4), ("A", 0.35), ("An", 0.1), ("It", 0.05), ("One", 0.03)]
        content = []
        for i in range(n):
            alts = first if i == 0 else [("x", 0.9), ("y", 0.05), ("z", 0.02), ("w", 0.02), ("v", 0.01)]
            content.append({"token": alts[0][0], "logprob": math.log(alts[0][1]), "top_logprobs": top(alts)})
        self.reply({"model": "fake.gguf", "system_fingerprint": "b-" + variant,
                    "choices": [{"logprobs": {"content": content}}]})


s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(portfile, "w").write(str(s.server_address[1]))
s.serve_forever()
