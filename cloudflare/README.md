# Cloud API setup

The Flutter app talks to this Worker for account registration, sign-in, and
backup metadata. D1 stores account credentials and backup metadata only; the
encrypted database files live in each owner's private Google Drive
`appDataFolder`.

## Deploy the Worker

1. Install Node.js and authenticate Wrangler:

   ```powershell
   npx wrangler login
   ```

2. `wrangler.toml` is configured for the D1 database named `posapp` with ID
   `a8014529-0377-4f18-823e-005f9a597a56` (from your Cloudflare screenshot).
   Run the following commands from the `cloudflare` folder.
3. Apply the migration and create a signing secret:

   ```powershell
   npx wrangler d1 migrations apply posapp --remote
   node -e "console.log(require('crypto').randomBytes(32).toString('base64url'))"
   npx wrangler secret put AUTH_TOKEN_SECRET
   ```

   Paste the generated value when Wrangler prompts. Do not put it in source
   control, `wrangler.toml`, or Flutter build arguments.
4. Deploy:

   ```powershell
   npx wrangler deploy
   ```

   Save the resulting `https://...workers.dev` URL. Check
   `https://YOUR-WORKER.workers.dev/health`; it should return
   `{"status":"ok","database":"connected"}`.

## Configure Google Drive

1. In Google Cloud Console, select/create a project, enable the Google Drive
   API, and configure the OAuth consent screen.
2. Create OAuth client IDs for the app's Android package and signing
   certificate (debug and release SHA-1 fingerprints). The Android
   application ID is `com.dulshanlabs.shoppos`.
3. Configure the Web application OAuth client ID as
   `GOOGLE_SIGN_IN_SERVER_CLIENT_ID`. The app currently uses the ID provided
   for this setup as its default; override it at build time if your ID differs.
   The OAuth client ID is public configuration, not a client secret.
4. For iOS, configure the iOS OAuth client for the bundle ID
   `com.dulshanlabs.shoppos` and add its
   `REVERSED_CLIENT_ID` as a URL scheme in the Runner target's URL Types.
   The Google sign-in package's platform setup guides have the latest exact
   console and native-project steps.
5. The app is currently configured with
   `https://shop-pos-cloud-api.dulshanlabs.workers.dev` as its default Worker
   URL. Override `CLOUD_API_BASE_URL` only when deploying a different Worker.
   Build with your OAuth client IDs when enabling Drive backups:

   ```powershell
   flutter run `
     --dart-define=GOOGLE_SIGN_IN_SERVER_CLIENT_ID=YOUR-WEB-CLIENT-ID `
     --dart-define=GOOGLE_SIGN_IN_CLIENT_ID=YOUR-PLATFORM-CLIENT-ID
   ```

The app requires an online connection to register the first owner account.
Existing local accounts can still sign in while the Worker is unreachable.
Cloud sign-in and the saved session token are required for cloud backup
metadata operations. Google Drive authorization is requested only when the
owner opens the backup feature.

## Backup behavior

Each backup is a SQLCipher database encrypted with the password entered by the
owner at backup time. That password is not stored; the same password is
required to restore on this or another device. The device's own SQLCipher key
remains in platform secure storage and is not uploaded. The app verifies the
backup's SHA-256 checksum before restore and checks SQLCipher integrity before
replacing the local database.

Deployments should use HTTPS and a strong random `AUTH_TOKEN_SECRET`. Backups
and D1 account data should be managed according to the shop's data-retention
requirements.
