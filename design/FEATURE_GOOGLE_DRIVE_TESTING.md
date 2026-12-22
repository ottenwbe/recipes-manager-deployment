# Feature: Google Drive source — local test environment setup (Deployment)

Step-by-step guide to test the Google Drive recipe source end-to-end on minikube.
Complements `recipes-manager/design/` (backend) and the chart in `charts/recipe-manager`.

> Test-only setup. Never use the test OAuth client, realm, or values in production.

## Prerequisites

- minikube running; this repo checked out on branch **`fix/drive-token-directory`**
- backend repo checked out on **`fix/drive-client-panic-and-pagination`** (Drive hardening + folder-ID resolution)
- UI repo checked out on **`fix/ui-import-and-source-chips`** (Import button = synchronous import)
- a Google account for testing
- `./scripts/rmctl.sh up` has completed once (see README Quick Start)

## Step 1 — Google Cloud OAuth client

1. In Google Cloud Console create/select a project, enable the **Google Drive API**.
2. Configure the **OAuth consent screen** (type: External or Internal, test users as needed).
3. Create **Credentials → OAuth 2.0 Client ID → Web application** and download `client_secret.json`.
4. Add this **authorized redirect URI** (the backend uses `redirect_uris[0]` verbatim; the Drive source has a fixed ID `9647df42-737e-412d-bfb6-0c95c71f8218`):

   ```
   http://localhost:8080/api/v1/accounts/me/sources/9647df42-737e-412d-bfb6-0c95c71f8218/oauth
   ```

   (Adjust the host if your ingress port differs.)

5. **Scope caveat:** the backend requests `drive.file` (data minimization) — the app only sees files it created or that were explicitly opened with it. A pre-existing recipes folder is therefore **not visible** under `drive.file`. For testing, either
   - temporarily switch the scope in `recipes-manager/internal/features/sources/drive_client.go` (`google.ConfigFromJSON(b, drive.ReadonlyScope)`) — test builds only, never commit; or
   - open a file inside the folder "with" the app once (only that file becomes visible — the folder lookup still needs the folder itself, so prefer the scope switch for testing).

## Step 2 — Chart values (gitignored local values file)

Create `charts/recipe-manager/values-local.yaml` (gitignored) or extend your dev values file:

```yaml
recipesManager:
  drive:
    # CONTENT of client_secret.json (Step 1) — stored in the
    # recipes-manager-secrets Secret and mounted into the backend pod
    # at /etc/recipes-manager-secrets (chart commit c6d3c62).
    secrets: |
      {"web": {"client_id": "...", "client_secret": "...", "redirect_uris": ["http://localhost:8080/api/v1/accounts/me/sources/9647df42-737e-412d-bfb6-0c95c71f8218/oauth"], "auth_uri": "https://accounts.google.com/o/oauth2/auth", "token_uri": "https://oauth2.googleapis.com/token"}}
    # REQUIRED when sources.drive.enabled=true — the backend refuses to start
    # without it. Random string (32+ chars); encrypts per-account token files (AES-256-GCM).
    tokenEncryptionKey: "<random>"
sources:
  drive:
    enabled: true
    # In-pod path of client_secret.json; defaults to the mounted secret path.
    # secrets: ""
    recipesFolder: "Recipes Manager Import"   # default; must match the Drive folder name
    tokenDirectory: "/data/tokens"             # PVC-backed, survives pod restarts
    tokenSize: "100Mi"
```

The chart now renders: config map (`drive.enabled`, `drive.connection.secret.file`,
`drive.recipes.folder`, `drive.token.directory`), the `recipes-manager-secrets`
Secret + read-only mount, env `RECIPES_MANAGER_DRIVE_TOKENENCRYPTIONKEY`, and the
token PVC (`drive_tokens_volume_claim.yml`).

## Step 3 — Build, deploy, forward

```bash
./scripts/rmctl.sh update        # builds images from the current branches and deploys
./scripts/rmctl.sh access        # keep running: ingress on :8080, keycloak on :32173
```

## Step 4 — Prepare the Drive folder

In the test Google account, create a folder named **`Recipes Manager Import`**
(or your `recipesFolder`) and add recipe Google Docs. Each doc must contain the
headings the parser expects — defaults are `Zutaten` / `Zubereitung`
(`drive.recipes.ingredients` / `drive.recipes.instructions`, German because the
recipe docs are German; override in the backend config for English docs).

## Step 5 — Connect the source in the UI

1. Open `http://localhost:8080/`, log in with the seeded Keycloak test user.
   If an OAuth redirect shows the internal name `keycloak:8080`, replace it with
   `localhost:32173` in the browser URL.
2. Sources page → **Connect Source** → Google Drive → complete the Google consent screen.
3. At connect time the backend resolves the recipes folder by name and **persists
   its ID** in the account source config (`folderId`); later syncs use the ID
   (verified via `files.get`), not the name. Check backend logs for
   "Could not resolve recipes folder" if the folder is not visible (see Step 1.5).

## Step 6 — Import and verify

1. Click **Import** on the source card → expect `Imported N recipes successfully!`
   (synchronous PATCH; rate limited to 1/hour per source, 429 + Retry-After otherwise).
2. The card's first chip now shows **Import** (colored by outcome), the second chip
   the date. Export shows **Export** (Drive export itself is read-only → 501 by design).
3. Recipes appear under My Recipes.
4. Token persistence: `kubectl exec -n test-recipes-manager deploy/recipe-manager -- ls -la /data/tokens`
   → one encrypted `token-*.json`, mode 0600. Restart the pod (`kubectl rollout restart ...`)
   and the connection survives via the PVC.

## Alternative: local backend run (no minikube)

Config file searched at `/etc/recipes-manager/`, `~/.recipes-manager/`, `.` (name
`recipes-manager-config`), env overrides via prefix `RECIPES_MANAGER_` (dots → underscores):

```yaml
recipeDB:
  host: mongodb://127.0.0.1:27018
keycloak:
  enabled: true
  address: http://localhost:32173
  host: localhost:32173
  clientID: recipes-manager
  clientSecret: <from keycloak>
drive:
  enabled: true
  connection:
    secret:
      file: /absolute/path/client_secret.json
  recipes:
    folder: "Recipes Manager Import"
  tokenEncryptionKey: "<random>"
  token:
    directory: /tmp/drive-tokens
```

Env equivalents: `RECIPES_MANAGER_DRIVE_ENABLED=true`,
`RECIPES_MANAGER_DRIVE_CONNECTION_SECRET_FILE=...`,
`RECIPES_MANAGER_DRIVE_TOKENENCRYPTIONKEY=...`,
`RECIPES_MANAGER_DRIVE_TOKENDIRECTORY=...`,
`RECIPES_MANAGER_DRIVE_RECIPES_FOLDER=...`.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Backend exits at startup with drive enabled | `tokenEncryptionKey` missing — set `recipesManager.drive.tokenEncryptionKey` (env `RECIPES_MANAGER_DRIVE_TOKENENCRYPTIONKEY`) |
| "recipes folder not found" | `drive.file` scope: folder not visible to the app (Step 1.5); wrong `recipesFolder`; or name is ambiguous → error says so |
| "configured recipes folder … is not a folder or is trashed" | persisted `folderId` stale (folder deleted/renamed/trashed) — reconnect the source to re-resolve |
| 401 from API | not logged in / expired Keycloak session — log in again at `http://localhost:8080/` |
| OAuth redirect to `keycloak:8080` | internal service name — replace with `localhost:32173` in the browser URL |
| 429 on import | sync rate limit (1h success interval, 1m failure backoff per account-source) — see Retry-After |
| Export → 501 | Drive source is read-only by design; use a local source for export tests |
| Empty import | recipe docs must contain the configured ingredients/instructions headings |

## Teardown

Set `sources.drive.enabled: false`, remove `recipesManager.drive.secrets` /
`tokenEncryptionKey` from your local values, then `./scripts/rmctl.sh update`.
The token PVC (`recipes-manager-drive-tokens-pv-claim`) keeps old encrypted tokens —
delete it when done: `kubectl delete pvc -n test-recipes-manager recipes-manager-drive-tokens-pv-claim`.
