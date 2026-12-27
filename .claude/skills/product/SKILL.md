---
name: product
description: Turns a feature request into a written spec (summary, user stories, numbered acceptance criteria, UI contract including mobile, out of scope, open questions) saved in specs/features/. Use when the user describes a new feature or change and wants requirements before any planning or code. Writes no code and no tests.
model: sonnet
---

# Product: feature request to spec

Input: a feature request from the user. Output: one spec file at
`specs/features/<YYYYMMDD-HHmm>-<kebab-case-name>.md`.

## Steps

0. **Start the feature branch.** Run `git branch --show-current` and `git status --porcelain`.
   - On `main` with a clean working tree: `git pull --ff-only`, then `git checkout -b feat/<kebab-case-name>` (the same name as the spec file).
   - On `main` with uncommitted changes, or if the pull fails: stop and report. Do not stash, reset or merge.
   - Already on another branch: run `git fetch` and `gh pr list --head <branch> --state all`. If that branch's pull request is merged, the branch is done: with a clean tree, start fresh from `origin/main` (`git switch -c feat/<name> origin/main`) without asking; carry over only this session's uncommitted spec files. Otherwise ask whether this feature continues there or starts fresh from `origin/main`.
     <!-- Why: a follow-up spec assumed the old branch "had no PR yet" and planned to ship there, when its PR had already been merged. -->
   - Then switch local `main` to `origin/main` when it is behind (`git fetch` and `git branch -f main origin/main` while on another branch), so later diffs against `main` are true.
   <!-- Why: `main` on this machine does not update itself after a merge on GitHub. A branch cut from a stale `main` lacks the last merged work and conflicts later. -->
1. **Read the ground truth.** `CLAUDE.md`, `docs/README.md`, `feature-index/index.yaml`, the relevant `docs/flows/*.md`, and `product/design-brief.md`. If `product/roadmap.md` exists, find the feature's row (scope, dependencies) and say which row this spec covers; if `product/spec.md` exists, read its sections for this feature. Items the product spec marks as add-ons or out of scope go under Out of scope unless the user asks for them.
   <!-- Why: the flows describe current behavior and the brief sets copy and states. A spec written without them contradicts the app or invents UI. -->
1a. **List what the approved spec promises here.** When `product/spec.md` exists, go through all of it, not only the section named after the feature: the roles table (each "can" and "cannot"), the entities, the notes under tables, the reports and exports, the assumptions. Collect every promise this feature touches, with its line number. Then read `specs/deferred.md` and the "Out of scope" sections of earlier specs, and collect every item that was deferred to this feature or to its roadmap row. Each collected item ends as an acceptance criterion or as a question to the owner in step 3, never as a line under Out of scope that nobody was asked about.
   <!-- Why: three specs deferred "HR sees ratings" to a later feature. That feature read only its own list of screens, put the item out of scope again, and nobody asked. The permission was promised in the roles table and in the assumptions. It was found weeks later, on the live site. The same pattern had dropped a completion percent in the org tree. -->
2. **Check the real code** (routes, pages, components, API endpoints or functions, the strings file) wherever the spec will name a route, label, heading or message. Use the feature index to find them.
   <!-- Why: docs drift. The UI contract is what E2E tests will assert, so a label copied from a doc instead of the code produces tests that fail for the wrong reason. -->
2a. **Screens need a picture.** If the feature adds or redesigns screens and `product/reference/` has no approved mockup for them, say so and ask whether the owner wants one first. Write the UI contract from the mockup when there is one, and name its files in the spec.
   <!-- Why: a spec in words alone produced screens that passed every test and looked amateur. -->
3. **Ask before guessing.** If the request is ambiguous, or a needed fact is not in the docs or code, ask the user. Batch the questions into one message. Do not write the spec until the blocking ones are answered.
   <!-- Why: a guessed answer becomes an acceptance criterion, then code, then tests. Cheapest to fix here. -->
   Anything non-blocking goes in "Open questions" instead.
4. **Get the timestamp** from the shell (`date +%Y%m%d-%H%M`). Do not guess it. Name the feature in kebab-case, e.g. `specs/features/20261117-0930-export-results-csv.md`.
   <!-- Why: dev and qa derive their own file names from this one. A wrong or inconsistent name breaks that link. -->
5. **Write the spec** with exactly these sections, in this order:
   - **Summary**: what and why, two or three sentences. End it with one line, `Track: full` or `Track: light`, and the reason (the tracks are in `CLAUDE.md`). When in doubt, full.
     <!-- Why: the track decides whether /qa phase 1 and plan-reviewer run. Deciding it here, from the scope, keeps it out of the hands of a later step that wants to finish faster. -->
   - **User stories**: `As a <role>, I want ... so that ...`, using the roles in `docs/architecture.md`. Include at least one edge-case story.
   - **Acceptance criteria**: numbered (`AC1`, `AC2`, ...). Each one is observable and testable: a specific input or action and a specific result, including the status or error where the server is involved. Cover failure and permission cases, not only the happy path. Include at least one criterion for the mobile layout of any screen the feature adds or changes, and one for completing any new form or dialog with the keyboard alone.
     <!-- Why: dev and qa cite these numbers. Vague criteria ("works well") cannot be tested, so they get skipped. -->
   - **UI contract**: only what E2E tests need, no styling:
     - Routes, and which role can access each (and what other roles see or where they are redirected).
     - Visible labels, headings, button text and messages, written exactly as they must appear, in the app's primary language, and following the copy rules in `CLAUDE.md` (if any).
     - Key states: empty, error, success (and loading if the test must wait on it).
     - Mobile (375px wide): what changes from desktop, for example a table shown as cards or a menu behind a button. Anything not listed stays the same.
     - Accessibility: the accessible name of every control the tests use (what `getByRole` finds), where focus goes when a dialog or form opens and closes, what is announced on success and error, and the text alternative of every meaningful image or icon. Everything else follows the "Accessible" rule in `CLAUDE.md`.
     - Assumed test data: the records, users, roles and statuses the tests start from. Invented data only, never real personal data.
     - A `data-testid` only where no role or label can identify the element. Name it here.
     <!-- Why: qa writes tests from this section before the feature exists. Anything not listed is something the test author has to guess. -->
   - **Out of scope**: what this feature deliberately does not do, including nearby known limitations from `docs/architecture.md` that you are not fixing. An item that `product/spec.md` promises may stand here only with the owner's decision (date, and the roadmap row that picks it up). Without one it is a blocking question of step 3: "the approved spec promises X (line N); this feature would leave it out. Build it, move it to row R, or drop it?" Say plainly that it is a deviation from the approved spec; do not present it as an ordinary open question.
   - **Approved spec check**: a table of the promises collected in step 1a: line, promise, and the criterion that covers it or the owner's decision. Leave the section out when there is no `product/spec.md`.
   - **Open questions**: unresolved, non-blocking decisions, each with a suggested default.
6. **Check against the docs.** Labels follow the tone and state patterns in `product/design-brief.md`. Nothing contradicts a flow doc unless the spec says the behavior is changing.
   **Check every screen the new states reach.** For each state the feature creates (a cycle opens, an order ships, an item is locked), list the existing screens that show related information (the home page and its empty state, the navigation, counters and banners) and write what each shows in that state. A line like "nothing else on the page changes" is written only after this check.
   **People with two roles.** For a user who holds two roles at once (a VP HR who also manages people, a manager who is also an employee), write what each screen shows them and which role grants it. A role that grants no extra data says so.
   <!-- Why: the owner saw a VP HR read an employee's ratings and took it for an HR leak; it came from her place as the employee's ancestor manager, which the spec allowed but never spelled out for that person. -->
   <!-- Why: the home page kept "when a cycle opens you'll see it here" while a cycle was open, because the spec said the home page would not change. The owner found it live. -->
7. **Report** the file path and list the open questions. Update `specs/deferred.md`: add what the owner deferred, and mark what this spec picks up. Before you stop, update `specs/STATUS.md` (CLAUDE.md, "Status file"): this step, the next step as an exact command or prompt, and anything waiting for the owner.

<!-- CUSTOMIZE: the spec sections and the AC numbering scheme. If you change step 5, keep a testable-criteria section and a UI contract so downstream steps still have something to work from. -->

## Do not

- Write or edit application code, tests, or any file other than the spec, `specs/deferred.md` and `specs/STATUS.md`.
- Invent routes, labels, roles, endpoints or data. Take them from the code and docs, or ask.
- Put implementation details (files, tables, libraries) in the spec. That is the plan's job.
- Leave a blocking question unanswered by choosing for the user.
- Commit.
