---
description: Remind agent to make commits small and reviewable
---

Break this work down into incremental commits on top of each other.
We don't want anything too small, but we don't want one mega commit either.
We want to prioritize each commit shipping incremental work that is reviewable.

For projects that build, each commit should at minimum build.

Any changes that would confuse a human reviewer that only serve the purpose of meeting requirements below can be ignored.

Ideally tests should pass for each commit.
