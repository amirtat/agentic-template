# The feature cycle

Work on a feature branch. `/product` starts it from an updated `main`. Every step ends with a commit. `<spec>` and `<plan>` are the paths `/product` and `/architect` create under `specs/features/`.

| # | Step | Session | Model | Command in Claude Code | What you do |
| --- | --- | --- | --- | --- | --- |
| 1 | Spec | `/clear` | Sonnet (auto) | `/product <feature + what is out of scope>` | Answer questions, check the acceptance criteria and the UI contract (including mobile), commit |
| 2 | E2E first (full track only) | `/clear` | Sonnet (auto) | `/qa phase 1: write e2e tests for @<spec>` | Make sure they fail for the right reason, commit |
| 3 | Plan | `/clear` | Opus (auto) | `/architect @<spec>`; if it asks questions, answer with `/architect <answers>` | Read it; don't approve yet |
| 4 | Plan review (full track, or a light plan with a new dependency or shared UI component) | same session | Opus (auto) | `run plan-reviewer on the plan`, then `/architect revise: apply the issues you agree with` | Decide which issues to apply, approve, commit. Light track: approve the plan directly and commit |
| 5 | Implement | `/clear` | Sonnet (auto) | `/dev @<plan>` | Read the diff |
| 6 | Commit | - | - | commit (the message must not start with `docs:`) | Read the docs commit the hook adds |
| 7 | Code review | `/clear` | Sonnet (auto) | `run code-reviewer on last commit`; in sensitive areas `run code-reviewer and security-reviewer on branch` in one message, so they run in parallel | Decide which findings are real |
| 8 | Fix | same session | Sonnet (session default) | `fix the Critical and Major items` (of both reviewers) | One separate commit |
| 9 | Verify | `/clear` | Sonnet (auto) | `/qa @<spec> feature is fully implemented` (runs this feature's E2E only; light track: writes them first) | Commit the test report, and push it with the last fix: a later push re-runs the full PR CI, because the PR's changes are compared as a whole |
| 10 | Push + deploy | - | - | push after your approval, open the PR as a draft, mark it ready (only a ready PR runs the full CI), merge when CI is green (the full E2E suite runs there); CI deploys | Before the merge, finish the plan's `before merge` owner steps. Check the live site visually, on mobile too. Then `/handoff` (it fetches and reads the PR state, so STATUS shows the feature as live) |

Every step ends by updating `specs/STATUS.md`, the shared status that every session reads first. At the end of any step you can also run `/handoff`: it rewrites that file from the repo's state and gives a report to forward for an outside review.

## Notes

- **Model:** set the session default to Sonnet once (`/model sonnet`). Each skill and agent then switches to its own model for the turn it runs. A plain follow-up message runs on the session default, so planning answers and revisions go through `/architect`.
- **No Plan mode:** `/architect` writes the plan to a file. Don't use Claude Code's built-in Plan mode (Shift+Tab).
- **Tracks:** `/product` writes `Track: full` or `Track: light` in the spec. Full when the feature touches auth, permissions, rules or policies, the data model, personal data, money or tenant boundaries; light otherwise. Light skips steps 2 and 4, and step 9 writes the E2E tests from the spec in a clean session.
- **While one feature is in `/dev`,** the next one's spec and mockup can be prepared in parallel: they do not depend on the code. Plan it only after the previous feature is merged.
- **A screen whose shape is still being explored:** skip step 2. In step 9, `/qa` writes the E2E tests from the spec in a clean session.
- **Small fix** (a typo, a text change): steps 5, 6 and 7 only.
- **Agent stuck or wrong:** read the file it wrote, fix the spec or the plan, and run the step again. Don't fix a wrong plan inside the code.
- **Calling agents:** ask in plain words (`run code-reviewer on last commit`). In the terminal, `@` and picking the agent from the list also works; in the VS Code chat panel it does not.
- **Going back a step:** `git reset --hard <commit>`, only on the feature branch.
- **The docs hook did nothing:** `tail -f .git/update-docs.log`. `no doc changes` followed by `end` means there was nothing to update.
- **Merging is deploying** where CI deploys on every merge to `main`. Owner steps the deploy needs (secrets, console settings) come first.
- **No CI on a pull request** (no checks appear, for example during a GitHub Actions incident): do not merge, since GitHub allows it with no checks. Once githubstatus.com is green, push an empty commit (`git commit --allow-empty -m "Trigger CI"`) or run `gh workflow run ci.yml --ref <branch>`; neither deploys, because the deploy job runs only on `main`.
- **A PR body that names secrets** (for example `*_CLIENT_SECRET`) is blocked by the secret-file guard when Claude runs `gh pr create`. Run that command in your own terminal.
- **After a merge on GitHub:** `git checkout main && git pull`. The next `/product` does this for you if you forget. After a squash merge, delete the old local branch with `git branch -D <branch>`; Git does not see it as merged.
