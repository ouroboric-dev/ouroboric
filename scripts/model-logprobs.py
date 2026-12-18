#!/usr/bin/env python3
"""Cheap before/after check that two model entries behave alike: capture token log-probabilities, then compare.

  model-logprobs.py capture --models FILE --model NAME --prompts FILE --out FILE [--url URL] [--max-tokens 32] [--load]
  model-logprobs.py compare --a FILE --b FILE [--json]

capture asks the operator's model server (llama-server through ygg-models.sh) each prompt of a fixed prompt file
(scripts/testdata/logprob-prompts.json) at temperature 0 with a fixed seed, through /v1/chat/completions with logprobs
and top_logprobs 5. For each prompt it records the generated tokens, each token's logprob and top-5 alternatives, and
the first token's top-5. The capture holds the model entry name, the sha256 of the prompts file and the server's
reported model and build fields (the response's `model` and `system_fingerprint`, and `build_info` of /props).
The URL is --url, else the one `ygg-models.sh --models FILE status` prints. The tool never loads a model unless
--load is given (then it runs `ygg-models.sh load NAME` first); without --load, a server whose loaded model is not
NAME is an error. FILE (the models list) is only passed to ygg-models.sh, never read or printed here. YGG_MODELS_SH
replaces the ygg-models.sh beside this script (the test does). Every request names the model (the router needs it). The chat template is left alone, so the 32 tokens
may be the start of the thinking; --no-think sends enable_thinking false (it fails on a server whose preset sets a
reasoning effort).

compare reads two captures of the same prompts (it refuses different prompts hashes) and prints, for a reader who
does not know KLD:
  first-token agreement   in how many prompts both models would pick the same first token. Higher is closer.
  identical outputs       in how many prompts the whole greedy output (up to --max-tokens tokens) is the same text.
  first-token KL          how far B's spread of likely first tokens is from A's: 0 means the same spread, larger
                          means B reshuffles probability more. Mean over prompts. Unit: nats.
  mean |d chosen logprob| for A's chosen first token, how much B's logprob differs from A's, in nats (0.1 nat is
                          about a 10 percent relative change in that token's probability). Mean over prompts;
                          taken over the prompts where B's top-5 also holds A's token.

THIS IS A CHEAP APPROXIMATION. The server returns only the 5 likeliest tokens at each step, so the KL here is
computed over the tokens both top-5 lists share, with each list renormalised to sum to 1 over them. It is not the
full-vocabulary KLD that `llama-perplexity --kl-divergence-base` produces, it ignores everything outside the top 5,
and it looks at the first token only. Use it to see whether two builds are close, or clearly not, not for a
precise number. Exit 0 done; 1 a capture failed; 2 bad usage or captures that cannot be compared.
"""
import argparse
import hashlib
import json
import math
import os
import subprocess
import sys
import urllib.error
import urllib.request

SEED = 1234
TOP = 5
TIMEOUT = 600


class Fail(Exception):
    pass


def models_sh():
    return os.environ.get("YGG_MODELS_SH") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "ygg-models.sh")


def sh(models, *args):
    p = subprocess.run([models_sh(), "--models", models, *args], capture_output=True, text=True, timeout=1800)
    return p.returncode, (p.stdout + p.stderr).strip()


def post(url, body):
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        return json.load(r)


def get(url):
    try:
        with urllib.request.urlopen(url, timeout=30) as r:
            return json.load(r)
    except (urllib.error.URLError, ValueError, OSError):
        return {}


def load_prompts(path):
    raw = open(path, "rb").read()
    doc = json.loads(raw)
    items = doc.get("prompts") if isinstance(doc, dict) else doc
    if not isinstance(items, list) or not items:
        raise Fail("the prompts file must hold a non-empty list under \"prompts\"")
    for i, p in enumerate(items):
        if not isinstance(p, dict) or not isinstance(p.get("id"), str) or not isinstance(p.get("text"), str):
            raise Fail(f"prompt {i} needs a string id and a string text")
    return hashlib.sha256(raw).hexdigest(), items


def alts(entry):
    return [{"token": a["token"], "logprob": a["logprob"]} for a in (entry.get("top_logprobs") or [])][:TOP]


def cmd_capture(a):
    digest, prompts = load_prompts(a.prompts)
    if a.load:
        rc, out = sh(a.models, "load", a.model)
        if rc != 0:
            raise Fail(f"ygg-models.sh load {a.model} failed: {out.splitlines()[-1] if out else rc}")
    url = a.url
    if not url:
        rc, out = sh(a.models, "status")
        if rc != 0 or not out.startswith("running on "):
            raise Fail(f"the model server is not running ({out or 'no output'}); start it or pass --url")
        head, _, loaded = out.partition(", loaded: ")
        url = head[len("running on "):]
        if not a.load and loaded.strip() != a.model:
            raise Fail(f"the server has {loaded.strip() or 'none'} loaded, not {a.model}; pass --load to load it")
    url = url.rstrip("/")
    props = get(url + "/props")
    server = {"build_info": props.get("build_info"), "model_path": props.get("model_path")}
    results = []
    for p in prompts:
        body = {"model": a.model, "messages": [{"role": "user", "content": p["text"]}], "temperature": 0, "seed": SEED,
                "max_tokens": a.max_tokens, "logprobs": True, "top_logprobs": TOP, "stream": False}
        if a.no_think:
            body["chat_template_kwargs"] = {"enable_thinking": False}
        try:
            resp = post(url + "/v1/chat/completions", body)
            content = resp["choices"][0]["logprobs"]["content"]
        except (urllib.error.URLError, OSError, KeyError, IndexError, TypeError, ValueError) as e:
            raise Fail(f"prompt {p['id']}: no usable logprobs from the server ({e})")
        if not content:
            raise Fail(f"prompt {p['id']}: the server returned no tokens")
        server["model"] = resp.get("model")
        server["system_fingerprint"] = resp.get("system_fingerprint")
        toks = [{"token": t["token"], "logprob": t["logprob"], "top": alts(t)} for t in content]
        results.append({"id": p["id"], "tokens": toks, "first_top": toks[0]["top"],
                        "text": "".join(t["token"] for t in toks)})
    doc = {"tool": "model-logprobs/1", "model_entry": a.model, "prompts_sha256": digest, "seed": SEED,
           "max_tokens": a.max_tokens, "thinking": not a.no_think, "server": server, "results": results}
    with open(a.out, "w") as f:
        json.dump(doc, f, indent=1)
    print(f"captured {len(results)} prompts of {a.model} to {a.out}")


def renorm_kl(top_a, top_b):
    """KL(A || B) over the tokens both top-5 lists hold, each renormalised over them; None when they share none."""
    da = {t["token"]: math.exp(t["logprob"]) for t in top_a}
    db = {t["token"]: math.exp(t["logprob"]) for t in top_b}
    shared = [t for t in da if t in db]
    if not shared:
        return None
    sa = sum(da[t] for t in shared)
    sb = sum(db[t] for t in shared)
    kl = 0.0
    for t in shared:
        p, q = da[t] / sa, db[t] / sb
        if p > 0:
            kl += p * math.log(p / q)
    return max(kl, 0.0)


def compare(a, b):
    if a["prompts_sha256"] != b["prompts_sha256"]:
        raise Fail("the captures used different prompt files (sha256 differs); capture both from the same file")
    ids_a, ids_b = [r["id"] for r in a["results"]], [r["id"] for r in b["results"]]
    if ids_a != ids_b:
        raise Fail("the captures hold different prompt ids")
    rows = []
    for ra, rb in zip(a["results"], b["results"]):
        ta, tb = ra["tokens"][0], rb["tokens"][0]
        in_b = next((t["logprob"] for t in rb["first_top"] if t["token"] == ta["token"]), None)
        rows.append({"id": ra["id"], "first_a": ta["token"], "first_b": tb["token"],
                     "first_agree": ta["token"] == tb["token"], "identical": ra["text"] == rb["text"],
                     "kl": renorm_kl(ra["first_top"], rb["first_top"]),
                     "dlogprob": None if in_b is None else abs(in_b - ta["logprob"])})
    kls = [r["kl"] for r in rows if r["kl"] is not None]
    dls = [r["dlogprob"] for r in rows if r["dlogprob"] is not None]
    mean = lambda xs: sum(xs) / len(xs) if xs else None
    return {"a": a["model_entry"], "b": b["model_entry"], "prompts": len(rows),
            "first_token_agree": sum(r["first_agree"] for r in rows),
            "identical_outputs": sum(r["identical"] for r in rows),
            "max_tokens": [a.get("max_tokens"), b.get("max_tokens")],
            "mean_first_token_kl_top5": mean(kls), "kl_prompts": len(kls),
            "mean_abs_dlogprob_chosen": mean(dls), "dlogprob_prompts": len(dls),
            "server_a": a.get("server"), "server_b": b.get("server"), "rows": rows}


def fmt(x):
    return "n/a" if x is None else f"{x:.4f}"


def render(c):
    n = c["prompts"]
    out = [f"A = {c['a']}   B = {c['b']}   ({n} prompts)",
           f"A server: {json.dumps(c['server_a'])}", f"B server: {json.dumps(c['server_b'])}", "",
           "NOTE: a cheap approximation. The server gives only the 5 likeliest tokens per step, so the KL below is",
           "computed over the tokens both top-5 lists share (each renormalised to sum to 1), for the first token only.",
           "It is not the full-vocabulary KLD of llama-perplexity --kl-divergence-base.", "",
           f"first-token agreement : {c['first_token_agree']}/{n}  (prompts where A and B pick the same first token; higher = closer)",
           f"identical outputs     : {c['identical_outputs']}/{n}  (prompts where the whole greedy text, up to {c['max_tokens'][0]} tokens, is the same)",
           f"first-token KL (top-5): {fmt(c['mean_first_token_kl_top5'])} nats, mean over {c['kl_prompts']} prompts "
           "(0 = B spreads probability like A; larger = B reshuffles it more; approximation)",
           f"mean |d chosen logprob|: {fmt(c['mean_abs_dlogprob_chosen'])} nats, over {c['dlogprob_prompts']} prompts "
           "(how much B's logprob for A's chosen first token differs; 0.1 is about a 10% relative change)", "",
           "| prompt | A first | B first | same first | same output | KL | d logprob |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for r in c["rows"]:
        out.append(f"| {r['id']} | {r['first_a']!r} | {r['first_b']!r} | {'yes' if r['first_agree'] else 'no'} | "
                   f"{'yes' if r['identical'] else 'no'} | {fmt(r['kl'])} | {fmt(r['dlogprob'])} |")
    return "\n".join(out)


def cmd_compare(a):
    docs = []
    for p in (a.a, a.b):
        try:
            docs.append(json.load(open(p)))
            docs[-1]["results"], docs[-1]["prompts_sha256"], docs[-1]["model_entry"]
        except (OSError, ValueError, KeyError) as e:
            raise Fail(f"{p} is not a capture ({e})")
    c = compare(*docs)
    print(json.dumps(c, indent=1) if a.json else render(c))


def main(argv):
    ap = argparse.ArgumentParser(description="capture and compare token logprobs (a cheap approximation, not full-vocab KLD)")
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("capture")
    c.add_argument("--models", required=True)
    c.add_argument("--model", required=True)
    c.add_argument("--prompts", required=True)
    c.add_argument("--out", required=True)
    c.add_argument("--url")
    c.add_argument("--max-tokens", type=int, default=32)
    c.add_argument("--load", action="store_true")
    c.add_argument("--no-think", action="store_true", help="send enable_thinking=false (fails on a server whose preset sets a reasoning effort)")
    c.add_argument("--think", action="store_true", help=argparse.SUPPRESS)
    k = sub.add_parser("compare")
    k.add_argument("--a", required=True)
    k.add_argument("--b", required=True)
    k.add_argument("--json", action="store_true")
    a = ap.parse_args(argv)
    try:
        (cmd_capture if a.cmd == "capture" else cmd_compare)(a)
    except Fail as e:
        print(f"model-logprobs: {e}", file=sys.stderr)
        return 2 if a.cmd == "compare" else 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
