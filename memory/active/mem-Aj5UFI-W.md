---
id: mem-Aj5UFI-W
title: Fork pull requests here show CI as action_required until the maintainer approves the run
tags:
  - ci
  - github-actions
  - pull-requests
  - fork
author: Zeb Mikula
source: memory_propose
proposed_at: 2026-11-29T15:48:42.845Z
intent: propose
---
Pull requests opened from a fork (for example the `wiggly-sheets` fork of vorssaint-utils) get a workflow run with status `completed` and conclusion `action_required`. That is GitHub's first-time-contributor approval gate, not a failing check and not a missing workflow.

When checking whether a fork PR is ready, read the run's conclusion before reporting CI as broken. `statusCheckRollup` stays empty and `mergeStateStatus` stays `BLOCKED` while the run waits for approval, so `BLOCKED` alone does not mean review failed. The contributor cannot approve the run; only someone with write access to the upstream repository can. Verify local results with the build.sh suites and say CI awaits maintainer approval.
