---
title: Urd
status: accepted
date: 2026-12-11
related: [../README.md, ../../docs/1-company/design/2026-12-11-tree-and-standards-design.md]
style: spec
---

# Urd: the record and the council

In the myth, the gods hold council at Urd's well each day. The three Norns water the tree from it, so it does not
rot. In Ouroboric, Urd is the record and the council: ledgers, approvals, decisions and exceptions.

## Where Urd lives

| Place | What |
| --- | --- |
| `standards/urd/` (central) | how a decision is recorded; who approves which approval point; `exceptions.yaml` |
| `docs/6-journal/` (each company) | the company's decisions and lessons |
| `docs/2-engineering/changes/` (each product) | each change's proposal, delta and tasks |
| `.factory/runs/<id>/` (each L1) | each run's ledger and approvals |

The journal stays in `docs/6-journal/`. It is a record, not a standard. This folder says how records are kept.
The records stay where they are made.

## OU-UR-01 (MUST) An exception is a record with an owner and an end

Tightens: none

An exception lives in `standards/urd/exceptions.yaml`, at the level that owns the rule. It has these fields:

| Field | Meaning |
| --- | --- |
| `id` | the exception's ID, such as `EX-2026-001` |
| `rule` | the ID of the rule it excuses |
| `scope` | the repos it covers |
| `what` | the deviation |
| `why` | the reason |
| `approved_by` | the person who approved it |
| `date` | the day it was approved |
| `expires` | the day it ends |

A check that finds a deviation passes only when an unexpired exception covers that repo and that rule. An
exception at a lower level can't excuse a rule from a higher one.
