---
name: dev
description: Implements an approved plan from specs/features/<timestamp>-<name>.plan.md, with unit and integration tests for new and changed code only, then runs lint, the copy check and the tests. Use after /architect wrote the plan and the user approved it. Does not commit.
model: sonnet
---

# Dev: approved plan to code

Input: an approved plan written by `/architect`.

## Steps

1. **Find the approved plan** at `specs/features/<timestamp>-<name>.plan.md`. If the user did not name one, list the plans and ask which. If there is no plan, stop and send the user to `/architect`.
2. **Confirm approval.** Implement only a plan the user approved in so many words. A request to run this skill on a named plan counts as approval of that plan.
3. **Read the plan, its spec and `CLAUDE.md`** before starting. The user may have revised the plan. Where the plan and the spec now disagree, ask.
   <!-- Why: the approved plan is the contract, not your memory of the draft. -->
4. **Implement** exactly the approved plan, following `CLAUDE.md` (working rules, product rules, conventions, security) and `product/design-brief.md`.
   - Use the labels and messages from the spec's UI contract verbatim, through the strings file, never hard-coded.
   - Every screen you add or change works at 375px wide. Use logical CSS properties only.
   - Follow the "Accessible" product rule: native elements, labels, keyboard use, visible focus, announced messages.
   - Follow the copy rules in `CLAUDE.md` (if any) in every user-facing text.
   If you must deviate from the plan, stop and say so before doing it. When the owner approves a deviation, append it to an `## Amendments` section at the end of the plan file: the date, `owner-approved`, and three to five lines on what changed and why. Where the plan contradicts the spec, the spec wins: correct the plan the same way, as an amendment.
   <!-- Why: reviewers check the code against the plan. A deviation agreed only in chat looks like a bug to them. -->
5. **Write tests for new and changed code only.**
   - **Unit tests:** every new or changed unit of logic gets a unit test covering success, failure and edge cases.
   - **Integration tests:** every new or changed server endpoint, function, rule or policy gets tests for success, validation, auth and role, and not-found cases. Access rules get adversarial tests: a user who must be denied is denied.
   - **Guard walks:** when you add a route, rule or policy to an area that a guard test walks (auth middleware, view-only, role gates, platform actor), prove the walk covers it: remove the guard from the new route once, run that guard test, see it fail naming the route, then restore. If it does not fail, add a case.
     <!-- Why: a platform guard test walked only one route family; a new unguarded platform route would have passed CI green. -->
   - Use the framework, location and command that `CLAUDE.md` lists; do not pick or install a different one. If `CLAUDE.md` lists none for an area, do not add one: say so and list that code as untested in the report.
   <!-- Why: integration tests alone hide which unit broke. Using the project's own framework keeps the suite runnable by everyone. -->
6. **Run lint, `npm run check-copy`, and the unit and integration tests** with the commands in `CLAUDE.md`, one suite at a time, in the foreground. Fix failures in code you wrote: at most two attempts per failing test, then stop and report it with its error.
   A failure is pre-existing only with evidence: it also fails on `main`, or it failed in an earlier recorded run. Say which. Without evidence, treat it as caused by the change. Report a pre-existing or out-of-scope failure instead of fixing it.
   E2E belongs to `/qa`. If the change may break existing E2E tests, run only the specs for the changed screens, once, and report the result. Never run the full E2E suite and never edit an E2E test.
   <!-- Why: "done" is only meaningful if the checks ran and you can show the result. In a real project /dev ran the full E2E suite in a fix loop for hours, began editing tests to get green, and called new failures "pre-existing" three times without checking. -->
7. **Visual check** (when screens changed): with the app running, take a few Playwright screenshots of the changed screens (for example the main screen of each, at 1440px and 390px, in the primary language), compare each with the mockup in `product/reference/` and the design brief, and fix clear mistakes (layout, spacing, alignment, direction, colors). One round; keep the screenshots in `visual-checks/<feature>/` (git-ignored; never under `test-results/`, which Playwright empties on every run) and list them in the report so the owner sees the screens before a deploy. Never save them in a temporary folder outside the repo: an assistant reviewing the work can read only the repo.
   - Shoot every state the feature adds, not one per screen: empty, in progress, done, read-only, dialogs open, a picker open, and the phone flow step by step.
   - Wait for the screen's heading before each shot (a shot of a loading spinner proves nothing), and take viewport shots on the phone, so fixed bars show where they really are.
   - When a mockup exists, also screenshot the mockup file at the same size and save the pair as `<screen>-<size>-live.png` and `<screen>-<size>-mockup.png`.
   - In the report, list each difference you saw: fixed, intended (the spec says so), or left for the owner. "No clear mistakes" is not a result; open every shot you list.
   <!-- Why: tests pass on a screen nobody looked at. The first platform screens shipped green and looked amateur. Later a feature shipped 25 screenshots with "no clear mistakes" after only four were opened; the read-only view and the phone flow were far from the mockup, and the owner found it live. -->
8. **Report**: files changed (from `git diff --stat`, never from memory), data changes, each new or changed unit and endpoint with the test that covers it (name anything left untested and why), the lint, copy-check and test results (exact pass/fail counts, including anything that did not run and why), and any deviation from the plan, including a value the owner gave in words (a name, a label, a number) that the code uses differently. Leave changes uncommitted. Before you stop, update `specs/STATUS.md` (CLAUDE.md, "Status file"): this step, the next step as an exact command or prompt, and anything waiting for the owner.

## Do not

- Write application code or tests without an approved plan, or change the plan beyond appending an owner-approved amendment. If the plan is wrong, stop and send the user back to `/architect`.
- Treat silence or a general "ok" about something else as approval. Ask.
- Write, edit or fix E2E tests, or run the full E2E suite. Those belong to `/qa`.
- Write tests for existing code you did not change.
- Edit an applied migration, change schema by hand, or hardcode config values or secrets.
- Edit the spec. If it is wrong or incomplete, say so and send the user back through `/product`.
- Edit `docs/` or `feature-index/`. The post-commit hook maintains them.
- Commit, push or deploy.
