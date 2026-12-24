# Ouroboric

Ouroboric (ouroboric.dev) builds open factories that improve themselves: for software, companies,
and in time research and art. This repository is the company umbrella. Start with the
[charter](1-company/charter.md).

## The map

<!-- diagram: assets/diagrams/ouroboric-map.d2 -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/diagrams/rendered/ouroboric-map.dark.svg">
  <img alt="Ouroboric map: the founder approves direction in the Asgard realm (readiness checklist, kickstart graph later); Yggdrasil, the agentic factory, contains Odin, Jormungandr, Gleipnir, Havamal, Voluspa (the graph library, which gives Odin its graphs), the realms (Midgard and Helheim in v0, Jotunheim and Muspelheim later), the Asgard realm, and Ginnungagap (later), which creates realms, all honouring the Gungnir contract, with Ratatoskr, Norns and Bragi later; beside Yggdrasil stand the three wells: Urd (the record and the council), Mimir (the benchmarks, an unlisted submodule) and Hvergelmir (the guardrails); the Asgard realm kickstarts and the other realms build companies and products, whose lessons and benchmarks feed back into Ouroboric" src="assets/diagrams/rendered/ouroboric-map.svg">
</picture>

The names come from Norse myth; the [naming and mythology record](7-branding/story/naming-and-mythology.md) tells the story behind each one, and its
[long-term map](7-branding/story/naming-and-mythology.md#glossary) shows what comes after v0.

## Contents

| Folder | What's there |
| --- | --- |
| [`1-company/`](1-company/charter.md) | charter, roadmap, budget, legal, readiness, [repositories](1-company/repos.md) |
| [`2-engineering/`](2-engineering/plans/) | implementation plans, and how to [set up a Linux host](2-engineering/host-setup.md) and [use the task tracker](2-engineering/task-tracker.md) |
| [`4-ways-of-working/`](4-ways-of-working/spec-driven-development.md) | the processes: [spec-driven development](4-ways-of-working/spec-driven-development.md), [diagrams](4-ways-of-working/diagrams.md) |
| [`5-research/`](5-research/README.md) | company-level research |
| [`6-journal/`](6-journal/README.md) | the journey: challenges, solutions, results |
| [`7-branding/`](7-branding/README.md) | the Ouroboric story, identity, voice, prompts |

The [repositories](1-company/repos.md) page lists every repo in the `ouroboric-dev`
organisation and where it sits in the tree. The products are submodules under
[`products/`](../products/): clone with `--recurse-submodules`.

The rules that bind every product live in [`standards/`](../standards/README.md), at the top of this repo:
the [docs standard](../standards/docs.md), the [writing styles](../standards/writing.md), and the three wells.
