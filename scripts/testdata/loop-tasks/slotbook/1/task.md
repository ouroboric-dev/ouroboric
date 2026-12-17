# Loop task `slotbook`, version 1: the frozen task `slotbook-T001`

A frozen task for the loop experiments (design 5.2). It holds the brief that a real planner turned into a plan, and the
one task of that plan that a cell builds. No solution is held here, and none is to be: only text.

| | |
| --- | --- |
| Task id, version | `slotbook`, 1 |
| Brief | `instruction.md`, SHA-256 `aa16fba7e605545db877bc0dccd5a873c4305ab0c999fe73d7ddd8f42f107c68` |
| Task of the plan | `slotbook-T001`: Sheet parser: line faults |
| Layer | `repos/api` (the Go API leaf, realm `helheim-go`), size M |
| Depends on | nothing: it is the first task of the plan, which is where a cell resumes |
| Named test | `repos/api/internal/sheet/parse_test.go: TestParseLineFaults` |

## The plan the task comes from

A planner on Claude Code (sonnet) ran the `software` graph on the brief: design, spec, conformance, the UI design of the
one page, the plan and the reuse review. The plan has six tasks, `slotbook-T001` to `slotbook-T006`: the sheet parser's
line faults, its overlap check, the free ranges and the next slot, the API server with `POST /api/check`, the routes
`free` and `next`, and the wall-screen page. Everything before the tasks is replayed from the planner's own outputs, so
every cell of an experiment starts from the same plan, and no cell pays for it.

## The task text

```text
Create package internal/sheet (module api, import api/internal/sheet). Pure code, no I/O, one pass, no recursion, never panics on any bytes (NUL, huge lines).
Types: Booking{Date string; Start, End int (minutes since midnight); Line int} (the name is checked and dropped); Fault{Line int; Message string}.
Func Parse(sheet []byte) (bookings []Booking, faults []Fault). Faults is a non-nil empty slice when none, in line order.
Split at LF; remove one CR before the LF; a final line end starts no further line; lines count from 1. Ignore a line that is empty, holds only spaces and tabs, or whose first character is #.
Booking line: DATE SP START-END SP NAME. DATE is dddd-dd-dd, START and END are dd:dd. NAME is the rest of the line; remove its trailing spaces.
First fault per line only, in this order: (1) format: shape wrong, a tab or second space where one space belongs (rest after a separator begins with space or tab), name part missing, or line not valid UTF-8; (2) date: not a real calendar date; (3) time: hour 00-23 and minute 00/15/30/45 else the time fault, then end must be after start; (4) hours: start >= 09:00 and end <= 18:00; (5) name: 1 to 60 Unicode code points after trimming trailing spaces. Messages (exact): format "line must be a date, a time range and a name, separated by single spaces"; date "date is not a real calendar date"; time "time must be HH:MM on a quarter of an hour" then "end must be after start"; hours "booking must be within 09:00 and 18:00"; name "name must be 1 to 60 characters"; overlap "overlaps the booking on line N". A line with a fault is not a booking. Overlap is added in the next task; here no overlap check. Never put a name in a fault.
```

### Acceptance criteria

- A valid line gives a booking and no fault; empty, space/tab-only and lines starting with # are ignored; a line with
  leading spaces before # is not a comment
- Format fault for a tab or second space at a separator, a missing name, a bad shape or invalid UTF-8; 2026-02-30
  gives the date fault
- 10:10-11:00 and 25:00-26:00 give the time fault; 11:00-10:00 and 11:00-11:00 give 'end must be after start';
  08:45-10:00 and 17:00-18:15 give the hours fault; 09:00-18:00 gives none
- A 60-code-point name (also multi-byte) is valid, 61 gives the name fault; only the first fault of a line is reported
  and no message holds the name
- CRLF and LF give the same line numbers; a final line end starts no extra line

The named test is `repos/api/internal/sheet/parse_test.go: TestParseLineFaults`. The checks of the leaf's ladder run
on the attempt: static, unit, tdd, contract, deps, security, authz and integration, and then the three reviewers (spec
compliance, simplicity, quality). The task lands when they pass.

## Why this task

- A pure Go package with no I/O, so the code needs no service (the ladder's integration check starts the leaf's
  database by itself). It is the first task of the plan, with nothing before it to land.
- It has a named test and a precise text, so the checks can decide whether an attempt is right, and the reviewers have a
  text to compare it with.
- It is not trivial. The text has many small rules that a model can get wrong: the order of the faults (the first one
  only),
  the exact messages, a tab or a second space at a separator, a comment that has a space before the `#`, a name counted
  in code points and not bytes, bytes that are not UTF-8, CRLF line ends, and a last line end that starts no line. A
  first attempt can miss one, and the criteria are not met until it is fixed. Whether a local model does is not known
yet.
- It is not large: one package, one function and two types.
- It is a Go leaf with no UI: the experiment's first frozen task asks for that (design 7a).

## What a scripted thaw showed

A thaw of the frozen task, with every role scripted and the implementer's session writing a correct parser at its second
session (the first one is the freeze's pause), ended with `slotbook-T001` done in one attempt and the run paused at
`slotbook-T002`, as the freeze is meant to. The free phase (the replay up to the pause) took 130 seconds of active time.
The thaw of the task took 258 seconds of wall time and 202 seconds of active time: that is the cost of the check ladder,
the three scripted reviewers and the landing, with no model time. A cell with a local model adds its sessions to that.
The ledger of the thaw starts with the frozen ledger, unchanged, and no upstream node ran again.

## How it was made

`scripts/experiment-frozen-task.sh` of the Ouroboric umbrella makes the frozen folder: a source run with a real
planner (its outputs are the `source-outputs/` folder beside the brief, in the umbrella's `scripts/testdata/loop-
tasks/`),
`scripts/experiment-freeze.py` (a replay that pauses at each task), and the free phase. `--source-outputs` makes the
folder
again, at no cost, from the outputs alone.
