# Spentee Play Store Readiness & Privacy Verification

This document summarizes the implemented security/privacy controls and the external actions required before Google Play Store production submission.

## 1. Play Data Safety & Disclosure Matrix (Truthful to Current Code)

| Data Type | Collected / Shared | Where Stored / Transmitted | Purpose & Controls |
| --- | --- | --- | --- |
| Account Info (Email, Display Name, UID) | Collected via Firebase Auth / Google Sign-In | Firebase Authentication + Firestore `settings/profile` + local `user_profile.json` | Authentication, email verification, multi-device account sync |
| Financial Info (User-entered Transactions, Budgets, Savings Goals, Debts, Custom Categories, Opening Balance) | Stored per-account; **no SMS scraping or bank API access** | Local JSON files (`androidFiles` / `.spentee_storage`) + Cloud Firestore under `/users/{uid}` (strict owner-only rules) | Personal budgeting, analytics, offline availability |
| AI Chat Queries & Consented Summaries | Transmitted when using online Spentee AI proxy | Authenticated HTTPS Firebase Cloud Function -> Gemini API (`GEMINI_API_KEY` server-side secret); local chat history partitioned per UID | Educational Q&A; personal summary sent **only when `userConsentedToDataAnalysis == true` AND query is personal** |
| Device / Advertising IDs | Collected by Google Mobile Ads SDK (`google_mobile_ads`) | Google AdMob SDK | Banner advertisements (Adaptive banners) |

## 2. Internal Readiness Verified in Codebase
- `firestore.rules` enforces `request.auth.uid == userId`, bounded strings/amounts/booleans/integers, and global deny-all fallback.
- `storage.rules` denies all Firebase Cloud Storage access (`allow read, write: if false`).
- `functions/index.js` + `functions/proxy_core.js` verify Firebase Auth ID tokens server-side, reject client-spoofed UIDs, enforce 16 KB body size caps and per-UID sliding-window rate limits, keep `GEMINI_API_KEY` in Firebase Secrets Manager (`defineSecret`), and sanitize logs/errors.
- `android:allowBackup="false"` set in `AndroidManifest.xml`.
- Reauthentication occurs **before** deleting Firestore data during `AppState.deleteAccount()`, followed by Firebase Auth deletion, listener teardown, notification cancellation, and full local/backup/chat cleanup.
- Newly registered email/password accounts require email verification (`EmailVerificationScreen`), while existing Google Sign-In and legacy pre-rollout email accounts are preserved safely.
- Debug/test AdMob IDs are strictly isolated from release builds (`AdIds` + `build.gradle.kts` `manifestPlaceholders`).

## 3. External Actions Required Before Play Store Release
1. **Verify `support@spentee.com` Mailbox & DNS**: Provision active inbox forwarding/hosting and SPF/DKIM before publishing Play Store listing.
2. **Netlify Website (`spentee.com`) Hosting Status & Static Privacy Policy Deploy**:
   - **Verified Live:** `https://spentee.com/app-ads.txt` is already live on Netlify (`HTTP 200 OK`, `text/plain`, serving `google.com, pub-9526005860341067, DIRECT, f08c47fec0942fa0`).
   - **Pending Action:** `https://spentee.com/privacy-policy` currently returns Netlify's React/Vite SPA `index.html` fallback (`/* /index.html 200`). Copy `docs/privacy-policy.html` into the separate `spentee.com` Netlify website project as `public/privacy-policy/index.html` (or `public/privacy-policy.html` with `/privacy-policy /privacy-policy.html 200!` before `/* /index.html 200` in `public/_redirects`), deploy that site, verify `https://spentee.com/privacy-policy` returns the static policy HTML, and then build Android release bundles with `--dart-define=SPENTEE_PRIVACY_POLICY_URL=https://spentee.com/privacy-policy`.
3. **Firebase Blaze Plan, API Enablement & Deploy (Requires Approval)**:
   - Upgrade project `spentee-41ec7` to Blaze billing if not already enabled.
   - Enable Cloud Functions, Cloud Build, Artifact Registry, and Secret Manager APIs (`cloudfunctions.googleapis.com` currently returns `403 SERVICE_DISABLED`).
   - Run `cd functions && npm install`, set `firebase functions:secrets:set GEMINI_API_KEY`, deploy with `firebase deploy --project spentee-41ec7 --only firestore:rules,storage:rules,functions`, and pass `--dart-define=SPENTEE_AI_BACKEND_URL=https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeAiChat` at build time.
4. **AdMob Console Production IDs**: Register app and create production Android App ID + Banner Unit IDs; set `ADMOB_RELEASE_APP_ID` (Gradle) and `ADMOB_BANNER_*` (`--dart-define`) at release build time.
5. **Mascot & Artwork Licensing Audit**: See `docs/MASCOT_ARTWORK_RIGHTS.md`.
6. **Play App Signing & Upload Keystore**: Ensure `android/key.properties` and keystore are backed up offline and SHA-1/SHA-256 fingerprints are registered in Firebase Console for Google Sign-In.
