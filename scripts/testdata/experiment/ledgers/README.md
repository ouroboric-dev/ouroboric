# Ledgers that Odin wrote

Each folder holds `ledger.jsonl` and `metrics.json`, the output of `ygg view metrics RUN --json`, of the same made-up run: one
task, whose implementer gives an answer that Odin refuses, repairs it, and passes its reviewer in the second attempt.

| Folder | Odin | Places |
| --- | --- | --- |
| `before-endpoints` | 333ad48 | `local/q` for the implementer, `openrouter/maker/q` for the reviewer |
| `endpoints` | 06481e6 | `q` at `home` (not paid) and at `rack` (paid) |

`../../pi/ledger.jsonl` is that of one session of `pi` at `stand-in`, by Odin 06481e6 too.

The engine of that Odin wrote the lines, driven by a Go test with its scripted agent, whose sessions were given the names of
a program, a model and an endpoint. No program, no server and no gateway ran, so the later run has no cost. In
`metrics.json`, the path of the test's temporary folder is `/made-up`. The ledgers are as Odin wrote them.
