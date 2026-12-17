# Deploy setup (Google Cloud + GitHub)

<!-- Copied by /agentic-init to docs/deploy-setup.md with the placeholders filled in.
     <project-id>, <project-number>, <region>, <github-repo> (owner/name), <developer-email>.
     Every step here was needed on a real first deploy. Do them in order, before enabling the deploy job. -->

One-time setup so that every merge to `main` deploys automatically and every pull request gets a preview URL. The developer does it with their own account. The project owner is needed only for step 0.

Most steps are copy-paste into **Cloud Shell** (console.cloud.google.com, project selected, the `>_` icon). Passwords are never typed or shown: they are generated straight into Secret Manager.

**Order:** steps 0 to 2, then run `db/cloud/roles.sql` (step 3), then steps 4 to 8, then enable the deploy job in CI. The merge that enables it is the first deploy.

## Step 0: access (project owner, about 10 minutes)

- Create the Firebase project, upgrade it to Blaze, and set a budget alert.
- **GitHub Actions minutes (private repository):** the free plan includes a monthly quota, and a new organization often has an Actions budget of $0, which blocks CI when the quota runs out ("Usage blocked"). In the organization's Settings -> Billing and licensing: add a payment method, then in Budgets and alerts edit the Actions budget to a small cap (for example $30 a month). Leave the other $0 budgets (Packages, Git LFS, Codespaces) as they are.
- Grant the developer these roles (Console: IAM & Admin -> IAM -> Grant access):
  - `Editor`
  - `Project IAM Admin` (lets the developer grant the narrow, temporary roles below)
  - `Service Account Admin`
- **If the project is in the client's Google Workspace organization**, granting an outside address fails with `IAM policy update failed ... Domain Restricted Sharing`. The owner lifts it for this project only, in Cloud Shell:

  ```bash
  cat > policy.yaml <<'EOF'
  name: projects/<project-id>/policies/iam.allowedPolicyMemberDomains
  spec:
    rules:
    - allowAll: true
  EOF
  gcloud org-policies set-policy policy.yaml
  ```

  Newer organizations may also enforce `iam.managed.allowedPolicyMembers`: turn its enforcement off for the project (IAM & Admin -> Organization Policies -> the policy -> Manage policy -> Override parent's policy -> Enforcement: Off). Check both with `gcloud org-policies describe <policy> --project=<project-id> --effective`, then grant the roles with `gcloud projects add-iam-policy-binding`.

## Step 1: Cloud Shell variables and APIs

Run this line again every time Cloud Shell restarts:

```bash
export PROJECT=<project-id> PROJECT_NUMBER=<project-number> REGION=<region> INSTANCE=app-db DB=app ME=<developer-email>
gcloud config set project $PROJECT
```

Enable every API the first deploy needs, so it does not stop on them one by one:

```bash
gcloud services enable sqladmin.googleapis.com secretmanager.googleapis.com cloudfunctions.googleapis.com run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com iamcredentials.googleapis.com sts.googleapis.com identitytoolkit.googleapis.com firebasehosting.googleapis.com cloudresourcemanager.googleapis.com compute.googleapis.com eventarc.googleapis.com pubsub.googleapis.com storage.googleapis.com firebaseextensions.googleapis.com cloudbilling.googleapis.com firebase.googleapis.com
```

**Identity Platform** (in the browser): enable it from **Cloud Console** -> Identity Platform -> Enable. The "Upgrade" button in the Firebase console requires Owner; the Cloud Console path works with Editor. Then, if the app is multi-tenant: Identity Platform -> Settings -> Security -> **Allow tenants** -> Save.

## Step 2: database server and passwords

```bash
gcloud sql instances create $INSTANCE --database-version=POSTGRES_16 --edition=ENTERPRISE --tier=db-f1-micro --region=$REGION --storage-type=SSD --storage-size=10 --storage-auto-increase --backup-start-time=01:00 --enable-point-in-time-recovery --deletion-protection
gcloud sql databases create $DB --instance=$INSTANCE
for S in DB_ADMIN_PASSWORD DB_OWNER_PASSWORD DB_PASSWORD; do openssl rand -base64 32 | tr -d '/+=\n' | gcloud secrets create $S --data-file=- --replication-policy=user-managed --locations=$REGION; done
```

Editor can create secrets but cannot read them. Give yourself read access to the database secrets only:

```bash
gcloud projects add-iam-policy-binding $PROJECT --member=user:$ME --role=roles/secretmanager.secretAccessor --condition='expression=resource.name.startsWith("projects/'$PROJECT_NUMBER'/secrets/DB_"),title=db-secrets-developer'
```

After a conditional binding exists, every `add-iam-policy-binding` on the project needs an explicit `--condition` (all commands here have one).

Set the admin password (wait a minute after the grant above):

```bash
gcloud sql users set-password postgres --instance=$INSTANCE --password="$(gcloud secrets versions access latest --secret=DB_ADMIN_PASSWORD)"
```

Do not create the app users with `gcloud sql users create`: those join `cloudsqlsuperuser`. Step 3 creates them in SQL.

## Step 3: app roles

1. Show the admin password (only to you): `gcloud secrets versions access latest --secret=DB_ADMIN_PASSWORD; echo`
2. Console: SQL -> `app-db` -> **Cloud SQL Studio**. Database `app`, user `postgres`, that password.
3. Paste all of `db/cloud/roles.sql` and Run.
4. Set the two passwords from Secret Manager:

   ```bash
   gcloud sql users set-password app_owner --instance=$INSTANCE --password="$(gcloud secrets versions access latest --secret=DB_OWNER_PASSWORD)"
   gcloud sql users set-password app_runtime --instance=$INSTANCE --password="$(gcloud secrets versions access latest --secret=DB_PASSWORD)"
   ```

5. Run the check query at the end of `roles.sql` again. `app_owner` and `app_runtime` must show `in_cloudsqlsuperuser = false` and `rolbypassrls = false`. If not, stop.
6. Close Cloud Shell so the admin password does not stay on screen.

## Step 4: the API's service account

```bash
gcloud iam service-accounts create app-api --display-name="API runtime"
gcloud projects add-iam-policy-binding $PROJECT --member=serviceAccount:app-api@$PROJECT.iam.gserviceaccount.com --role=roles/cloudsql.client --condition=None
```

Access to the runtime password goes **on the secret itself**. `firebase deploy` checks the secret's own policy and otherwise tries to grant it, which the deploy account cannot do. Setting a secret's policy needs a temporary role:

```bash
gcloud projects add-iam-policy-binding $PROJECT --member=user:$ME --role=roles/secretmanager.admin --condition='expression=resource.name.startsWith("projects/'$PROJECT_NUMBER'/secrets/DB_"),title=db-secrets-admin-temp'
gcloud secrets add-iam-policy-binding DB_PASSWORD --member=serviceAccount:app-api@$PROJECT.iam.gserviceaccount.com --role=roles/secretmanager.secretAccessor
gcloud projects remove-iam-policy-binding $PROJECT --member=user:$ME --role=roles/secretmanager.admin --condition='expression=resource.name.startsWith("projects/'$PROJECT_NUMBER'/secrets/DB_"),title=db-secrets-admin-temp'
```

## Step 5: GitHub -> Google without keys (Workload Identity Federation)

Creating the pool needs a temporary role:

```bash
gcloud projects add-iam-policy-binding $PROJECT --member=user:$ME --role=roles/iam.workloadIdentityPoolAdmin --condition=None
```

Wait a minute, then:

```bash
gcloud iam workload-identity-pools create github --location=global --display-name="GitHub Actions"
gcloud iam workload-identity-pools providers create-oidc github-repo --location=global --workload-identity-pool=github --issuer-uri="https://token.actions.githubusercontent.com" --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref" --attribute-condition="assertion.repository=='<github-repo>'"
gcloud iam service-accounts create github-deployer --display-name="GitHub deploy"
for R in roles/firebasehosting.admin roles/cloudfunctions.admin roles/run.admin roles/artifactregistry.writer roles/cloudbuild.builds.editor roles/secretmanager.viewer roles/cloudsql.client roles/serviceusage.serviceUsageConsumer roles/firebase.viewer; do gcloud projects add-iam-policy-binding $PROJECT --member=serviceAccount:github-deployer@$PROJECT.iam.gserviceaccount.com --role=$R --condition=None --quiet >/dev/null && echo "ok $R"; done
gcloud projects add-iam-policy-binding $PROJECT --member=serviceAccount:github-deployer@$PROJECT.iam.gserviceaccount.com --role=roles/secretmanager.secretAccessor --condition='expression=resource.name.startsWith("projects/'$PROJECT_NUMBER'/secrets/DB_OWNER_PASSWORD"),title=db-owner-password-only'
for SA in app-api@$PROJECT.iam.gserviceaccount.com $PROJECT_NUMBER-compute@developer.gserviceaccount.com $PROJECT@appspot.gserviceaccount.com; do gcloud iam service-accounts add-iam-policy-binding $SA --member=serviceAccount:github-deployer@$PROJECT.iam.gserviceaccount.com --role=roles/iam.serviceAccountUser; done
gcloud iam service-accounts add-iam-policy-binding github-deployer@$PROJECT.iam.gserviceaccount.com --role=roles/iam.workloadIdentityUser --member="principalSet://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github/attribute.repository/<github-repo>"
gcloud iam workload-identity-pools providers describe github-repo --location=global --workload-identity-pool=github --format="value(name)"
```

Keep the last line's output for `WIF_PROVIDER`. Then remove the temporary role:

```bash
gcloud projects remove-iam-policy-binding $PROJECT --member=user:$ME --role=roles/iam.workloadIdentityPoolAdmin --condition=None
```

`firebase deploy` needs `actAs` on the default App Engine account (`<project-id>@appspot`) even though the function runs as `app-api`. That is why it is in the loop above. If the appspot or compute account does not exist yet, wait a minute after enabling the APIs and run that line again.

## Step 6: build service account and Artifact Registry

In an organization, the default compute account gets no roles automatically, and Cloud Build runs as it. Without this, building the function fails with "missing permission on the build service account":

```bash
gcloud projects add-iam-policy-binding $PROJECT --member=serviceAccount:$PROJECT_NUMBER-compute@developer.gserviceaccount.com --role=roles/cloudbuild.builds.builder --condition=None
```

A non-interactive deploy fails if the functions image repository has no cleanup policy. Create the repository, then set the policy from a machine where you are signed in to Firebase:

```bash
gcloud artifacts repositories create gcf-artifacts --repository-format=docker --location=$REGION --description="Cloud Functions images"
```

```bash
firebase functions:artifacts:setpolicy --project <project-id> --location <region> --days 7
```

## Step 7: web app and GitHub variables

Firebase console -> Project settings -> General -> Your apps -> Web (`</>`) -> nickname -> Register app (do not tick Hosting). Keep `apiKey`, `appId` and `messagingSenderId`. They are public: every browser receives them.

`authDomain` is the app's own domain, not the `<project-id>.firebaseapp.com` Firebase shows: on iPhone, Safari separates storage between domains and Google sign-in fails with "missing initial state". Add the matching sign-in handler to Google: Console -> Google Auth Platform -> Clients -> the Web client (auto created by Google Service) -> Authorized redirect URIs -> add `https://<project-id>.web.app/__/auth/handler` -> Save. When a custom domain is connected, add `https://<custom-domain>/__/auth/handler` the same way and switch the variable to that domain.

GitHub repository -> Settings -> Secrets and variables -> Actions -> **Variables** (not Secrets; none of these is secret). One variable per form:

| Name | Value |
|---|---|
| `FIREBASE_PROJECT_ID` | `<project-id>` |
| `GCP_REGION` | `<region>` |
| `CLOUD_SQL_INSTANCE` | `<project-id>:<region>:app-db` |
| `WIF_PROVIDER` | output of step 5 (`projects/<project-number>/locations/global/...`) |
| `DEPLOY_SERVICE_ACCOUNT` | `github-deployer@<project-id>.iam.gserviceaccount.com` |
| `VITE_FIREBASE_API_KEY` | `apiKey` |
| `VITE_FIREBASE_AUTH_DOMAIN` | `<project-id>.web.app` (later the custom domain), **not** the `authDomain` Firebase shows |
| `VITE_FIREBASE_APP_ID` | `appId` |
| `VITE_FIREBASE_MESSAGING_SENDER_ID` | `messagingSenderId` |

## Step 8: check, enable, first deploy

```bash
gcloud sql instances describe $INSTANCE --format="value(state)"      # RUNNABLE
gcloud secrets list --format="value(name)"                           # the three DB_ secrets
gcloud iam service-accounts list --format="value(email)"             # app-api and github-deployer
gcloud projects get-iam-policy $PROJECT --flatten="bindings[].members" --filter="bindings.members:$ME" --format="value(bindings.role)"   # no temporary roles left
```

Then enable the deploy and preview jobs in CI (a pull request). The preview job runs on that pull request and proves the GitHub -> Google connection before anything reaches the live site. Merging it is the first deploy.

**After the first deploy:** in an organization, Firebase may not make the function public, and `/api/health` answers 403 "Your client does not have permission". Check with `gcloud run services get-iam-policy api --region=$REGION`. If there is no `allUsers`, add it once with a temporary role:

```bash
gcloud projects add-iam-policy-binding $PROJECT --member=user:$ME --role=roles/run.admin --condition=None
gcloud run services add-iam-policy-binding api --region=$REGION --member=allUsers --role=roles/run.invoker
gcloud projects remove-iam-policy-binding $PROJECT --member=user:$ME --role=roles/run.admin --condition=None
```

This is safe by design: every route except `/api/health` requires a verified token. The binding survives later deploys.

## When a feature needs more (before merging that feature)

Do only the parts the feature uses, before its pull request is merged, and tick them in the pull request.

- **Google sign-in:** Firebase console -> Authentication -> Sign-in method -> Add provider -> Google -> Enable. Set "Public-facing name" to the product name (users see it on Google's consent screen; the default `project-<number>` looks broken) and the support email to a real address. Save.
- **The API creates identity tenants** (multi-tenant apps that add customers from the app): Allow tenants is on (step 1), and the API's account may manage tenants:

  ```bash
  gcloud projects add-iam-policy-binding $PROJECT --member=serviceAccount:app-api@$PROJECT.iam.gserviceaccount.com --role=roles/identityplatform.admin --condition=None
  ```

  Never add a tenant by hand in the console: the app creates each one together with its database row.
- **Files in Cloud Storage** (uploads read through signed URLs): one bucket, access on the bucket only, and the right to sign URLs as itself. Put the bucket name in `functions/.env.<project-id>`.

  ```bash
  gcloud storage buckets create gs://$PROJECT-files --location=$REGION --uniform-bucket-level-access --public-access-prevention
  gcloud storage buckets add-iam-policy-binding gs://$PROJECT-files --member=serviceAccount:app-api@$PROJECT.iam.gserviceaccount.com --role=roles/storage.objectAdmin
  gcloud iam service-accounts add-iam-policy-binding app-api@$PROJECT.iam.gserviceaccount.com --member=serviceAccount:app-api@$PROJECT.iam.gserviceaccount.com --role=roles/iam.serviceAccountTokenCreator
  ```

- **New secrets for a feature** (for example OAuth client credentials): create each one in Cloud Shell so the value is never shown or stored in the shell history, and put `--project` in every command instead of relying on variables (a new Cloud Shell session has none):

  ```bash
  read -rs V && printf '%s' "$V" | gcloud secrets create <NAME> --project=<project-id> --data-file=- --replication-policy=user-managed --locations=<region>; unset V
  ```

  Paste the value, press Enter (nothing appears). A wrong value gets a new version (`gcloud secrets versions add`), never a second secret. Access for the API's account goes on each secret, given by the project owner (Editor cannot set a secret's policy):

  ```bash
  gcloud secrets add-iam-policy-binding <NAME> --project=<project-id> --member=serviceAccount:app-api@<project-id>.iam.gserviceaccount.com --role=roles/secretmanager.secretAccessor
  ```

  Check the content without printing a secret: `gcloud secrets versions access latest --secret=<NAME> --project=<project-id> | wc -c`.
- **A secret that unlocks data beyond one tenant** (for example an app-only credential that reads every customer's directory): the functions that use it run as their own service account (for example `app-sync@<project-id>.iam.gserviceaccount.com`), and only that account gets `secretAccessor` on that secret. The public `api` keeps `app-api` and must not reach it. Before concluding who can read a secret, list each `secretmanager` binding with its members **and its condition**: a project-level `secretAccessor` with a condition such as `resource.name.startsWith("projects/<number>/secrets/DB_PASSWORD")` reaches one secret, without a condition it reaches all of them.

  ```bash
  gcloud projects get-iam-policy $PROJECT --format=json | python3 -c "import json,sys; [print(b['role'], b['members'], b.get('condition',{}).get('expression','NO CONDITION')) for b in json.load(sys.stdin)['bindings'] if 'secretmanager' in b['role']]"
  gcloud secrets get-iam-policy <NAME> --project=$PROJECT --format="value(bindings.role,bindings.members)"
  ```

  `gcloud policy-troubleshoot iam` answered `INVALID_ARGUMENT` for a secret: do not rely on it.
  <!-- Why: a role list without conditions made the API account's DB_PASSWORD-only grant look project-wide, and a correct setup was almost changed on that reading. -->
- **Google sign-in per tenant** (the API turns Google on for a tenant): the Web client's ID and secret go into two secrets. Google shows a client secret only once, when it is created: if it is hidden, add a new one (Credentials -> the Web client -> Client secrets -> Add secret) and leave the old one enabled, since the project-level Google provider uses it. Set the OAuth consent screen to "In production", or only test users can sign in.
- **Microsoft sign-in:** one multi-tenant app registration for all tenants, in the app owner's Microsoft Entra (an owner without Microsoft 365 opens a free Azure account first; it creates the directory, and its creator is Global Administrator). Supported account types: "Accounts in any organizational directory (Multitenant)", never the option with personal accounts. Redirect URIs (Web): `https://<project-id>.web.app/__/auth/handler`, `https://<project-id>.firebaseapp.com/__/auth/handler` and the custom domain's. API permissions: Microsoft Graph, Delegated, `openid`, `email`, `profile`. The secret is the client secret's **Value** (shown once), not its Secret ID; the client ID is the Application (client) ID on the app's Overview, not the Directory (tenant) ID. Set a reminder before the secret expires: when it does, Microsoft sign-in stops for every tenant. For tests, create one user in that directory (Users -> New user): the owner's own Microsoft account is personal and is rejected by design. Users see an "unverified" consent screen on first sign-in; a customer's IT admin removes it for their users with `https://login.microsoftonline.com/<customer-tenant-id>/adminconsent?client_id=<application-id>`.
- **Directory sync through Microsoft Graph** (an application permission such as `User.Read.All`, used without a signed-in user):
  - Add it on the same app registration: API permissions -> Add a permission -> Microsoft Graph -> **Application permissions**. Do not grant admin consent for the owner's own directory. Every customer that consented before must consent again, and only a Global Administrator or Privileged Role Administrator can grant an application permission (a Cloud Application Administrator cannot).
  - Give the sync its own client secret, in its own Secret Manager entry with its own expiry reminder, so rotating one never breaks sign-in. Store it as in "A secret that unlocks data beyond one tenant".
  - Give the consent link a page of the app's own: register `https://<app-domain>/admin-consent` as a Web redirect URI, and add `&redirect_uri=https%3A%2F%2F<app-domain>%2Fadmin-consent` to the link. Without it, Microsoft returns to `/__/auth/handler`, which shows "Unable to process request due to missing initial state" to the customer's admin.
  - A guest account in the owner's directory may be unable to change the app registration even as its owner (guest access restrictions). The directory admin then gives it the Cloud Application Administrator role, Active and not Eligible.
  - Test before the customer meeting, in a separate test directory: consent, preview, apply, sign-in of a synced user, and a user blocked in the directory being deactivated. Create the test users in the portal: the bulk-create CSV has no manager or employee ID columns, and its "Block sign in = Yes" left an account enabled.
- **Background jobs** (Cloud Tasks task-queue functions, `onTaskDispatched`, optionally started by a scheduled function):
  - Enable `cloudtasks.googleapis.com`, and `cloudscheduler.googleapis.com` for a schedule.
  - `firebase-admin`'s `taskQueue().enqueue()` signs the task's OIDC token as the **calling** function's runtime account, with no option for another. So the enqueuing account needs `roles/cloudtasks.enqueuer`, `roles/cloudfunctions.viewer` and `roles/iam.serviceAccountUser` on itself, and each task function's `invoker` list in code must include every account that enqueues to it (the `api` account for a button, the scheduler's account for a nightly run).
  - The deploy account needs `roles/cloudtasks.admin`, `roles/cloudscheduler.admin` and `roles/iam.serviceAccountUser` on every runtime account it deploys as.
  - After the deploy, check each task function's invokers with `gcloud run services get-iam-policy <service> --region=$REGION`. A missing grant shows as `functions/permission-denied` at enqueue, or as a 403 with `run.routes.invoke` in the task function's request log. With `retryConfig.maxAttempts: 1` the task is then dropped, and its job waits for the reaper.
  - An invoker added by hand (it needs `roles/run.admin` for the owner, removed right after) is overwritten by the next deploy unless the code's `invoker` list has it.
  <!-- Why: a plan assumed tasks were signed as the task function's own account. The first real run failed at enqueue, then at dispatch. -->
- **Blocking functions** (for example `beforeUserSignedIn`): the deploy registers them in Identity Platform, which needs a role for the deploy account:

  ```bash
  gcloud projects add-iam-policy-binding $PROJECT --member=serviceAccount:github-deployer@$PROJECT.iam.gserviceaccount.com --role=roles/firebaseauth.admin --condition=None
  ```

  After the deploy, check the registration through the API, not the console page. The console's Identity Platform -> Settings -> Triggers page can show "None" for functions that are registered (2nd-gen functions do not appear in its list) or a stale red warning about a deleted function. Never press Save on that page while it shows "None": it can unregister the functions. A deploy updates the code behind the same function URI, so the registration's `updateTime` does not change; to confirm new code runs, check the newest revision's time in Cloud Run.
  <!-- Why: the page showed "None" for both triggers right after a deploy that had registered them. -->
  The API check: `curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" -H "X-Goog-User-Project: $PROJECT" https://identitytoolkit.googleapis.com/admin/v2/projects/$PROJECT/config | grep -A8 blockingFunctions` shows the function URI (in your region) and `"idToken": true`. A function deployed to a wrong region stays there: CI deploys never delete functions. Find it with `gcloud run services list` (the REGION column) and delete it with `gcloud functions delete <name> --region=<wrong-region> --gen2`.
- **Sign-in hardening** (after the deploy that adds it; see the profile): no tenant may allow password sign-up. List them (`curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" -H "X-Goog-User-Project: $PROJECT" "https://identitytoolkit.googleapis.com/v2/projects/$PROJECT/tenants?pageSize=100" | grep -E '"name"|allowPasswordSignup|enableEmailLinkSignin'`): a missing `allowPasswordSignup` means false. Tenants created before the change are fixed once with `PATCH .../v2/projects/$PROJECT/tenants/<id>?updateMask=allowPasswordSignup` and `{"allowPasswordSignup":false}`. Prove it with a sign-up attempt on an invented address, which must answer `OPERATION_NOT_ALLOWED`: `curl -s -X POST "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=<web-api-key>" -H "Content-Type: application/json" -d '{"email":"probe@example.invalid","password":"Probe-12345!","tenantId":"<tenant-id>"}'`. Then, in a test tenant: email-link sign-in works (its event type is `:emailLink`), a new tenant created from the app accepts email link, and an email-link session is still signed in after more than an hour (the session claims survive a token refresh).
- **A migration that drops or rewrites columns:** take an on-demand Cloud SQL backup before merging (`gcloud sql backups create --instance=<instance> --project=<project-id> --description="before <feature>"`, then check it is `SUCCESSFUL` with `gcloud sql backups list --instance=<instance> --project=<project-id> --limit 1`), and merge at a quiet time: CI migrates before the new functions are live, so screens that read those columns fail for a few minutes.
- **Each customer that signs in by email link:** if they use Microsoft Defender for Office 365, Safe Links can open the one-time link before the employee does, who then sees "link expired". Their admin adds the action URL host (`https://<project-id>.firebaseapp.com/*`) and the app's domain to "Do not rewrite the following URLs in email" in the Safe Links policy that covers those employees.
- **Custom domain** (for example `app.<company-domain>`):
  1. Hosting -> Add custom domain -> **Advanced**, not Quick setup. Quick setup gives a CNAME, and a CNAME cannot share its name with the email sender's TXT records.
  2. Two rounds of records: a TXT at `_acme-challenge.<sub>`, then, after it verifies, an A record and a TXT `hosting-site=<site>` at `<sub>`.
  3. In the DNS provider's form, the Name/Host is only the part before the company domain (`app`, not `app.<company-domain>`): most providers append the domain, and a full name becomes `app.<company-domain>.<company-domain>`.
  4. Check what the world sees at `https://dns.google/resolve?name=<host>&type=TXT`. With a TTL of hours, resolvers keep the old answer that long after a fix; the same query with mixed-case letters in the name skips that cache and shows the provider's current records.
  5. Email sender (Authentication -> Templates -> the pencil next to From -> Customize domain): add its SPF TXT, verification TXT and two DKIM CNAMEs the same way, Verify, then Apply. Set Reply to a real mailbox. Make existing tenants inherit it (new ones do it in code, see the profile): `PATCH https://identitytoolkit.googleapis.com/v2/projects/<project-id>/tenants/<id>?updateMask=inheritance.emailSendingConfig` with `{"inheritance":{"emailSendingConfig":true}}`. The tenant list returns names with the project number, not its id.
  6. The email action URL (the link inside sign-in emails) cannot be changed on an Identity Platform project: the console and the API answer `EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`. Links keep the firebaseapp.com address; they work.
  7. When the domain shows Connected: Authentication -> Settings -> Authorized domains -> add it (sign-in from it fails until then). Then switch `VITE_FIREBASE_AUTH_DOMAIN` to it (`gh variable set`) and run the CI workflow on `main` by hand (Actions -> CI -> Run workflow): the value is built into the app.
- **First platform admin** (after the deploy that adds platform admins): Cloud SQL Studio, database `app`, user `postgres` (password: step 3, item 1), then `insert into platform_admins (email) values ('<google-email-in-lower-case>');` and check with `select email from platform_admins;`. More admins are added the same way.

## Developer's standing access after setup

`Editor`, `Project IAM Admin`, `Service Account Admin`, and read access to the `DB_` secrets. Nothing else. Tell the project owner which temporary roles were used and that they were removed.
