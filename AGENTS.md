# Agent instructions

## End-of-task housekeeping (required for every agent)

- Before marking a task complete, preserve intended changes through the repository's normal commit, push and review workflow. Verify the remote contains the work; retain open PR branches, unique commits, uncommitted changes, and any checkout still needed for review or another agent. Never force-delete or discard uncertain work.
- Stop only task-owned test servers and processes. Remove task-owned temporary containers, networks and disposable volumes using their project-specific teardown; never prune shared Docker resources or touch real data, shared services, deployment resources or another agent’s workspace.
- Remove one-off helper scripts, scratch files, temporary fixtures, generated build/test artifacts, temporary downloads and task-local dependencies that are no longer needed. Keep intentionally maintained, tracked, referenced or reusable scripts and evidence required for review. Do not remove unrelated ignored or untracked files.
- Remove your own disposable Git worktree only after verifying it is clean, inactive and all meaningful commits are safely retained remotely; delete a task branch only when its work is merged or otherwise safely retained and no review depends on it. Use normal non-forced Git housekeeping. Never remove the primary checkout, long-lived branches, or another agent's worktree.
- If a task cannot be safely cleaned, leave the affected resources in place and explain why. Include a short cleanup summary in your final handoff, listing resources removed and anything intentionally retained. The coordinating agent checks this for each subagent, including failed or cancelled tasks.
