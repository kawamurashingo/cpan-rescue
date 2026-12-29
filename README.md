# CPAN Rescue

**English** | [日本語](README.ja.md)

## Software Longevity

We want today’s software to run on systems from 20 years ago and still work 20 years from now. CPAN Rescue helps the next maintainer repeat a test, understand why a change was made and ship a release. Each project documents which environments it has tested.

[Read the seven principles](https://cpan-rescue.com/docs/software-longevity.html) · [Original Japanese essay](Software-Longevity.md)

## Join CPAN Rescue

[Join the offline recovery pilot with one CPAN release](docs/preservation.md)

🌐 **Website:** https://cpan-rescue.com

**Infrastructure status:** [**Latest session handoff / how to resume (2026-11-22)**](docs/cpan-testers/HANDOFF-2026-11-22.md) · [日本語](docs/cpan-testers/HANDOFF-2026-11-22.ja.md).

**Want to contribute test reports?** [Become a CPAN Tester on FreeBSD / Proxmox →](docs/cpan-testers/README.md).

**CPAN Rescue grows maintainers by maintaining real software.**

> **New here?** [Make your first CPAN Rescue contribution →](FIRST_CONTRIBUTOR.md)  
> No PAUSE account or CPAN release experience required. The smallest first task takes about 30–60 minutes.

Many useful CPAN distributions need maintenance. At the same time, becoming an open-source maintainer has a surprisingly high barrier to entry.

CPAN Rescue connects these two problems.

Contributors learn maintenance by working on real distributions: investigating current state, reproducing bugs, adding regression tests, improving CI and metadata, evaluating downstream impact, preparing releases, and eventually taking stewardship when appropriate.

The project still rescues abandoned and under-maintained Perl distributions, but adoption is not the primary goal.

**The goal is to create more maintainers.**

## How it works

CPAN Rescue uses real maintenance work as a path into stewardship.

A contributor does not need to adopt a distribution or make a long-term commitment in order to participate. Responsibility grows only when the contributor wants it and has enough context to take it on safely.

The maintainer path and responsibility policy are documented in [MAINTAINER_PATH.md](MAINTAINER_PATH.md) and tracked in [#28](https://github.com/kawamurashingo/cpan-rescue/issues/28):

1. **Explorer** — investigate a candidate, reproduce a problem, or document the current state.
2. **Contributor** — add a regression test, focused bug fix, CI repair, or metadata improvement.
3. **Release Contributor** — help prepare and validate release artifacts, downstream tests, and post-release results.
4. **Co-maintainer** — share ongoing maintenance responsibility with an experienced maintainer.
5. **Maintainer / Steward** — independently maintain and release a distribution when appropriate.

This is a path, not a ranking. Stopping after any stage is a valid contribution.

## Why real maintenance?

Maintenance is a skill that is difficult to learn from toy projects.

A maintainer needs to learn how to:

- understand existing behavior before changing it;
- distinguish upstream failures from regressions;
- write focused regression tests;
- preserve compatibility;
- work with upstream authors and existing users;
- understand CPAN/PAUSE ownership and release mechanics;
- build and inspect the actual distribution artifact;
- assess downstream impact;
- use CPAN Testers and downstream testing as release feedback;
- make conservative decisions when many other distributions depend on the code;
- hand responsibility to another maintainer when circumstances change.

CPAN Rescue provides real distributions where those skills can be learned with review and bounded responsibility.

## Good first maintenance

The first contribution should be small enough to understand and finish without accepting ownership of a distribution.

Good first maintenance tasks may include:

- verifying the current CPAN release and source baseline;
- reproducing and documenting a known problem;
- adding regression coverage for existing behavior;
- repairing or adding conservative CI;
- inspecting generated metadata;
- testing a release tarball in a clean environment;
- running and classifying downstream tests.

The first contributor-friendly tasks are now ready. **If you want to try real CPAN maintenance, start with one of these:**

- [#37 — Verify Log::Any::Adapter::Screen on modern Perl](https://github.com/kawamurashingo/cpan-rescue/issues/37) — beginner, about 30–60 minutes; no PR required.
- [#33 — Reconstruct the Log::Any::Adapter::Screen 0.141 release baseline](https://github.com/kawamurashingo/cpan-rescue/issues/33) — Explorer, about 1–3 hours.
- [#34 — Establish a conservative Perl CI matrix](https://github.com/kawamurashingo/cpan-rescue/issues/34) — Contributor, about 1–3 hours for someone comfortable with GitHub Actions.
- [#39 — Inspect one CPAN Rescue candidate for modern testability](https://github.com/kawamurashingo/cpan-rescue/issues/39) — Explorer, about 1–2 hours.

To take a task, comment on the issue that you would like to work on it. No PAUSE account, adoption commitment, or promise to become a maintainer is required. Questions are expected, and maintainer review/mentoring is part of the task.

The task-design work is tracked in [#29](https://github.com/kawamurashingo/cpan-rescue/issues/29), and the first end-to-end external-contributor experiment is tracked in [#36](https://github.com/kawamurashingo/cpan-rescue/issues/36).

These are real maintenance tasks, not simulated exercises. Each has a concrete outcome, a validation method, clear responsibility boundaries, and a reviewer or mentoring path.

## Responsibility and handoff

Becoming a maintainer should not mean accepting an indefinite obligation.

CPAN Rescue treats maintenance as stewardship rather than permanent ownership. Contributors should be able to increase responsibility gradually, and maintainers should be able to hand responsibility to someone else cleanly.

The concrete mentoring, responsibility-boundary, review, and handoff policy is documented in [MAINTAINER_PATH.md](MAINTAINER_PATH.md) and tracked in [#30](https://github.com/kawamurashingo/cpan-rescue/issues/30).

For high-impact distributions, especially XS modules or distributions high in the CPAN River, mentoring and review should become more conservative as potential downstream impact increases.

## Impact

CPAN Rescue began by demonstrating that conservative rescue work can be carried through to real upstream and CPAN outcomes.

Current results:

- **1 upstream PR merged**
- **1 additional upstream PR awaiting review**
- **2 distributions adopted**
- **1 post-adoption maintenance release published to CPAN**
- **Devel::CallChecker 0.010 released under `SHINGO` after own-suite, metadata, signature, and downstream validation**
- **Devel::CallChecker stewardship covers a low-level XS compatibility module with a historical adoption snapshot of 13 direct and 81 direct-or-indirect CPAN dependents**
- Regression coverage added without unnecessary production-code changes

These results now serve a second purpose: the rescue workflow is becoming a practical curriculum that can be taught and handed to other maintainers.

### Upstream reports

**2026-12-30 · [HTTP::Tiny #42](https://github.com/Perl-Toolchain-Gang/HTTP-Tiny/issues/42)** — We reported two failed connections to badssl.com in the HTTP::Tiny 0.096 test suite with certificate verification disabled. We proposed testing with a local TLS server. We have not reproduced the failures or identified the cause. [CPAN Testers](https://www.cpantesters.org/cpan/report/891f0976-ef90-11f1-9b44-c3246815d11a)

## Active rescues

This table is the working task board. **Start with “Next action”**: it should say exactly what can be done next. “Waiting for” means there is no useful action until that event happens.

| Distribution | State | Next action | Waiting for | Tracking |
| --- | --- | --- | --- | --- |
| Dist::CheckConflicts | Adoption requested; upstream PR open | When PAUSE or upstream responds, confirm permissions or address PR feedback; then establish the conservative release baseline | PAUSE adoption/co-maint response and/or upstream review of [PR #13](https://github.com/doy/dist-checkconflicts/pull/13) | [#1](https://github.com/kawamurashingo/cpan-rescue/issues/1) |
| Log::Any::Adapter::Screen | Adopted | Follow repository-maintenance guidance, then decide the next maintenance change | Response/guidance on [upstream issue #5](https://github.com/perlancar/perl-Log-Any-Adapter-Screen/issues/5) | [#2](https://github.com/kawamurashingo/cpan-rescue/issues/2) |
| Devel::CallChecker | Released 0.010 | Monitor post-release results; investigate only if a regression appears | — | [#3](https://github.com/kawamurashingo/cpan-rescue/issues/3) |
| DBD::ODBC | Adopted by WHINDS; collaboration pending | Wait for Wesley Hinds' maintenance/release direction; if welcomed, upstream the focused DBIXS compatibility fix and contribute CI only where it complements existing upstream work. Revisit sustainability/funding in [#40](https://github.com/kawamurashingo/cpan-rescue/issues/40) after learning what support the current maintainer wants | Wesley Hinds' response | [#25](https://github.com/kawamurashingo/cpan-rescue/issues/25), [#40](https://github.com/kawamurashingo/cpan-rescue/issues/40) |
| Dist::Zilla::Plugin::MetaProvides family | Candidate | Start with the core distribution; reproduce its baseline and define downstream validation before moving to Package → Class → FromFile | — | [#27](https://github.com/kawamurashingo/cpan-rescue/issues/27) |

### How to use this board

When resuming CPAN Rescue work, pick a row with a concrete **Next action** and no unresolved **Waiting for** dependency. The tracking issue holds investigation details and evidence; this README should stay short and answer only: **where are we, what do we do next, and what are we waiting on?**

## First completed stewardship example

On 2026-09-15, CPAN Rescue reached its first two successful adoptions:

- **Log::Any::Adapter::Screen** — PERLANCAR agreed to transfer the first-come indexing permission to `SHINGO`.
- **Devel::CallChecker** — PAUSE admin Neil Bowers transferred the first-come indexing permission to `SHINGO` after reviewing a maintenance plan that explicitly accounts for its CPAN River position.

`Devel::CallChecker` is a low-level compatibility layer around Perl call-checker APIs used by XS code. At adoption time, PAUSE admin Neil Bowers identified 13 direct dependent distributions and 81 distributions relying on it directly or indirectly.

Before 0.010, direct dependents were exercised against the release candidate across representative Perl versions, with zero candidate regressions relative to the reviewed 0.009 baselines. Devel::CallChecker 0.010 was released on 2026-09-19 and successfully indexed by PAUSE.

This workflow — baseline reconstruction, conservative changes, artifact validation, downstream testing, release, and post-release review — is the kind of real stewardship experience CPAN Rescue aims to make teachable.

## What makes a good incubation distribution?

A useful distribution for maintainer incubation should have real maintenance value while allowing responsibility to be divided into understandable steps.

Good candidates typically have several of these characteristics:

- Existing downstream users or reverse dependencies
- Long periods without maintenance or an explicit `ADOPTME` status
- A stable, useful API worth preserving
- A focused bug, missing regression coverage, CI problem, or metadata issue
- Work that can be split into contributor-sized tasks
- A scope small enough to understand and test thoroughly
- Evidence of continued use, such as active downstream distributions or OS packages
- A CPAN River position whose downstream impact can be understood and tested responsibly
- A plausible path from supervised contribution to independent stewardship

Not every rescue candidate needs to become an adoption candidate, and not every contributor needs to become its maintainer.

## Maintenance workflow

The existing conservative maintenance workflow remains the technical foundation:

1. Identify a distribution with active downstream users and weak or missing maintenance.
2. Confirm the current CPAN release, source repository, reverse dependencies, and maintainer status.
3. Reproduce the problem and understand existing behavior before changing anything.
4. Prefer a small first contribution: regression test, focused bug fix, CI repair, or metadata cleanup.
5. Run the full test suite on a current Perl release and document the Perl version and test environment.
6. Assess CPAN River position and plan downstream testing proportional to potential impact.
7. Submit an upstream PR, or request adoption when the distribution is explicitly available for adoption and someone is ready for stewardship.
8. Before releases, test direct dependents when practical; use developer releases for significant or compatibility-sensitive changes.
9. After releases, review CPAN Testers results and investigate regressions before proceeding further.
10. Document enough of the work that another maintainer can understand and eventually inherit it.

## Maintenance and mentoring principles

- Preserve existing APIs and behavior unless a change is clearly justified.
- Prefer small, reviewable patches over broad rewrites.
- Add regression tests for behavioral fixes.
- Distinguish existing upstream failures from regressions introduced by a patch.
- Keep temporary investigation and CI experiments out of upstream PRs.
- Document what was tested and on which Perl version.
- Treat adoption as an ongoing maintenance responsibility, not a badge.
- Do not use adoption count as a success metric.
- Avoid adopting more distributions than available maintainers can responsibly support.
- Give contributors meaningful work before asking for ownership.
- Make responsibility explicit and bounded.
- Treat mentoring and review as part of maintenance work.
- Make handoff a normal part of stewardship.
- Treat CPAN River position as part of release risk.
- For high-impact distributions, test direct dependents against proposed releases and use developer releases for significant changes.
- Review CPAN Testers results after releases and investigate downstream regressions promptly.

## Rescue dashboard

The Active rescues table remains the canonical distribution dashboard. Each tracking issue should keep a `**Status:**` line near the top and record ownership/adoption state, upstream links, testing evidence, downstream impact, release details, and the next concrete action.

The rescue dashboard answers **what needs maintenance**.

The maintainer path answers **who can learn to maintain it, and what responsibility they are ready to take next**.

## Measuring success

CPAN Rescue will continue to record technical outcomes such as:

- upstream PRs merged;
- distributions adopted;
- maintenance releases published;
- bugs and regressions fixed;
- reverse dependencies benefiting from maintained distributions;
- downstream compatibility results.

But the primary long-term question is now:

**Are more people becoming capable, confident maintainers?**

As the incubation model develops, the project should also track:

- contributors completing real maintenance tasks;
- contributors participating in release validation;
- co-maintainers joining distributions;
- new maintainers making independent releases;
- stewardship successfully handed from one maintainer to another.

These should describe experience and responsibility, not create a contributor leaderboard.

## Current project-development priorities

Completed foundations: [#28 — maintainer path](https://github.com/kawamurashingo/cpan-rescue/issues/28), [#29 — good-first-maintenance tasks](https://github.com/kawamurashingo/cpan-rescue/issues/29), and [#30 — mentoring and handoff policy](https://github.com/kawamurashingo/cpan-rescue/issues/30).

1. [#36 — Run the first external-contributor incubation cycle](https://github.com/kawamurashingo/cpan-rescue/issues/36): validate the full journey from finding a task through review and a maintenance record.
2. [#50 — Reproduce the MetaProvides 2.002004 baseline in CI](https://github.com/kawamurashingo/cpan-rescue/pull/50): review the draft CI work and its evidence before deciding whether it is ready to merge; keep author-tooling modernization separate in [#49](https://github.com/kawamurashingo/cpan-rescue/issues/49).
3. Continue existing rescue work conservatively while using it to validate the incubation model.
4. Turn the proven maintenance-release workflow into reusable contributor documentation.
5. [#40 — Explore sustainable maintenance and funding for DBD::ODBC](https://github.com/kawamurashingo/cpan-rescue/issues/40): start with maintainer consent and actual maintenance needs.
6. [#41 — Build a high-impact CPAN rescue and sustainability portfolio](https://github.com/kawamurashingo/cpan-rescue/issues/41): maintain a sourced shortlist and promote candidates only when there is a bounded first task.

## Sustainable maintenance

Growing maintainers also means making maintenance sustainable after someone takes responsibility.

For infrastructure distributions with significant downstream or production use, volunteer effort alone may not always provide enough continuity, compatibility testing, review capacity, or emergency maintenance. CPAN Rescue can therefore also explore grants, recurring sponsorship, fiscal hosting, and other ways to fund shared maintenance capacity while preserving maintainer-led technical governance.

DBD::ODBC is the first concrete case being explored. [Issue #40](https://github.com/kawamurashingo/cpan-rescue/issues/40) tracks the discussion, beginning with maintainer consent, current maintenance needs, production-user evidence, CI/compatibility requirements, and whether a small funding pilot would be useful.

The aim is not to turn every rescue into a funded project. It is to learn when funding is appropriate and how it can reduce single-person dependency without creating sponsor control or adding unreasonable obligations to maintainers.

## Goal

**Make maintaining CPAN worth doing — and make becoming a maintainer achievable.**
