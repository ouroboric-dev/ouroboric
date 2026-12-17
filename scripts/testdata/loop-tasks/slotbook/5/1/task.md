# Loop task `slotbook/5`, version 1: the frozen task `slotbook-T005`

A frozen task for the loop experiments (design 5.2). It is the fifth task of the plan of `slotbook` version 1, with the four
tasks before it landed in the project. It holds text only: no solution is held here, and none is to be.

| | |
| --- | --- |
| Task id, version | `slotbook/5`, 1 |
| Brief | `loop-tasks/slotbook/1/instruction.md`, SHA-256 `aa16fba7e605545db877bc0dccd5a873c4305ab0c999fe73d7ddd8f42f107c68` |
| Task of the plan | `slotbook-T005`: POST /api/free and POST /api/next |
| Layer | `repos/api` (the Go API leaf, realm `helheim-go`), size M |
| Depends on | `slotbook-T003`, `slotbook-T004`: landed before the cells start |
| Named test | `repos/api/internal/httpapi/free_next_test.go: TestFreeAndNextRoutes` |

## How it differs from `slotbook/1`

The plan, the spec and the replayed upstream nodes are those of `slotbook` version 1, with three mechanical changes made by
the freeze (`experiment-freeze.py --realms --describe-contracts`), because the realms moved on after that plan was written:
the realm versions the spec pins are the versions the realm store holds now; each task's contract gets an `info.description`
(the realm's contract check fails one without); and each contract keeps the template's `GET /api/healthz` route (the
pointer-contract gate blocks a task that removes it). The task text and criteria below are the plan's, unchanged.

The project a cell starts from has `slotbook-T001` to `slotbook-T004` landed. They were landed once, by the baseline model
of the experiment, as the setup of the frozen task: each cell resumes from that one project, so every cell starts from the same
code. That setup is part of the frozen task and not a cell: it is not scored, and a cell's active time and harness repairs are
counted from the point where the setup ended. The code of those four tasks stays in the operator's frozen project, outside
every repository; what is repeatable is the replay up to the plan, not the landing of the four tasks.

## Roles of the runs

Implementer: a local model through OpenCode. Reviewers (spec compliance, simplicity, quality): Claude Code `sonnet`, hosted, on
a subscription. A run of this task is therefore not fully local, and the reviewer is a constant across the arms of an
experiment. The planner and the other upstream steps are replayed from the freeze: a real Claude Code planner wrote them
once, when the source run was made, and they are scripted afterwards.

## The task text

```text
Add routes "POST /api/free" and "POST /api/next" in internal/httpapi, and replace openapi.yaml with the full contract below.
Order of checks: route and method (404, 405); body size (413, wins over a bad parameter); parameters (400); parse sheet; 422 when the sheet has faults; compute.
Parameters: date must be given exactly once and be a real date in the form YYYY-MM-DD. Messages: missing or empty "date is required" (an empty value counts as missing); repeated "date must be given once"; not real or wrong form "date must be a real date as YYYY-MM-DD". minutes (next only): missing "minutes is required"; repeated "minutes must be given once"; otherwise it must match ^[1-9][0-9]*$ and be a multiple of 15 from 15 to 540, else "minutes must be a multiple of 15 from 15 to 540". When several are bad, report the date first. Other query parameters are ignored. Parse the number safely (no overflow panic).
free answers 200 {"date": D, "free": ["HH:MM-HH:MM", ...]} using sheet.Free with ranges as strings; free is [] never null. next answers 200 {"date": D, "start": "HH:MM" or null} using sheet.Free and sheet.Next. 422 body is {"faults": [...]} only. The contract test checks the three routes and their statuses.
```

### Acceptance criteria

- free: empty sheet gives 200 {"date":D,"free":["09:00-18:00"]}; a full date gives "free":[]; touching bookings leave no free range between them
- next: booking 09:00-10:00 with minutes=60 gives start "10:00"; a full date gives {"start":null} with 200; minutes=15 and 540 are accepted
- 400 {"error":...} with the exact messages for date missing, repeated, empty or not real (2026-02-30, 2026-3-1) and for minutes missing, repeated or not a multiple of 15 from 15 to 540 (0, 10, 555, 15.5, -15, abc, empty); the date is reported first
- A faulty sheet with good parameters gives 422 {"faults":[...]} with no free field; a faulty sheet with a bad parameter gives 400; 65537 bytes with date=bad gives 413
- GET on these paths gives 405 with Allow: POST; openapi.yaml lists exactly the three routes with their statuses

The checks of the leaf's ladder run on the attempt (static, unit, tdd, contract, deps, security, authz and integration), and
then the three reviewers (spec compliance, simplicity, quality). The task lands when they pass.

## Why this task

- It is a Go leaf with no UI, as the experiment's design asks (7a).
- Its input is large: the whole of `internal/httpapi` and `internal/sheet` of four tasks, plus the contract and the reviewers'
  findings, so an attempt reads far more than the first task of the plan does, and the window of the model matters.
- It has a named test and a precise text, with the order of the checks and the exact messages of every fault.
