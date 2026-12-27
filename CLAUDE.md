# {{PROJECT_NAME}}

<!-- Teaching notes: every "Why" below is an HTML comment. Claude Code strips these before loading the file, so they cost no tokens. -->
<!-- TEMPLATE: run /agentic-init once to fill every {{...}} placeholder and every CUSTOMIZE section. Until then this file is incomplete. -->

## Overview
{{ONE_PARAGRAPH: what the product does, for whom, and the user roles}}
Read `product/` for what the product should be (`design-brief.md` for UI direction; `spec.md` and `roadmap.md` when present), `docs/` for how the code works today, `docs/flows/` for behavior, and `feature-index/index.yaml` to find the files behind a feature. Don't copy their content here.
<!-- Why: one source per fact. Duplicated docs drift, and Claude then trusts the stale copy. -->

## Stack
<!-- CUSTOMIZE: /agentic-init fills this from .claude/skills/agentic-init/profiles/<profile>.md -->
{{STACK_TABLE}}
<!-- Why: stops Claude from suggesting libraries or syntax that don't fit the project. -->

## Commands
<!-- CUSTOMIZE: real commands and the folder to run each from -->
{{COMMANDS}}
- Copy check (from the repo root): `npm run check-copy` (enforces the rules in `copy-rules.json`).
<!-- Why: Claude must run the real commands from the right folder. -->

## Working rules
- **Map first.** Before a risky change (auth, permissions, data model, money, anything shared between tenants), read the real code paths and report what you found before proposing a change.
- **Verify, don't assume.** Read the actual logs, data and code before naming a root cause.
- **Stop and report** when something is unclear. Do not guess and continue. When an instruction says to stop and report, stop there: do not apply a fix in the same turn, even an obvious one.
- **Never deploy and never push** without the owner's explicit approval in this session. CI must be green first.
- **No secrets in code.** Config and secrets come from `.env`; add every new variable to `.env.example` with a placeholder.
- Before navigating the codebase, read `feature-index/index.yaml` and open only the files listed for the feature at hand.
- **Copy files with code, never by retyping them.** To copy, move or extract from a file, use a command or a short script that reads the source, then validate the result (parse SVG, JSON or XML; run the tests). A long line retyped by hand comes back with typos.
- **Reports come from the tools, not from memory.** List changed files from `git diff --stat` and quote real command output.
- **Format only what you changed.** The format-on-edit hook formats each file you edit. Never run `npm run format` or Prettier on the whole repo: it rewrites files you do not own, such as `product/` and `.claude/`.
<!-- Why: each rule prevents a common and expensive agent mistake: guessing a root cause, pushing half-done work, or leaking a secret. -->

## Product rules (every app)
- **Fully responsive.** Every screen works at 375px wide with no horizontal scroll. Touch targets are at least 44px. Wide tables become cards or scroll inside their own container. E2E tests run on desktop and on a mobile device profile.
- **Language and direction.** {{LANGUAGE_RULE}} Use logical CSS properties only (`margin-inline-start`, `padding-inline-end`, `inset-inline-start`, `text-align: start`), never left/right, so the layout works in both left-to-right and right-to-left languages without a rewrite. Text in the other direction inside a line or a table cell (an English name under a Hebrew one, an email) is inline `<bdi>` or `<span dir="ltr">`, never a block with its own `dir`, which aligns it to the wrong side.
- **All user-facing text in one place.** Every string shown to users lives in the strings file named in Conventions, never hard-coded in a component. {{I18N_RULE}} In a language that attaches prefixes to words (Hebrew ל, ב, מ, ה, ש), never glue one to a placeholder (`ל{name}`): reword so the name stands alone ("למחלקת {name}", "של {name}").
{{COPY_RULE}}
- **Shared components first.** Screens are built from shared UI components (`src/components/ui/` or the profile's equivalent) that take every color, size and radius from the tokens file. No hex or rgba values in components or pages. A screen-heavy feature starts from an approved mockup in `product/reference/`.
- **Navigation looks like navigation.** A row of section links is a tab row (`nav`, the current one marked with `aria-current`, an underline, hover and focus states). Summary cards never repeat the tab counts or act as a second way to the same place; a card is a button only when it does something the tabs don't (turns on a filter). A long optional part of a form (anchors, a list of extras) is collapsed behind a disclosure whose header shows how much is filled ("3 מתוך 5"), and stays a named group when open.
- **Dialogs are our own.** Never `alert()`, `confirm()` or `prompt()`. A modal is the `<dialog>` element opened with `showModal()` (for its focus trap, inert background and Escape), fully styled in our design, with a styled `::backdrop`. It is centered on desktop (a global CSS reset must not remove the dialog's `margin: auto`) and a bottom sheet on phones.
- **Accessible (WCAG 2.1 AA{{A11Y_LOCAL_STANDARD}}).** Native semantic HTML first: real buttons and links, headings in order, landmarks (`header`, `nav`, `main`, `footer`). ARIA only where no native element fits. Every input has a visible label. Everything works with the keyboard alone, with a visible focus and a logical order. Text contrast is at least 4.5:1 (3:1 for large text and UI parts). Meaningful images and icons have a text alternative; decorative ones are hidden from screen readers. Errors and success messages are announced and errors are tied to their field (`aria-describedby`). A control's accessible name contains its visible text. Page sections are labelled by their heading (`aria-labelledby`); a set of related controls is a named group. A clickable table row has a real button or link in its first cell for the row's main action. Mouse handlers on a `<tr>` are allowed only to forward a mouse click to that button or link: they ignore clicks that start on another control or end a text selection, and pass modified and middle clicks on to a link. Keyboard and screen readers use the button or link, no action exists only on the row, and nothing relies on a positioned `<tr>`, which some Safari versions ignore. No information by color alone. Respect `prefers-reduced-motion`. Every screen works at 200% zoom. E2E checks every screen with axe.
<!-- Why: product rules that apply to every app. Accessibility is a legal requirement for digital services in many countries and is cheap only when built in from the first screen. Copy rules (if any) are enforced by a script, because a written rule alone does not stop a model from adding characters it likes. -->

## Conventions
<!-- CUSTOMIZE: patterns the code already follows (or will follow). Describe what is, not an ideal. -->
{{CONVENTIONS}}

## Security and privacy
<!-- CUSTOMIZE: /agentic-init fills the profile-specific list -->
{{SECURITY_RULES}}
- Never read, print or copy `.env`, key files or service-account files. A hook blocks this; do not work around it. The hook blocks only you: when a blocked file must be created or committed, give the owner the exact command and let them run it in their own terminal. Never suggest a bypass (there is no `git add --no-verify`), and never write a script that loads `.env` to get around the block: start servers and tests only through the project's own commands (`playwright.config.js`, npm scripts). Env files that hold no secrets can be listed in `.claude/public-env-files`, with the owner's approval.
- Personal data (names, phone numbers, ID numbers, emails) never goes into logs, test fixtures, docs or commit messages. Tests use invented data.
<!-- Why: security rules are cheap to follow and expensive to fix after a leak. -->

## SDLC workflow
Work flows through skills, each with one job and one output file under `specs/features/`:
`/product` (spec) -> `/qa` phase 1 (E2E tests first) -> `/architect` (plan) -> `plan-reviewer` -> `/architect revise` -> `/dev` (implement) -> commit -> `code-reviewer` (+ `security-reviewer`) -> fix -> `/qa` (verify) -> `/handoff`.
- **Two tracks.** `/product` sets the track in the spec, and `/architect` may raise it, never lower it.
  - **Full**: the feature touches auth, permissions, rules or policies, the data model (new tables, columns or migrations), personal data, money, or tenant boundaries. Every step above.
  - **Light**: everything else (screens over existing data and endpoints, copy, small fixes). Skip `/qa` phase 1 and `plan-reviewer`. `/qa` phase 2 writes the E2E tests from the spec in a fresh session. A light plan that adds a third-party dependency or a new shared UI component still goes to `plan-reviewer`.
  <!-- Why: test-first E2E and plan review paid off on auth and data-model features, and cost a full session each on features with no risk to catch. -->
- Start each skill in a fresh session (`/clear`), because every step reads the previous step's file. Two exceptions: plan review continues the plan session, and fixes continue the code-review session.
- Do not use Claude Code's built-in Plan mode. `/architect` writes the plan to a file.
- Each skill and agent sets its own model (`/architect`, `plan-reviewer` and `security-reviewer` on Opus, the rest on Sonnet). The setting lasts one turn, so keep the session default on Sonnet and run every planning turn through `/architect`, including answers and revisions.
- `plan-reviewer`: after `/architect` writes a plan, before it is approved. Returns approve or revise. `/architect` weighs each issue against `CLAUDE.md` before applying it; a reviewer issue that breaks a rule here is declined with the reason.
- `code-reviewer`: after the implementation is committed. Ask for it in plain words, naming the target: `run code-reviewer on last commit`. Targets: `last commit`, `commit <sha>`, `commit <name>`, `branch` (every commit since the branch left `main`) or `pr <number>`.
- `security-reviewer`: same targets as `code-reviewer`. Run it on any change that touches auth, permissions, rules or policies, personal data, payments, or tenant boundaries. When the change spans more than one commit, review `branch` or the PR, not `last commit`. When both reviewers apply, ask for them in one message (`run code-reviewer and security-reviewer on branch`) so they run in parallel, then fix the findings of both in one commit.
<!-- Why: agents are started by asking for them; an `@name` typed by hand is plain text. `last commit` sees one commit only, so a fix made in an earlier commit of the same change goes unreviewed. -->
- `/handoff`: rewrites `specs/STATUS.md` from the repo's real state, then gives a short structured report the owner forwards for an outside review.
<!-- Why: separate roles keep each step focused, and a reviewer with a fresh context catches what the author no longer sees. Keep process details in the skills and agents, not here. -->

## Approved product spec
- `product/spec.md`, when present, is what the client approved. A feature spec may not narrow it: leaving out or postponing something it promises is the owner's decision, asked for in plain words and recorded in `specs/deferred.md` with a date. "Out of scope" in a feature spec is not a decision.
- When any step finds a gap between the approved spec and the code, it reports it at once as a deviation, first in the report, not as one more open question.
- Before a pilot or a release, audit the whole of `product/spec.md` against the code: every promise, and every role alone (a user who holds only that role).
  <!-- Why: a permission promised to HR was missing for weeks. The test company hid it: its HR head was also the top manager, so she saw everything through the other role. -->
## Status file
- `specs/STATUS.md` is the project's shared status: what is live, the current feature and step, the exact next step, the owner's decisions, what waits on others, and the recent steps. Several people and assistants work on the project from different accounts and sessions, and this file is the one place they all read.
- Read it first, before anything else, at the start of every session and every step.
- Update it at the end of every step (each skill's report), after reviewer findings are decided, and whenever the owner relays a decision: overwrite the sections, add one line to "Recent steps" and keep only the last 8. Facts come from the tools (`git log`, `git status`, test output), never from memory. No secrets and no personal data.
- Commit it with the step's own commit: stage `specs/STATUS.md` in every commit you make, without waiting to be asked. A step that stops before a commit leaves it changed and uncommitted, and the next commit carries it. The pre-commit hook refuses a commit while the file has unstaged changes.
<!-- Why: agents kept committing without the status file because no prompt named it, so the next session started from a stale status. A written rule alone did not stop it; the hook does. -->

## Docs
- After every commit, a post-commit hook asks headless Claude to update `docs/` and `feature-index/index.yaml` and commits the result as `docs: update for <sha>`. A second run checks what it wrote against the source. Review those commits, first of all one whose message says `NOT VERIFIED` or lists names not found in the code.
  <!-- Why: across two features the hook wrote flow docs from the diff alone, with invented parameters and rules, and four of them had to be corrected by hand. -->
- Your commit messages must not start with `docs:` or the hook skips them.
- The hook runs in the background for a few minutes (two Claude runs when it changes docs, up to 10 minutes each). Before the next commit or a push, wait until `git status` is clean and `git log --oneline -2` shows `docs: update for <sha>` on top (a commit that changes nothing it documents may get none: then the end of `.git/update-docs.log` shows `no doc changes` and `end`; `start` without `end` means it is still running). Committing while it runs can sweep its half-written files into your commit.
- `product/` is owned by the human. Never edit it unless asked (`/design-brief` writes `product/design-brief.md` when the owner runs it). The docs hook can only write to `docs/` and `feature-index/`.

## Git and commits
- Work on a feature branch, never on `main`.
- Small commits, imperative subject line. One commit per SDLC step.
- Run lint and `npm run check-copy` before committing.
- Never commit unless asked; leave changes uncommitted until then. Review fixes go in their own commit.
- Never push, force-push, or touch `main` without explicit approval.
- A commit that is already pushed is never amended or rebased (that needs a force-push); fix it with a new commit.
- Never push a commit that changes only tooling files (`specs/STATUS.md`, `docs/`, `specs/`) to a pull request that is ready and already green: CI decides what to run from the whole pull request's diff, so it reruns the full E2E for code it already passed. Leave such a commit local and let the next code commit or the next branch carry it. When a ready PR's last run was cancelled for this reason, it may be merged only if every commit after its last green run changes tooling files alone: `main` does not run E2E.
  <!-- Why: a status-only push to a green PR started a full CI run of about 85 billed minutes; it was cancelled and the PR merged on its previous green run. -->
- Open a pull request as a draft while work continues; mark it ready for review only when the step is done. Only a ready pull request runs the full CI.
  <!-- Why: on a private repository GitHub Actions minutes are a monthly quota. E2E on every push to an open PR used most of it, and CI stopped until the owner raised the budget. -->
- After a pull request is merged, start the next work from `origin/main` (`git fetch` first). Local `main` does not move by itself.

## Testing policy
- No backfill: do not write tests for existing code just to raise coverage.
- New and changed code gets unit and integration tests; user flows get E2E tests (desktop + mobile).
{{TEST_RULES}}
- Tests create their own uniquely named, invented data and never assume an empty database.
- Tests that only call the API, with no page, run in one Playwright project only (skip the other with a one-line reason); the desktop and mobile rule is for user flows.
- Run test suites one at a time, in the foreground. Never start a suite in the background or while another one runs.
- When database tests time out locally, suspect leftover data from earlier E2E runs before code: ask the owner to reset the local database (the project's reset command), then rerun.
  <!-- Why: migration-rollback tests timed out on a local database holding hundreds of test tenants; after a reset all of them passed. -->
- Locally, E2E runs only the spec files the feature added or changed (including older specs it edited) and the baseline smoke test (the one `/agentic-init` adds, which loads the home page). Spec files whose name only contains "smoke" do not count as smoke tests. The full E2E suite runs in CI on the pull request, which is the gate before merge.
  <!-- Why: the full suite ran in /dev, again in /qa, again on the PR and again on main. Locally it loaded the machine enough to fail at random, and every rerun cost minutes. -->
<!-- Why: tests tied to changes grow coverage where the risk is. Two Playwright runs at once failed on browser teardown (`browserContext.close` timeouts) and looked like bugs. -->
