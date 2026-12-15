---
name: handoff
description: Rewrites specs/STATUS.md from the repo's real state, then writes a short structured status report of the current SDLC step for the owner to forward to an outside reviewer (another AI session, a teammate or a client). Covers the step, files and commits, check results, decisions needed and open risks. Use at the end of any step when the user asks for a handoff or summary for review.
model: sonnet
---

# Handoff report

The owner forwards this report to a reviewer who does not see this session but can read the repo files. Give them exactly what they need to review fast, and nothing they can read for themselves.

## Steps

1. Work out the current feature and step from this session and from `specs/features/` (the newest set of files with one prefix).
2. Run `git fetch`, then `git status --short`, `git log --oneline -n 8`, the current branch name, `git log --oneline -n 8 origin/main`, and `gh pr list --head <branch> --state all` (number, state, merged or not). Use the real output. If the branch's pull request is already merged, the feature is live: say so, and the next step is the next feature, not a pull request.
   <!-- Why: a handoff written from the local repo alone reported "not pushed, no PR, next: open a PR" for a feature that had been merged, deployed and checked live. Local `main` does not move after a merge on GitHub. -->
3. Rewrite `specs/STATUS.md` (its sections are in the file; CLAUDE.md, "Status file") from steps 1 and 2 and from this session: what is live (from `git log` on `origin/main` and the merged pull requests), the current feature, step and branch, the exact next step, decisions, what waits on others, small items, and one new line in "Recent steps". Keep decisions and items that are still true; drop what is done. Leave it uncommitted unless the user asks.
4. Reply in this exact format, as one code block so it copies cleanly. Write it in the language the owner uses in this session; keep the headings below in that language too.

```
## Handoff: <feature name> | Step <n>: <step name>
Branch: <branch>   Last commit: <sha> <subject>

### What was done
- <one line per meaningful change>

### Files to review
- specs/features/<prefix>.md           (spec)
- specs/features/<prefix>.plan.md      (plan, if it exists)
- <changed source files, one per line>

### Check results
- lint: <pass/fail + counts, for every lint command in CLAUDE.md (for example root and functions)>
- check-copy: <pass/fail | no rules>
- unit / integration: <passed X, failed Y | not run: reason>
- E2E desktop / mobile: <passed X, failed Y | not run: reason>

### Decisions needed from you
1. <question, with the option you recommend>

### Risks and open items
- <risk or open item, or "none">

### Next step
<the exact next command, e.g. /dev @specs/features/<prefix>.plan.md>
```

## Rules

- Quote real command output; never report a result you did not see. Write "not run" with the reason.
- Paths, not file contents. The reviewer reads the files.
- No personal data, secrets or `.env` values.
- Follow the copy rules in `CLAUDE.md` (if any) in the report as well.
