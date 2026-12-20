---
title: "A mirror of the CI base images in the organisation's own registry"
status: proposed
date: 2026-12-20
related: [../../../standards/one-way-in.md, 2026-12-12-one-way-in-design.md]
style: direction
---

# A mirror of the CI base images in the organisation's own registry

| | |
| --- | --- |
| **Author** | Claude Code (Sonnet 5.5), asked by the founder on 2026-12-20 |
| **Within** | the company level: `OU-WI-05` and the CI of every repo |
| **Engineering specs** | none here: each piece in §6 gets its own change proposal |
| **Process** | tier 3, [spec-driven development](../../4-ways-of-working/spec-driven-development.md) |

Each choice is marked. **Decided** is the founder's, in §7. The rest is **Proposed**, with its reason.

## 1. Summary

- **The problem:** a CI job's own image (`container: image:`) is pulled before any step runs, so no cache helps. Docker
  Hub refused those pulls, so `OU-WI-05` moved the images to the AWS public registry. That registry now refuses some
  of them too: `toomanyrequests: Data limit exceeded` (gleipnir `test` and midgard-react shard 3, 2026-12-20).
- **The proposal:** copy each base image, by digest, to a package of the organisation on `ghcr.io`, and point every
  `container: image:` at the copy. A pull then comes from GitHub's own registry, to a GitHub-hosted runner.
- **The digest does not change,** so the pin of `OU-WI-05` stays the same. Only the host in front of it changes, as it
  did for the move to AWS.
- **One workflow keeps the copies.** A list of images in one file, a `make` target that copies the missing ones, a
  workflow that runs the target on a change to the list and once a week.

## 2. What is known

- The images in use are the `golang` image (nine repos, one digest) and the `node` image (midgard-react). Their pins
  are also in three `Containerfile`s of the realms.
- `nidavellir-go` still names `docker.io/library/golang`. A test of that repo requires `ci.yml` and its Containerfile
  to name the same image, so the move needs both changed together.
- Caching with `actions/cache` is in place for modules, builds and hook environments. It cannot hold a job image.

## 3. What is not known, and must be checked first

These decide the proposal. Each is a short experiment, before any change to a repo.

1. **Does a pull from `ghcr.io` fail under load?** GitHub documents no pull limit for a public package pulled from its
   own runners. The experiment: pull the golang copy from 20 jobs at once and read the logs.
2. **Can a job pull without a login?** A public package needs none (decided in §7). The experiment checks it, with
   the organisation's package settings as they are.
3. **Does the copy keep the digest?** `skopeo copy --all` and `docker buildx imagetools create` keep the manifest
   digest; a pull and a push does not always. The experiment compares the digests.

## 4. Options

| Option | For | Against |
| --- | --- | --- |
| **A. A mirror on `ghcr.io` (proposed)** | no limit documented for this path; the digest and the pins stay; no secret | one more workflow to keep; the organisation must allow public packages |
| **B. Log in to the source registry in CI** | no mirror | a secret in every repo; `OU-WI-05` says a repo does not log in to Docker Hub to get around the limit |
| **C. Save the image as a tarball in `actions/cache`** | no new registry | a `container:` job cannot use it: the job would have to start its own container, and `OU-WI-03` allows only `make` in a step |
| **D. A pull-through registry that we run** | full control | a service to run and pay for |

## 5. The proposal in detail

1. **The list.** `standards/ci-images.yaml` in this repo names each image: the source (`public.ecr.aws/docker/library/golang`),
   the tag, the digest and the name of the copy (`ghcr.io/ouroboric-dev/mirror/golang`). It is the one home of the
   base-image pins for CI; `OU-WI-05`'s "each service version has one home" applies.
2. **The copy.** `make mirror-images` copies each image of the list that the mirror lacks, by digest. It never
   overwrites a tag. The workflow `mirror-images.yml` runs it on a change to the list and weekly.
3. **The use.** `container: image:` in every `ci.yml` is the copy, at the digest. `check-repos.sh --check images`
   fails an image that is not on the mirror's host, and a digest that is not on the list.
4. **The standard.** `OU-WI-05` names the mirror, not AWS, as the source for a CI job's image. A repo outside the
   organisation keeps the AWS rule.
5. **A bump takes two pull requests.** The first adds the new digest to the list. When it merges, the workflow
   copies the image. The second changes `container: image:` in the CI files. The workflow runs only on `main`
   and on a schedule, never on a pull request, so no unreviewed change can push to the registry.
6. **Failure is plain.** A digest that the mirror lacks fails the job with "manifest unknown". The fix is the
   first pull request, or a run of the workflow.

## 6. Pieces of work, in order

1. The three experiments of §3, with their logs, in the journal.
2. The list and `make mirror-images`, with a test that fakes the registry.
3. The workflow, and the first copy.
4. `OU-WI-05` and `check-repos.sh --check images`, with their tests.
5. One pull request per repo that changes the image, nidavellir-go with its Containerfile and its test.

## 7. Decisions

- **Decided 2026-12-20:** the scope is the `ouroboric-dev` organisation only. A repo outside it keeps the AWS rule
  of `OU-WI-05`, and is not checked for the mirror.
- **Decided 2026-12-20:** the packages are public. A job pulls with no login, so a `ci.yml` changes only its image
  line. Each new package is set to public once by a founder, because GitHub makes a new package private.
- **Decided 2026-12-20:** a bump takes two pull requests (§5, point 5), and the workflow also runs weekly to repair a
  gap.
