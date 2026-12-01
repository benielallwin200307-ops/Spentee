# Mascot & Visual Artwork Rights Audit

Status: **Requires creator/rights verification prior to Google Play release** (no assets were removed automatically).

## 1. Repository Audit Summary
- No `LICENSE`, `ATTRIBUTION`, or creator contract files exist in `Assets/` or `docs/design_showcase/`.
- All raster PNG mascot illustrations, avatar badges, flags, and the Lottie animation file `Assets/spentee_loader.json` are bundled as local assets declared in `pubspec.yaml`.

## 2. Bundled Application Assets Inventory

### Active UI Assets (`Assets/` & `Assets/extracted/`)
| File | Usage in App | Licensing Status |
| --- | --- | --- |
| `Assets/onboarding_welcome_art.png` | Onboarding Step 0 background | Unverified commercial license |
| `Assets/onboarding_roast_art.png` | Onboarding Step 1 background | Unverified commercial license |
| `Assets/onboarding_language_art.png` | Onboarding Step 2 background | Unverified commercial license |
| `Assets/splash_character.png` | Splash hero illustration | Unverified commercial license |
| `Assets/spentee_splash_wordmark.png` | Splash wordmark header | Unverified commercial license |
| `Assets/Spentee Neon Swoosh Logo.png` | App logo / launcher art | Unverified commercial license |
| `Assets/Spentee Neon Swoosh Logo (1).png` | Duplicate/variant logo asset | Unverified commercial license (prune duplicate if unused) |
| `Assets/spentee_ai_female_banner.png` | Companion artwork banner | Unverified commercial license |
| `Assets/spentee_loader.json` | Lottie loading animation (`SpenteeLoading`) | Unverified third-party/Lottie license |
| `Assets/extracted/mascot_main.png`, `female_main.png` | Default user avatars / leaderboards | Unverified commercial license |
| `Assets/extracted/avatar_*.png`, `female_*.png` | Mood/avatar variants (`ai`, `chill`, `happy`, `roast`, `think`, `win`) | Unverified commercial license |
| `Assets/extracted/ai_insight_mascot.png`, `chat_ai_avatar*.png`, `chat_banner_mascot.png` | Insights & chat companion art | Unverified commercial license |
| `Assets/extracted/login_top_art.png`, `signup_top_art_clean.png`, `lang_top_bg_clean.png`, `splash_hero.png` | Auth, language & splash art | Unverified commercial license |
| `Assets/extracted/notif_*.png` | Notification preferences icons (`budget`, `daily`, `roasts`, `weekly`) | Unverified commercial license |
| `Assets/extracted/flag_india.png`, `flag_uk.png` | Language selector flags | Unverified commercial license |
| `Assets/extracted/google_g_logo_transparent.png` | Google Sign-In button icon | Subject to Google Identity Brand Guidelines |

### Non-Bundled Design Showcase Directory (`docs/design_showcase/`)
- Contains reference mockups, character showcases, and emulator screenshots (`*.png`, `*.jpg`). Not bundled via `pubspec.yaml`, but exclude or clean before publishing public source if desired.

## 3. Required Pre-Release Verification Actions
1. Confirm original creation ownership or commercial usage license for all Spentee mascot illustrations and brand logos (`Spentee*`, `avatar_*`, `female_*`, `onboarding_*`).
2. Verify commercial license compatibility for `Assets/spentee_loader.json` (Lottie animation) or replace with a self-authored animation.
3. Ensure `Assets/extracted/google_g_logo_transparent.png` and button copy comply with Google Sign-In Branding Guidelines.
4. Confirm notification/brand assets belong solely to Spentee and do not reuse third-party copyrighted characters.
