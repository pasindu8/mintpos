# MintPOS

[[https://img.shields.io/badge/Flutter-Mobile%20App-02569B?logo=flutter&logoColor=white](https://img.shields.io/badge/Flutter-Mobile%20App-02569B?logo=flutter&logoColor=white)]
[[https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)]
[[https://img.shields.io/badge/Local%20DB-SQLCipher-0F766E](https://img.shields.io/badge/Local%20DB-SQLCipher-0F766E)]
[[https://img.shields.io/badge/Cloud-Cloudflare%20D1-F38020?logo=cloudflare&logoColor=white](https://img.shields.io/badge/Cloud-Cloudflare%20D1-F38020?logo=cloudflare&logoColor=white)]
[[https://img.shields.io/badge/License-All%20Rights%20Reserved-red](https://img.shields.io/badge/License-All%20Rights%20Reserved-red)]

**MintPOS** is an offline-first Flutter point-of-sale and shop management application built for fast, reliable retail billing with **SQLCipher-protected** local data storage.

## Key Features

- **Owner Authentication & Offline Sign-In** — First-time owner registration via Cloudflare Worker with persistent offline sign-in for existing local accounts.
- **Fast Billing & Returns** — Live camera barcode scanning, cart management, discounts, cash balance calculation, and return handling.
- **Bluetooth Thermal Printing** — Direct ESC/POS receipt printing with support for **58mm** and **80mm** thermal printers.
- **Product & Stock Tracking** — Inventory CRUD, barcode capture, automatic stock updates, and low-stock monitoring.
- **Customers & Loyalty Points** — Save customer details with configurable point earning and redemption rates.
- **Suppliers & Stock Receiving** — Manage suppliers and record incoming inventory.
- **Expenses & Sales Reports** — Daily expense tracking, sales analytics, and report exports.
- **Encrypted Google Drive Backups** — Password-protected cloud backups with optional Light/Dark mode, font scaling, and compact billing layout settings.

## Tech Stack

- **Framework:** Flutter & Dart (Material 3)
- **Local Database:** SQLCipher (encrypted SQLite)
- **State Management:** Provider
- **Cloud API & Database:** Cloudflare Workers & D1
- **Backups:** Google Drive API (OAuth 2.0)
- **Hardware:** `mobile_scanner`, `print_bluetooth_thermal`, `esc_pos_utils_plus`

## Run Locally

```powershell
flutter pub get
flutter run
```

> **Note:** The first owner registration requires the Cloudflare Worker to be deployed and `CLOUD_API_BASE_URL` supplied at build time. Existing local accounts remain available for offline sign-in.

To build a release APK:

```powershell
flutter build apk --release
```

## Cloud & Backup Setup

Follow [cloudflare/README.md](cloudflare/README.md) to:

1. Deploy the Cloudflare Worker and apply the D1 schema.
2. Configure Google OAuth for Android (`Google Drive API`).
3. Supply the required build-time settings.

> **Security Warning:** Never commit OAuth secrets, signing keys, or Worker secrets to Git. Cloud backups use a separate password entered by the owner for each backup — **this password is not recoverable**, so store it securely for future restores.

## License

Copyright © 2026 **Dulshan Labs**. All Rights Reserved.

This software and its source code are proprietary and confidential. Unauthorized copying, modification, distribution, or commercial use is strictly prohibited without prior written permission from the copyright holder.
