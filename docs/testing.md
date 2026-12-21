# Testing first-ci-kit with this demo

The demo is the black-box test bed for first-ci-kit: the generated GitHub
Actions workflows and GitLab pipelines run for real, and scenarios check
**which jobs ran** for a given change. Unit tests live in first-ci-kit itself;
this repo tests the generated output on real runners.

## Layout

```
tests/
  run.sh          driver: list | sync | run <scenario> <platform> | all
  lib.sh          job-name normalisation and expectation checking
  selftest.sh     offline test of lib.sh (no CI access needed)
  scenarios/*.sh  one scenario per file
dev/ci/checks.nix matrix-variant `checks` jobs (tf, shell, docs) added for testing
```

## How a scenario runs

1. The driver applies the scenario's `change()` in a temporary git worktree
   and commits it.
2. It pushes that commit to a **sandbox** repo on GitHub and/or GitLab:
   - `event=pr`: a throwaway branch plus a PR/MR targeting `main`.
   - `event=push`: the default branch (after `sync`, so history is linear).
   - `event=branch-push`: only a throwaway branch (expects no pipeline).
3. It waits for the pipeline of that commit, collects job results, normalises
   job names so both platforms compare equal, and checks `expect`.

Sandbox repos exist because push scenarios and PRs would otherwise spam and
mutate the real `main`. Throwaway branches are deleted afterwards.

### Job name normalisation

| Platform | Raw name | Normalised |
|---|---|---|
| GitHub (reusable workflow) | `cluster_control-plane_dev / plan` | `cluster_control-plane_dev_plan` |
| GitHub (matrix) | `checks (tf)` | `checks_tf` |
| GitLab (component) | `cluster_control-plane_dev_plan` | unchanged |
| GitLab (matrix) | `checks: [tf, tf]` | `checks_tf` |

### Expectations

Each line in a scenario's `expect=( ... )` is `<kind> <regex>` against
normalised names:

| Kind | Passes when |
|---|---|
| `ran` | at least one job matches and all matches succeeded |
| `idle` | no matching job succeeded or failed (absent or skipped) |
| `variant-skipped` | a matrix job ran but its guard skipped the work |

Variant skipping looks different per platform and the driver detects both:
GitHub skips the step (`if:` on the step), GitLab exits 0 early and prints
`No changes for variant <name>, skipping.`

An empty `expect=()` means "no pipeline should appear".

## One-time sandbox setup (manual)

1. Create an empty GitHub repo and an empty GitLab project, for example
   `terlar/first-ci-kit-demo-sandbox` on both. Keep `main` protected on
   GitLab (the workflow rules require a protected MR target or the default
   branch).
2. Enable Actions on GitHub. Allow `main` force-pushes for the account that
   runs the driver (the `sync` step force-pushes).
3. Authenticate `gh` against github.com and `glab` against gitlab.com. The
   driver needs `gh`, `glab`, `jaq`, `git` and `bash`.
4. Provide whatever the pipelines need to run `tofu`: nothing for the local
   backend used here.

```bash
export SANDBOX_GITHUB=terlar/first-ci-kit-demo-sandbox
export SANDBOX_GITLAB=terlar/first-ci-kit-demo-sandbox
tests/run.sh sync                 # seed sandbox main with the current HEAD
tests/run.sh run 01-single-component-pr github
tests/run.sh all                  # everything, both platforms
```

`sync` must be re-run whenever the generated CI files change, so the sandbox
runs the code under test. Run `tests/selftest.sh` any time; it needs no access.

## Scenario catalogue

Implemented (`tests/scenarios/`):

| Scenario | Feature under test |
|---|---|
| 01 single component PR | `changes.paths`, deploy skipped on PR |
| 02 shared module PR | shared path triggers every job |
| 03 docs-only PR | no terraform job; only the docs variant |
| 04 two stacks PR | union of change groups |
| 05 sibling prefix PR | glob anchoring (`control-plane-extra` must not match) |
| 06 deep file PR | `/**` depth |
| 07 feature branch, no PR | no pipeline without PR/MR |
| 08 push to default branch | plan + deploy for changed component only |
| 09 variant: tf only | matrix variants, per-variant `changes.paths` |
| 10 variant: shared path | shared path runs every variant |
| 11 variant: glob edge | `**/*.sh` nested file, shared `glob_to_regex` on both backends |

Backlog, in rough priority order (not implemented yet):

- **Event edge cases**
  - Push with several commits: the diff covers the full `before..after` range.
  - First push of a new branch (`before` is all zeros). GitLab falls back to
    running everything; pin what GitHub does.
  - Delete-only change: GitHub filters deletes (`--diff-filter=d`), GitLab
    `rules:changes` does not. Known divergence; decide and pin it.
- **Ordering and failure**
  - Cross-stack `needs` on push: `control-plane` plan waits for the `vpc` deploy.
  - Same change on a PR: no deadlock, because the needs are `optional`.
  - `stg` starts only after all `dev` jobs finish; a failing dev job skips `stg`.
  - Broken HCL in one component: only that plan fails, the summary job is red,
    unrelated components still run.
- **Artifacts**: the plan from the plan job is the one applied by deploy.
- **Static**
  - CI job that fails when the generated files drift from `dev/ci`.
  - Golden count: 26 plan + 26 deploy jobs per platform.
- **Features the demo does not use yet** (each needs a small addition to
  `dev/ci` first): `runAlways` job, `forceRunAll` and `workflow_dispatch`,
  `triggers.onDemand` and `schedule`, `github-actions.changes.extraPaths`,
  `changesKey` sharing, per-backend `enable = false`, step blocks, new-branch
  and zero-SHA runs of the variant guard.

## Adding a scenario

Copy a file in `tests/scenarios/`. Define `desc`, `event`, `change()` (use
`bump <path>` to append a harmless unique line, or create files) and `expect`.
`tests/run.sh list` shows what is registered.

## Known gaps and assumptions (not verified yet)

- The driver and scenarios have **not been run against real GitHub or GitLab**.
  The expectations are derived from the generated workflows, so a first run is
  likely to need small corrections (job names, timing, stg dependency on dev).
  `tests/selftest.sh` and `bash -n` pass.
- GitLab matrix jobs run on `nixos/nix` because the default `alpine` image has
  no `git`, and the variant guard needs it. Without git the guard fails safe and
  runs every variant, which would hide bugs. If `sed`/`grep` are missing from an
  image the guard also fails safe.
- Scenario 08 force-pushes the sandbox default branch, so run it alone.
