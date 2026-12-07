# Profile: firebase-postgres (React + Vite + Firebase Hosting + Identity Platform + Cloud SQL Postgres)

For B2B and multi-tenant apps that need relational data with Row Level Security and enterprise sign-in (SAML or OIDC per customer, for example Microsoft Entra), while staying on Google Cloud and Firebase Hosting. The client never talks to the database: every read and write goes through the API.

## Extra questions
Ask these together with the main interview when this profile is chosen:
1. Sign-in methods: email link, Microsoft, Google, enterprise SSO (SAML or OIDC per tenant)? Which from day one?
2. Is a tenant also an identity tenant (one Identity Platform tenant per customer company)? Default: yes when the app is multi-tenant.
3. Will tenant users be synced from an external directory (for example Microsoft Graph), imported from a file, or managed in the app?
4. Google Cloud region. Default: `europe-west1` for everything (functions, Cloud SQL, secrets).

## STACK_TABLE
| Layer | Technology |
|---|---|
| Runtime | Node.js 22 or later |
| Frontend | React, Vite, React Router; ES modules |
| Styling | Tailwind CSS with logical utilities (`ms-`, `me-`, `ps-`, `pe-`, `start-`, `end-`), values from `src/styles/tokens.css` |
| Auth | Google Cloud Identity Platform through the Firebase Auth SDK: email link, Microsoft or Google, and SAML or OIDC per tenant. No passwords stored by the app |
| API | Cloud Functions v2 (Node) in `functions/`: one Express app exported as `api`, served at `/api/**` through a Hosting rewrite |
| Data | Cloud SQL for PostgreSQL 16; reached only by the API; tenant isolation enforced by Row Level Security |
| Schema | Plain SQL migrations in `db/migrations/`, run by dbmate |
| DB access | `pg` with parameterized queries; `@google-cloud/cloud-sql-connector` in production, plain TCP to local Docker Postgres in development and tests |
| Secrets | Secret Manager, read by functions through `defineSecret` |
| Files | Cloud Storage through short-lived signed URLs from the API; the client has no direct Storage access |
| Testing | Vitest (unit), Vitest on local Docker Postgres (database and RLS), Vitest + supertest on the API with Auth emulator tokens (integration), Playwright (E2E) |
| Hosting | Firebase Hosting, deployed by CI with Workload Identity Federation (no service-account keys) |

## COMMANDS
Config comes from `.env`. First time on a machine: `cp .env.example .env`, then `npm run db:up`. Local work needs Docker (Postgres), Java 21+ and `firebase-tools` (Auth, Functions and Hosting emulators). On macOS, if `docker` is not found after installing Docker Desktop, add `$HOME/.docker/bin` to `PATH` in `~/.zshrc`.
- Database (root): `npm run db:up` and `npm run db:down` (Docker Compose, Postgres 16 on port 5432).
- Migrations (root): `npm run db:new -- <name>` creates a file; `npm run db:migrate` applies pending ones; `npm run db:reset` (`scripts/db-reset.sh`) drops and recreates the database and applies `db/init/01-roles.sql` as the superuser inside the local container (`app_owner` cannot create a database, so `dbmate drop`/`up` alone leaves no database), then runs `dbmate up` and loads `db/seed.sql` as `app_owner`, like CI. Local database only.
- Emulators (root): `npm run emulators` (Auth, Functions, Hosting), always with `--project demo-<project-name>`; `.firebaserc` is the deploy target only. Secrets the function declares come from `functions/.secret.local` (git-ignored, local invented values, for example `DB_PASSWORD=`); without it the emulator tries the real Secret Manager and fails.
- App (root): `npm run dev` (Vite, port 5173; uses the emulators when `VITE_USE_EMULATORS=true`).
- Unit (root): `npm test` (Vitest). The root Vitest config excludes `tests/db/`, `functions/` and `e2e/`, so each level runs only through its own command.
- Database and RLS (root): `npm run test:db` (Vitest against the local Postgres, connected as the runtime role).
- API (root): `npm run test:api`, which runs `firebase emulators:exec --only auth --project demo-<project-name> "npm --prefix functions test"` (Vitest + supertest against the local Postgres and the Auth emulator).
- E2E (root): `npm run test:e2e` (Playwright; its `webServer` starts the emulators and Vite; run `npm run db:up` first and stop anything already on ports 5173, 5001, 9099, 5432).
- Lint (root and `functions/`): `npm run lint`.
- Deploy: CI only, on a green push to `main`. Migrations against Cloud SQL run only in the CI deploy job. Never run migrations, `psql`, the Cloud SQL Auth Proxy or `firebase deploy` against the cloud from a local machine.

## CONVENTIONS
### Database
- Tables are snake_case plural, columns snake_case, ids `uuid` default `gen_random_uuid()`, every table has `created_at` and `updated_at` (`timestamptz`).
- Every schema change is a new dbmate file with `-- migrate:up` and `-- migrate:down` sections. Never edit an applied migration and never change the schema by hand.
- Before committing a migration, run it locally down and up once (`dbmate rollback`, then `dbmate up`). Policies and constraints that name a column must be dropped before the column and recreated after it is restored.
  <!-- Why: the first feature's migration and its down section both failed on that order, and only the round trip showed it. -->
- In the same migration that creates a table: `enable row level security`, `force row level security`, explicit policies per operation, and the `grant`s the runtime role needs. Nothing else is granted.
- Two database roles. `app_owner` owns the schema and runs migrations. `app_runtime` is what the API connects as: it owns no table, has no `BYPASSRLS`, and is never `postgres` or a member of `cloudsqlsuperuser`.
- Emails and user principal names are stored in lower case, enforced with `CHECK (email = lower(email))`, and looked up with a plain `email = $1` on a `(tenant_id, email)` index. Lower-case the input before the query. Never compare `lower(email) = $1`: under RLS the planner cannot use an expression index (`lower()` is not leakproof), so the lookup scans the whole tenant on every request.
- Lower-case emails with ASCII rules only, and refuse non-ASCII addresses: JavaScript folds some Unicode letters (the Kelvin sign) into plain ASCII, so two different addresses could match.
- A view over a table with RLS is created `WITH (security_invoker = true)`. Without it the view runs as its owner, whose policies may return every tenant's rows.
- A row that grants something (a role, a permission) is revoked with a timestamp, not deleted, and every read goes through one view or function that filters revoked rows. A guard test fails when application code reads the table directly, case-insensitively. A partial unique index on active rows lets a revoked grant be given again.
- A feature's schema changes live in one migration file. dbmate runs each file in its own transaction, so two files can leave production half-migrated when the second fails, with the deploy stopped and old code running on the new schema. A new constraint over existing data first checks the data and raises a clear error, never deletes rows to make it pass.
- Multi-step writes run in one transaction.
- A rule enforced by a trigger applies to every role except `app_owner` (`IF session_user <> 'app_owner'`), never to `app_runtime` by name: a second runtime role added later would skip a check that names one role, without any error.
- A migration test that rolls back and reapplies locks the tables it touches first (`LOCK TABLE ... IN ACCESS EXCLUSIVE MODE` inside the test's transaction). Otherwise an autovacuum `ANALYZE` on those tables can deadlock with the rollback at random.
### API
- One Express app exported as `api` (`onRequest`, region and runtime options in `functions/src/config.js`). Routes in `functions/src/routes/`, one file per area.
- Every route except `/api/health` goes through the auth middleware. `/api/health` carries a comment that it is public on purpose and returns no data.
- The auth middleware, in this order, with these statuses:
  1. No token, or the Admin SDK rejects it: 401.
  2. The token has no `firebase.tenant`: 403.
  3. The tenant is unknown or not active: 403.
  4. Once sign-in methods are configured per tenant: the token's method (`firebase.sign_in_provider`: `password` for email link, `google.com`, `microsoft.com`) is enabled for that tenant in the database, read in the same query as the tenant; otherwise 403 `SIGN_IN_METHOD_DISABLED`, and any other provider value is refused too. Then the session-claim checks in Multi-tenant (sign-in hardening): 403 `SIGN_IN_AGAIN_REQUIRED` when they fail.
  5. Once a users table exists: the user, role and status are loaded from the database on every request, so a disabled user is blocked at once. Unknown or disabled user: 403.
  6. A database error in any of these steps: 500 with a generic message, logged without the token or personal data. Never turned into a 401.
  <!-- Why: a catch-all that answers 401 hides a database outage as "signed out" and leaves nothing in the logs. -->
- Request size: a `requireBodyLimit(maxBytes)` middleware that checks `Buffer.byteLength(req.rawBody)`, falling back to the `Content-Length` header when `rawBody` is missing (supertest), and answers 413. Mount it app-wide at 100 KB; a route that needs more (an upload) is mounted before it with its own limit. `express.json()` stays, with a permissive limit (1 MB), so it never rejects first.
  <!-- Why: in Cloud Functions the framework parses the body before Express runs, so `express.json({ limit })` never fires in production. Only `rawBody` is reliable. -->
- File uploads: JSON `{ data: "<base64>" }`, not multipart. The server decodes, checks the magic bytes (never the client's type or file name) and the decoded size, then writes to Cloud Storage. Under the Functions emulator (`FUNCTIONS_EMULATOR === 'true'`) it returns a stub URL and skips Storage. The bucket name comes from `functions/.env.<project-id>`. Reads go through a signed URL generated per request (one hour), never stored in the database. A missing bucket setting fails only the upload and read calls, with a clear log line; it never stops the whole API at cold start.
  <!-- Why: multer and busboy fail in Cloud Functions ("Unexpected end of form") because the body was already read. Base64 costs a third more bytes and works everywhere. -->
- Async middleware calls `next()` outside its promise chain (or passes errors with `next(err)`), so an error thrown later in the request is not reported as an auth failure.
- Tenant data is reached only through `withTenant(tenantId, async (client) => ...)`. It opens a transaction, runs `select set_config('app.tenant_id', $1, true)` (transaction-scoped, safe with pooling), runs the callback and commits. Route code never calls `pool.query` on tenant tables directly.
- When a transaction or its rollback fails, the client is released with `client.release(err)`, so the pool discards it instead of handing a connection stuck in an old transaction (possibly still with `app.context` set) to the next request. The pool has an `on('error')` listener, so a connection the server closes does not crash the instance.
- A unique violation (`23505`) is mapped to an error code by `err.constraint` (the index name), never by guessing which field caused it; an unknown constraint gets a generic code and a log line with the constraint name. A test checks that the named indexes exist.
- Validate every input with zod on the server. Parameterized queries only, never string-built SQL.
- Public routes (no sign-in) are rate-limited per IP, with limits read from config (env vars with defaults) and sized for a whole office behind one NAT IP. A 429 is logged with the route only, never the IP or the request body. The default in-memory store of `express-rate-limit` counts per Functions instance, so the effective limit is the limit times the instance count: a last line of defense, not the only one.
- Each public route runs its rate limiter first, then its own 100 KB body limit (`requireBodyLimit`). The public router is mounted before the app-wide body limit, so a guard test walks it and fails, naming the route, when either middleware is missing or out of order.
  <!-- Why: mounted after the app-wide limit, an oversized request got 413 without counting toward the rate limit; mounted before it without its own limit, a public route accepted 1 MB with no sign-in. -->
- Return safe error messages with the right status; log details with `logger`, never personal data.
- Heavy work (parsing an uploaded file) runs in its own function with its own memory, timeout, `concurrency: 1` and `maxInstances`, served by its own Hosting rewrite placed before `/api/**`, so one large request never takes down the shared API instance. Measure its peak memory on the deploy runtime's Node version (other versions differ by about 100 MiB) and keep it under 60% of the limit.
- Parsing untrusted archives (xlsx is a zip): inflate only the parts the parser needs, count the bytes actually inflated and stop at a cap, never trust the sizes the file declares, and hand the parser a new archive built from the measured parts. Refuse parts the index does not list, sizes that disagree, and anything past the cap.
- Never run a regular expression over large untrusted input: patterns such as an unclosed comment can take time that grows with the square of the input. Cap the size and scan with `indexOf`.
- Small connection pool per instance (`max` 5). The database password comes from Secret Manager (`defineSecret('DB_PASSWORD')`, declared in the function's `secrets`), never from code or committed config.
- `functions/src/db.js` picks the connection, failing closed:
  1. `CLOUD_SQL_INSTANCE` set: the Cloud SQL connector (`@google-cloud/cloud-sql-connector`, public IP, password auth), user and database from `DB_USER` and `DB_NAME`, password from `DB_PASSWORD` at request time, not at module load. If `DB_USER` or `DB_NAME` is missing, throw an error that names it.
  2. Otherwise `DATABASE_URL_RUNTIME` set: a plain `pg` Pool (local Docker and CI).
  3. Neither: throw a clear error.
  `getPool()` is async and memoizes one promise, so concurrent requests share one pool; on failure the promise is reset so the next request retries.
- The function runs as its own service account (`app-api@<project-id>.iam.gserviceaccount.com`), set in `onRequest` options, never as the default compute account.
- Every other function (a blocking function such as `beforeUserSignedIn`, a trigger) takes the same `region` and `serviceAccount` from `functions/src/config.js`, and a test asserts its options.
  <!-- Why: a blocking function without a region deployed to the default region, where the image cleanup policy did not exist, and the deploy failed halfway. -->
- Code that calls a Google REST API gets the project id from one helper that reads `GCLOUD_PROJECT` or `FIREBASE_PROJECT_ID` and throws when neither is set. No hard-coded fallback project id: a process without the variable would change production.
- Every package imported in `functions/src` is listed in `functions/package.json` (for example `google-auth-library`), not only installed as a dependency of another package.
- Non-secret cloud settings (`CLOUD_SQL_INSTANCE`, `DB_USER`, `DB_NAME`) live in `functions/.env.<project-id>`, which is committed (with a `!functions/.env.<project-id>` exception in `.gitignore`). Never create `functions/.env`: `firebase deploy` uploads it to every project.
### Client
- One `src/services/*.js` file per data area, built on one `apiFetch` helper that adds the current ID token. Components never call `fetch` directly.
- The client has no database credentials and does not use Firestore or Storage directly.
- A value from the URL that becomes part of a path (a tenant slug) goes through one shared helper first: lower-case it and check its format. Still invalid: show the not-found screen, and build no path, link or request from it. Valid but in the wrong case: redirect to the lower-case path, keeping the query string.
  <!-- Why: `/${slug}` with a slug like `\evil.example` becomes `//evil.example`, a link to another site that starts with the app's own address. -->
- The signed-in app shell loads what it shows (tenant name, logo, status) from the authenticated API, mounted once as a layout route, never from a public rate-limited endpoint. Public endpoints serve the sign-in pages only.
  <!-- Why: a shell that called a public endpoint limited per IP on every page load showed blank screens to a full E2E run, and would do the same to an office of users behind one IP. -->
- `authDomain` in the Firebase config is the domain the app is served from (`<project-id>.web.app`, later the custom domain), never `<project-id>.firebaseapp.com`. Firebase Hosting serves the sign-in handler on every domain it hosts.
  <!-- Why: Safari on iPhone partitions storage between domains, so a Google popup on firebaseapp.com fails with "missing initial state" while desktop works. -->
- A button that is unavailable while a request runs is `disabled` and keeps its accessible name (the spinner is `aria-hidden`); a second click never sends a second request. It is disabled in the click handler itself, before the request starts.
- Every effect that loads data returns a cleanup that ignores a late response (`let cancelled = false; ... return () => { cancelled = true; }`), so a slow or duplicate response never overwrites what the user already typed. Timers, subscriptions and listeners a component starts are cleared in its cleanup too.
  <!-- Why: React Strict Mode runs effects twice in development; the second response reset a half-edited form and made E2E tests flaky. A slow network does the same in production. -->
- One app header on every page, on phones too (language switcher and sign out always reachable); a page adds breadcrumbs below it, never its own header.
- Anything fixed to the bottom of a phone screen (a main action button, a save bar) floats with side margins and lifts by `env(safe-area-inset-bottom)`, and the page leaves room below its last item so nothing hides behind it.
- A section menu that marks the current section (side menu, tab strip) stays in view while scrolling (`position: sticky`). The current section is the last one whose heading is above one line, derived from the headings' `scroll-margin-top` plus a few pixels; at the bottom of the page the last section is current. A click marks its item at once and ignores scroll updates until the scroll ends (`scrollend`, with a timeout fallback). Smooth scrolling only without `prefers-reduced-motion`.
  <!-- Why: threshold-based observers never marked the last section and jumped to the next one after a click. -->
- Pages in `src/pages/`, shared UI in `src/components/`, one PascalCase component per file. Shared primitives (button, card, field, text and number input, segmented control, status pill, data table with a mobile card list, page header, app header, save bar, language switcher) live in `src/components/ui/` and are built before the screens that need them.
- Google sign-in button: Google's light button style with the official "G" from Google's sign-in branding package. The package's SVGs carry broken design-tool metadata and render through `foreignObject`: extract the mark with a script, drop the `data-figma-*` attributes, validate the XML, render it to a 3x PNG with Playwright, and use the PNG (keep the SVG as the source).
- All user-facing text in `src/i18n/<lang>.json` (the primary language's code, for example `en.json`), read through one `t()` helper.
- No hardcoded colors or sizes; values live in `src/styles/tokens.css`. A unit test collects every `var(--name)` in `src/` and fails when the name is not defined in `tokens.css` (variables the code sets itself are allowed). A missing token makes the browser drop the whole rule without any error.
- Native `<select>` goes through one shared `Select` in `src/components/ui/`: `appearance: none`, our own chevron (`aria-hidden`) placed with `inset-inline-end` and matching `padding-inline-end`, so the browser's arrow never sits on the field's edge.
- File inputs go through one shared file chooser (a visually hidden `<input type="file">` with a styled button and the chosen file's name, keyboard reachable, with a visible label). A bare file input shows the browser's own "No file chosen" text, in the browser's language, not the app's.

## SECURITY_RULES
- Two layers, both required: the API checks authentication and role on every route, and RLS enforces the tenant boundary in the database even if a route forgets a filter. Client checks are UX only.
- The tenant comes from the verified token (`decoded.firebase.tenant`, signed by Identity Platform), mapped to the internal tenant on the server. Never from the body, the URL, a header or local storage.
- A valid sign-in alone grants nothing: the user must exist and be active in that tenant's user table. Enterprise SSO users are matched by the identity provider's stable id (for Microsoft Entra, the object id), with the lower-cased principal name as fallback.
- A test asserts that every table in `public` has RLS enabled and forced, and that `app_runtime` owns none of them.
- `security definer` functions are avoided; any that exist set `search_path` explicitly (`public, pg_temp`) and check the caller themselves with `session_user`, never `current_user`, which is the function's owner inside it.
- A limit on what a tenant may see is enforced in RLS too, not only in the API, so a future route that forgets the filter still cannot leak. A policy subquery runs with the tenant's rights and sees nothing in a table the tenant may not read: when the rule depends on such a table (a platform-owned list), the policy calls a narrow `security definer` helper that returns ids only, with the safeguards above, `EXECUTE` revoked from `PUBLIC` and granted to `app_runtime` only, and an owner-and-grants test.
- Firestore and Storage security rules stay deny-all.
- No service-account keys anywhere: CI deploys with Workload Identity Federation, functions run as their own service account, and the database password lives only in Secret Manager.
- Every policy or route-permission change ships with adversarial tests (the wrong role and the wrong tenant are denied).

## TEST_RULES
- Unit tests: Vitest, next to the code as `*.test.js`, or in `tests/unit/`. React components are tested with Testing Library (`@testing-library/react`, `@testing-library/user-event`) in jsdom, inside Vitest, as `*.test.jsx`; one setup file runs `cleanup` after each test.
- Database tests: `tests/db/`, Vitest against the local Postgres, connected as `app_runtime`. One file per table or policy touched, always including a cross-tenant denial case.
- API tests: `functions/test/`, Vitest + supertest on the Express app, with real ID tokens from the Auth emulator and the local Postgres, so RLS runs for real. Mock the database or the Admin SDK only for a path that cannot be produced otherwise (for example a database outage), and say so in the test name.
  <!-- Why: an API test against a mocked database proves the code, not the policy. The tenant boundary lives in the policy. -->
- Every route has at least one allowed test (the right role in the right tenant gets 200) next to its denied tests. A route that only has denied tests would pass even if it always refused.
- A middleware that every route of a kind must use (the auth middleware on every route but `/api/health`; `checkViewOnly` on every tenant write) has a guard test in `functions/test/` that walks the Express router stack, including mounted routers, and fails naming the first route without it. The test proves it can fail with a throwaway app built inside the test, and fails loudly on a route path it cannot resolve.
  <!-- Why: "remember to mount it" is forgotten on the third feature. A guard test turns the rule into a red CI run. -->
- E2E: Playwright in `e2e/`, projects `desktop` and `mobile`, against the emulators and the local Postgres with seeded invented data (`db/seed.sql`). SAML and OIDC cannot be emulated: E2E signs in Auth emulator users inside the right tenant, and enterprise SSO is checked by hand against a test identity provider before release.
- E2E sign-in happens once per run: a `setup` project signs in and saves `storageState({ path: 'e2e/.auth/<role>.json', indexedDB: true })` (Firebase Auth keeps its session in IndexedDB); the other projects depend on it and load that state. Tests of the sign-in flow itself opt out with `test.use({ storageState: { cookies: [], origins: [] } })`. `e2e/.auth/` is git-ignored. In the emulator's Google sign-in page, pick the account with `popup.getByText(email).first()` (the email appears twice). Workers are capped at 2, since all tests share one emulator. Never raise timeouts to hide contention.
  <!-- Why: signing in through the emulator popup in every beforeEach made 1 to 5 tests time out per run, different ones each time. -->
- Data an E2E test creates gets a random suffix (`crypto.randomUUID().slice(0, 8)`), never `Date.now()`: two workers can start in the same millisecond, and the second hits a duplicate-name error that looks like a timeout.
- An E2E assertion never depends on the total of a table other tests share (a global list, a template every new tenant copies): the desktop and mobile projects run against the same database at once. Assert a difference (read the count before, expect count + n after) or a count scoped to a tenant the test created.
- `allTextContents()`, `textContent()` and `count()` read once and never wait. Right after opening a dialog or a page, read with a web-first assertion or `expect.poll(...)`; an immediate read can return an empty list on a slow CI runner and pass locally.
- A route with a child id under a parent id (`/departments/:id/custom-skills/:cid`) gets adversarial tests for a child of another parent in the same tenant and of another tenant, besides the usual role and tenant checks: the `WHERE parent_id = $n` filter is the only thing tying them.
- Playwright runs with `trace: 'on-first-retry'`, and the CI artifact includes `test-results/`, so a failing CI test always leaves a trace.
- Keyboard tests on a native `<select>` press ArrowDown without Enter. On macOS desktop Chromium ArrowDown opens the popup and the test fails locally; CI on Linux is the gate. Opening a file chooser with Enter sometimes does nothing in Chromium: wait for the `filechooser` event and retry the key press a few times.
- When a screen renders both a desktop table and mobile cards and CSS hides one, locators are scoped to the visible container (`testInfo.project.name` picks it). A check that something is hidden must look in the container that would show it; otherwise it passes even when the feature is broken.

## Multi-tenant
- Identity Platform multi-tenancy: one identity tenant per customer. The `tenants` table maps `idp_tenant_id` to the internal `id`. The client sets `auth.tenantId` before sign-in, resolved from the tenant's sign-in URL.
- Every tenant-owned table has `tenant_id uuid not null references tenants(id)` with an index, and policies `using (tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid)` with the same `with check`. With no tenant set, the setting is null or an empty string, `nullif` turns both into null, and no rows match (fail closed).
  <!-- Why: on a pooled connection a transaction-scoped setting reverts to '' (not null) after its first use, and ''::uuid throws instead of matching nothing. -->
- Platform-owned rows and tenant-owned rows never share a table with a nullable `tenant_id` (a global template and each tenant's copy of it are two tables of the same shape). With a nullable `tenant_id`, a unique index on `(tenant_id, name)` lets the platform rows repeat (NULLs are distinct), and a composite foreign key that includes `tenant_id` is not checked when it is NULL, so a row can point across tenants and survive tenant deletion. Copying the template into a new tenant stays one `INSERT ... SELECT` per table.
- A shared lookup table that one tenant's action can fill (names from a tenant's import file) needs a decision per table: can a name be specific to one customer? If yes, a tenant reads only the rows its own data uses (enforced in RLS as above). If no, the spec says the names are shared and the screen that adds one says it appears in every tenant.
- The `tenants` table has `active boolean not null default true`. `app_runtime` may only `select`, and a policy limits it to active tenants. Only `app_owner` (migrations) and platform-admin routes change tenants.
- Platform-level tables (the tenants list, platform admins) have no `tenant_id`, are reached only by platform-admin routes, and give no path into tenant data unless a spec says so.
- Platform admins (the app owner's staff who create and configure tenants), when a spec needs them:
  - Their own sign-in at project level (no tenant), their own middleware (`requirePlatformAuth`) and their own router under `/api/platform`, never mounted through the tenant auth middleware. Checks in order: valid token (else 401); no `firebase.tenant`, `email_verified` true, sign-in provider in an allowlist, lower-cased email in `platform_admins` (else 403); database error 500.
  - `withPlatform(fn)`, a sibling of `withTenant`, sets `app.context = 'platform'` (transaction-scoped) and never sets `app.tenant_id`. Policies that let `app_runtime` insert or update `tenants`, or read `platform_admins`, require that context.
  - `platform_admins` has no write grant for `app_runtime`: the first admin is added by hand in Cloud SQL Studio after the first deploy (`docs/deploy-setup.md`), never through the API.
  - Creating a tenant also creates its Identity Platform tenant, in this order: duplicate check, create the identity tenant (sign-in methods off until configured), then insert the row and its audit entry in one transaction. If the insert fails, delete the identity tenant; if that fails too, log its id as an orphan.
  - Right after creating the identity tenant, set `inheritance.emailSendingConfig = true` on it (Identity Toolkit REST `PATCH .../tenants/<id>?updateMask=inheritance.emailSendingConfig`; the Admin SDK has no field for it). A failure rolls back like a failed insert. Skip it under the Auth emulator.
    <!-- Why: tenants do not inherit the project's email settings by default, so every company's sign-in emails kept the firebaseapp.com sender after the custom sender domain was verified. -->
- Sign-in hardening, for every tenant that signs in with email link, Google or Microsoft:
  - Password sign-up is off in every tenant. The Admin SDK cannot express it: `emailSignInConfig: { enabled: true, passwordRequired: false }` sets `allowPasswordSignup: true`. Create the identity tenant without `emailSignInConfig`, then, and on every email-link change, call the Identity Toolkit v2 tenant `PATCH ...?updateMask=allowPasswordSignup,enableEmailLinkSignin` with `allowPasswordSignup: false` and `enableEmailLinkSignin` set to the tenant's email-link value (the emulator's endpoint under the Auth emulator). Email link keeps working with password sign-up off.
    <!-- Why: with password sign-up on, anyone with the public API key could create a password account on an employee's address and be matched to that employee by email. -->
  - Blocking functions `beforeCreate` and `beforeSignIn`, both with `idToken: true` and the shared region and service account. For tenant events they take the method from the `eventType` suffix (`:emailLink`, `:google.com`, `:microsoft.com`; a password sign-in is `:password`), never from `providerData[0]` (the account's first provider), and refuse anything outside the allowlist, logging only the method and the tenant id. `beforeSignIn` sets session claims `signin_method` and `signin_email`: for email link the account's lower-cased email, for Google and Microsoft the email of that provider's entry in `providerData`.
  - The auth middleware refuses a `password` token without `signin_method: 'emailLink'` or without `email_verified`, and a token matched to a user by email whose `signin_email` differs from its lower-cased email. For Microsoft, the email check runs only on the path that matches by email (no object id linked yet), so a user whose directory email changes is not locked out.
    <!-- Why: an attacker signed in with their own address, changed the account's email to an employee's, and waited for the employee to click the verification email; the refreshed token then carried the employee's verified email. Session claims are set at sign-in and survive refresh, so the mismatch exposes the change. -->
  - Changing a tenant's sign-in methods applies the Identity Platform changes before the database save, enabling methods first and disabling last, so a failure part way never leaves the tenant with none. If the save fails, restore the previous methods (restores first; skip the removals if any restore fails) and answer 502 `IDP_PARTIAL_UPDATE` when Identity Platform may still differ.
  - A `status` (`active`, `view_only`, `inactive`) is the normal way to stop a tenant. A `checkViewOnly` middleware goes on every tenant write route, enforced by a guard test (see TEST_RULES).
  - Deleting a tenant, only when a spec asks for it: platform admin only, only an inactive tenant, the admin types the tenant's slug (or name) and the server checks it.
    - The database part is one `security definer` function owned by `app_owner`. It checks `session_user` is the runtime role (inside the function `current_user` is the owner) and `app.context = 'platform'`, sets `search_path = public, pg_temp`, uses schema-qualified names, and has `EXECUTE` revoked from `PUBLIC` and granted to the runtime role only. It deletes every row of the tenant, including its audit rows (they hold users' names and emails), and writes the one audit entry that survives. The runtime role gets no `DELETE` grant on those tables.
    - The route locks the tenant row (`for update`), deletes the identity tenant's accounts explicitly (`listUsers`, then `deleteUsers` in batches of up to 1000, about one call a second), deletes the identity tenant (already gone counts as done, so running the deletion again completes a half-finished one), runs the database function, commits, then removes the tenant's files (a failure there is logged, not returned). Each Identity Platform call has its own timeout, and the whole request a budget well under Hosting's 60-second limit, with `lock_timeout` and `statement_timeout` set for the database step.
    - A guard test fails, naming the table, when a table with `tenant_id` or a foreign key to `tenants` or the users table is not deleted by the function; it proves it can fail with a throwaway table in a rolled-back transaction.
    <!-- Why: neither the docs nor the SDK say that deleting an Identity Platform tenant deletes its accounts, and nothing can check it afterwards. A general DELETE grant would let any future route delete audit rows. -->
  - An `audit_log` table (who, action, target, before and after) written in the same transaction as the change; `app_runtime` gets `insert` and `select` only.
- Adversarial tests: a user of tenant A gets zero rows from tenant B and cannot insert, update or delete there; a query with no tenant set returns zero rows; a token from tenant A cannot be used on a tenant B route; `app_runtime` cannot see an inactive tenant, and its token gets 403.

## Multi-language
All user-facing text is keyed in `src/i18n/<lang>.json` and read through `t()` (react-i18next). The root sets `lang` and `dir` from the active language. A new string is added to every language file in the same commit.

## Baseline
- Scaffold (new project only): `npm create vite@latest <temp-folder> -- --template react` (outside the repo, then merged in; see the init steps), then `npm i firebase react-router-dom`, `npm i -D vitest @playwright/test firebase-tools dbmate pg eslint eslint-config-prettier prettier` (`firebase-tools` pinned in the root `devDependencies`; scripts and CI run it as `npx firebase-tools`, never `npx firebase`, which resolves to the client SDK and has no executable), and `firebase init` for Functions, Hosting and Emulators (Auth, Functions, Hosting). Do not enable Firestore. Ask the owner for the Firebase project id; until then use `demo-<project-name>`.
- In `functions/`: `npm i express pg zod firebase-admin firebase-functions @google-cloud/cloud-sql-connector` and `npm i -D vitest supertest`. `functions/package.json` has `"main"` pointing at the real entry file (for example `src/index.js`); Firebase does not find it otherwise, and Vitest never notices.
- `db/cloud/roles.sql` from `profiles/firebase-postgres-roles.sql`, and `docs/deploy-setup.md` from `profiles/firebase-postgres-deploy.md` with the project id, project number, region, GitHub repository and developer email filled in (placeholders where still unknown).
- `functions/.env.<project-id>` once the real project id is known (until then nothing: emulators run on the `demo-` id and do not load it).
- `docker-compose.yml` with `postgres:16`, and `db/init/01-roles.sql` that creates `app_owner` and `app_runtime` with local, invented passwords (development only; the same file runs in CI). The database name and both local connection URLs go in `.env.example`.
- dbmate settings in `package.json` scripts: migrations in `db/migrations`, `--no-dump-schema`, `DATABASE_URL` connecting as `app_owner`.
- First migration (created with `npm run db:new -- init`): a platform `tenants` table (with `active`) and one tenant-owned table (for example `tenant_settings`), both with RLS enabled and forced, policies and grants to `app_runtime` as in the Multi-tenant rules.
- `firestore.rules` and `storage.rules` that deny all reads and writes, linked from `firebase.json`. They stay deny-all even though the app does not use Firestore or Storage from the client.
- The auth middleware as described in Conventions. There is no users table yet, so it stops after the tenant check. Write both of these in a "Known gaps" section of `docs/architecture.md`: the user lookup arrives with the first users feature; and tokens are not checked for revocation (`verifyIdToken(token, true)`), which is acceptable once the per-request user status check exists.
- `firebase.json`: Hosting rewrite `/api/**` to the `api` function in the chosen region, then the single-page fallback `**` to `/index.html`.
- `vite.config.js` proxies `/api` to the Functions emulator (`http://127.0.0.1:5001/demo-<project-name>/<region>/api`), so the dev server and E2E reach the API at the same path as production.
- `playwright.config.js` loads `.env` and stops with a clear message if `DATABASE_URL_RUNTIME` or `functions/.secret.local` is missing. Its `webServer` list starts the emulators (`--project demo-<project-name>`) and Vite; `PLAYWRIGHT_SKIP_EMULATORS=1` skips the emulators when they already run. Projects: `setup` (signs in once, see TEST_RULES), then `desktop` and `mobile`, which depend on it.
- Smoke tests:
  - Unit: one Vitest test.
  - Database: RLS enabled and forced on every `public` table, and `app_runtime` owns none; cross-tenant select, insert, update and delete are denied; no tenant set returns zero rows; an inactive tenant is invisible to `app_runtime`.
  - API: `GET /api/health` returns 200; `GET /api/me` returns 401 without a token, 403 for a token with no tenant, 403 for an unknown or inactive tenant, 200 for an active tenant, and 500 (not 401) when the database fails.
  - E2E: one test.
  - Functions load: `npx firebase-tools emulators:exec --only functions --project demo-<project-name> "curl -sf <emulator-url>/api/health"` returns 200. It proves Firebase can load the function, which Vitest never checks.

## Owner setup
The Google Cloud and GitHub steps `/agentic-init` cannot do are in `docs/deploy-setup.md` (copied from `profiles/firebase-postgres-deploy.md`). In the final report, point the owner to it and list its steps as a checklist. Every step in it was needed on a real first deploy, including the temporary roles and the organization-policy cases, so do not shorten it.

## CI
- Add a `postgres:16` service container, run `db/init/01-roles.sql` with `psql`, then `npm run db:migrate`, then load `db/seed.sql` exactly as `npm run db:reset` does locally (same role, `app_owner`, never the `postgres` superuser, so RLS still applies).
  <!-- Why: without the seed, E2E signs in a user the database does not know; the API answers 403 and the test times out with no clue. -->
- After each E2E step, `actions/upload-artifact` with `if: failure()` for `test-results/` and `playwright-report/`, 7-day retention, so a CI-only failure comes with the page state.
- Add `actions/setup-java` (Java 21) before tests so the emulators can run.
- Split the checks into parallel jobs, each with its own steps:
  - `static`: lint (root and functions), check-copy and unit (`npm test`). No services. It still needs the demo `VITE_*` values at job level, because component tests import the Firebase client.
  - `backend`: the Postgres service, roles, migrations and seed, then database (`npm run test:db`) and API (`npm run test:api`) tests, and the functions-load smoke test from Baseline.
  - `e2e`: a matrix of two jobs with `fail-fast: false` and a job name that reads well when the job is skipped (GitHub does not expand `matrix.*` for a skipped job, so `e2e (${{ matrix.name }})` shows up literally on `main`), desktop projects in one and mobile projects in the other (every setup project runs through its dependencies). List every Playwright project explicitly, including the ones added for signed-in roles: a project missing from the command never runs in CI.
  - `pwa`: the production-build PWA tests.
  <!-- Why: one serial job took 12-13 minutes and ran twice per feature. Split, the PR run took about 7 minutes, including role projects that the old command had silently left out. -->
- E2E runs on pull requests and manual runs only. A push to `main` runs `static`, `backend` and `pwa`, then deploys: the PR already ran the E2E on the same code. With no branch protection, the rule "never merge a PR whose E2E is red, and update the branch first if `main` moved" is the owner's.
  <!-- Why: this cut the main run from about 17 minutes to 4, deploy included. -->
- A `changes` job decides, on both pull requests and pushes, whether only tooling files changed (`product/`, `docs/`, `specs/`, `feature-index/`, `.claude/`, `.githooks/`, `*.md`). On such a PR skip `backend`, `e2e` and `pwa`; on such a push skip the deploy.
- Workflow-level `concurrency: { group: ci-${{ github.event.pull_request.number || github.ref }}, cancel-in-progress: ${{ github.event_name == 'pull_request' }} }`, so a new push to a PR (the docs hook adds one after every commit) cancels the older run, and a `main` run is never cancelled.
- Cache `~/.cache/ms-playwright` keyed by the installed `@playwright/test` version (on a hit run only `npx playwright install-deps chromium`), and `~/.cache/firebase/emulators`.
- Demo `VITE_*` values live on each job that needs them, never at workflow level, where they could reach the deploy build.
- Keep Playwright at 2 workers in CI as locally: the parallelism comes from the matrix, and all workers in a job share one emulator.
- GitHub Variables, the same names everywhere (`docs/deploy-setup.md`, `ci.yml`, `.env.example`): `FIREBASE_PROJECT_ID`, `GCP_REGION`, `CLOUD_SQL_INSTANCE`, `WIF_PROVIDER`, `DEPLOY_SERVICE_ACCOUNT`, `VITE_FIREBASE_API_KEY`, `VITE_FIREBASE_AUTH_DOMAIN`, `VITE_FIREBASE_APP_ID`, `VITE_FIREBASE_MESSAGING_SENDER_ID`. No GitHub Secrets are needed. In `.env.example` they appear only as a comment, never as `NAME=`: an empty line there would override the local values above it.
- Deploy job (push to `main` only, `needs` `static`, `backend`, `pwa` and `changes`, `concurrency` without cancel-in-progress, permissions `contents: read` and `id-token: write`):
  1. `google-github-actions/auth` with `vars.WIF_PROVIDER` and `vars.DEPLOY_SERVICE_ACCOUNT`. No keys.
  2. The Cloud SQL Auth Proxy at a pinned version on `127.0.0.1:5432`.
  3. Migrations: read `DB_OWNER_PASSWORD` with `gcloud secrets versions access`, `echo "::add-mask::..."` before any use, and run `dbmate up` as `app_owner` with `sslmode=disable` (the proxy encrypts). The password stays inside that step.
  4. Build with `VITE_USE_EMULATORS=false` and the `vars.VITE_*`.
  5. `npx firebase-tools deploy --only hosting,functions --project ${{ vars.FIREBASE_PROJECT_ID }} --non-interactive`.
  6. Health check that fails the job on anything but 200: `curl -fsS --retry 5 --retry-delay 10 https://<project-id>.web.app/api/health`. A check that passes on 403 hides a function nobody can call.
- Preview job (pull requests from the same repository only, `needs: [static, changes]`, skipped when `changes` reports tooling-only files, since the site would not differ, permissions `contents: read`, `id-token: write`, `pull-requests: write`): same auth and build, `npx firebase-tools hosting:channel:deploy pr-<number> --expires 7d --json`, read the channel URL from the JSON, and post or update one PR comment with it (for example `gh pr comment --edit-last` falling back to a new comment, with `GH_TOKEN: ${{ github.token }}`). Hosting only: no functions, no migrations. The preview's `/api` calls reach the live function.
- Leave both jobs commented out until `docs/deploy-setup.md` is done. The pull request that enables them runs the preview first; merging it is the first deploy.
