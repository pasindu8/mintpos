# Shop POS

Offline-first Flutter point-of-sale app with SQLCipher-protected local data.
The app includes owner login, billing and returns, product/stock tracking,
customers and loyalty, supplier receiving, expenses, sales reports, and
encrypted Google Drive backups.

## Run locally

```powershell
flutter pub get
flutter run
```

The first owner registration requires the Cloudflare Worker to be deployed and
`CLOUD_API_BASE_URL` supplied at build time. Existing local accounts remain
available for offline sign-in.

## Cloud setup

Follow [cloudflare/README.md](cloudflare/README.md) to deploy the Worker, apply
the D1 schema, configure Google OAuth, and pass the required build-time
settings. Never commit OAuth secrets or the Worker signing secret.

Cloud backups use a separate password entered by the owner for each backup.
The password is not recoverable; store it securely for future restores.
