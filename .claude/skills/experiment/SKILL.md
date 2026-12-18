---
name: experiment
description: Use when the operator wants to compare setups of a factory loop (a model, a quant, a context size, the loop's attempts or reviewers) on one frozen task. Interviews them into an experiment.yaml, then drives the experiment scripts and records the result in Mimir.
---

# Run a loop experiment

This skill calls the scripts of this repo. It never reimplements one, never computes a score by hand and never writes
into Mimir except through `scripts/experiment-record.py`. The design is in yggdrasil's
`docs/1-product/design/2026-12-17-loop-experiments-design.md`; the rules of the method are in Mimir's `results/METHOD.md`.

## 1. Interview, then write `experiment.yaml`

Ask one question at a time. You need: the question the experiment answers, the frozen task (id and version, from Mimir's
`loop-tasks/`), the baseline (the operator's current setup) and each arm. For each arm, only what differs: its weights, engine,
harness or reasoning layer, and its `entry:` in the operator's model list. Say when an arm differs in more than one layer: the
result will not say which change mattered. Fast mode (one cell for each arm, verdicts marked `screening:`) is for a first look;
full mode needs 6 baseline cells and 3 for each other arm. Ask for the weights file and put its sha256 in `weights_sha256`
**before** any cell runs. Keep the spec and the weights outside any committed folder until the experiment is recorded.

## 2. Check, smoke, run

1. `scripts/experiment.py plan --spec experiment.yaml` prints the seeded order of the cells. Show it.
2. `scripts/experiment-smoke.py --spec experiment.yaml --models MODELS.yaml` loads each arm's candidate once. Read each line:
   `FAIL` stops the experiment; `DOES NOT FIT` is reported and not scored (pass `--allow-not-fit` only if the operator says so).
3. `scripts/experiment.py run --spec experiment.yaml --out DIR --weights WEIGHTS.yaml --models MODELS.yaml`. It asks before
   it reuses baseline cells of an earlier experiment: relay that question, never answer it yourself.

Ask the operator when: the run asks whether to reuse a baseline; the smoke ends in `FAIL`; the baseline passes fewer than 2 of 3
cells (exit 1); a cell stops for a reason that is not a result (a stop the scripts do not name).

## 3. Score and report

`scripts/experiment.py report --spec experiment.yaml --out DIR --weights WEIGHTS.yaml` writes `DIR/report.md`. Quote its
verdicts as they are: a `screening:` verdict is not a finding, and an inconclusive KPI is not evidence of equality. If cells are
few, say so and offer `scripts/experiment.py extend --out DIR --repeats N`, then run again.

## 4. Diagnose and retro

`scripts/experiment.py diagnose --spec experiment.yaml --out DIR --weights WEIGHTS.yaml` writes `DIR/diagnostics.json` (noise
floor, power, saturation, order, weight dominance, confounding); read it, do not estimate.

The retros cost what the operator's `retrospective` role costs: ask the operator before you run them. Run
`python3 -I scripts/experiment-retro.py --experiment DIR --config FACTORY.yaml --out RETRO_DIR --dry-run` first (the config is the
operator's, with `roles.retrospective` and the libraries `jormungandr` and `havamal`; `RETRO_DIR` must not exist), then without
`--dry-run`. It makes the blind copy and runs Retro A (the factory's) and Retro B (the method's) through `ygg run`; `--retro a|b`
runs one. Neither reads the experiment folder: they read `RETRO_DIR/copy`, which holds each cell's record with the causes of its
harness repairs, its ledger and its implementer transcripts, with blind arm labels and no model, operator or path. The output
is `RETRO_DIR/a/retro-a.json` and `RETRO_DIR/b/retro-b.json`; the script prints their paths. Show them as they are; a suggestion
drawn from a `screening:` result is a hypothesis to test. If the script says a name is still in a file, fix the cause.
`scripts/experiment-retro-copy.py DIR COPY_DIR` makes the copy alone.

## 5. Record

Ask the operator before recording. Then `python3 -I scripts/experiment-record.py --mimir MIMIR_CHECKOUT DIR`, in a branch of
Mimir, and Mimir's own check (`check-results.sh` in its `scripts/` folder) there. A record is never rewritten; a mistake is a new experiment that names the old one.
