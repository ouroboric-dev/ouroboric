"""The order of an experiment's cells (loop experiments design §5.8): a seeded block randomization.

    plan_cells(spec, reuse=frozenset())   one block per repeat, every arm with a cell left in that block once, in a
                                          random order that the seed fixes; arms in `reuse` are left out

A block finishes before the next begins, so drift (the GPU's temperature, other load) does not fall on one arm. The
order inside a block comes from random.Random(f"{seed}:{repeat}") over the arms sorted by name, so it does not
depend on how the spec lists them. A reused arm is shuffled with the rest and then dropped, so the others keep the
order they would have had.
"""
from __future__ import annotations

import random
from dataclasses import dataclass

from experiment_spec import Spec


@dataclass(frozen=True)
class Cell:
    arm: str
    repeat: int
    position: int


def plan_cells(spec: Spec, reuse=frozenset()) -> list:
    blocks = max(spec.repeats.values())
    cells = []
    for repeat in range(blocks):
        arms = sorted(name for name, n in spec.repeats.items() if n > repeat)
        random.Random(f"{spec.seed}:{repeat}").shuffle(arms)
        cells.extend((arm, repeat) for arm in arms if arm not in reuse)
    return [Cell(arm, repeat, position) for position, (arm, repeat) in enumerate(cells)]
