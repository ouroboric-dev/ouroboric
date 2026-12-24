# Operator config of the task tracker

This folder holds your own config for [`scripts/beads.sh`](../../beads.sh). Git ignores everything here except this
README. Never commit a config ([invariant 9](../../../AGENTS.md#invariants)).

You need one only to change a default. Copy [`../examples/beads.json`](../examples/beads.json) to `beads.json` here,
change the values, and remove the keys you do not need. The header of `scripts/beads.sh` lists the keys, their
defaults and the environment variable that overrides each one.
