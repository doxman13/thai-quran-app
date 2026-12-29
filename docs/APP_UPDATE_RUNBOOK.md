# Thai Quran App — In-App Update & Release Runbook

> Last updated: `2026-12-29` | Current live Store + Supabase baseline: **`v1.1.3+38`** (iOS & Android)

---

## 1. How Updates Work (3 Separate Layers)

| Layer | Triggered By | What It Updates | Needs New Store Build? |
|---|---|---|---|
| **1. OS Auto-Update** | Apple App Store / Google Play | App binary | Yes (Apple often delays 2–7 days until Wi-Fi + charging) |
| **2. In-App Update Prompt** | Supabase `public.app_version_config` (`AppUpdateService`) | Prompts users to open App Store / Play Store | **No** — editing Supabase takes effect immediately for all installed builds (`>= v1.0.2+5`) |
| **3. Content OTA (R2)** | Cloudflare R2 `data/manifest.json` (`RemoteContentService`) | Tafsir, translations, footnotes, themes, WBW | **No** — downloaded silently in background on app open / manual check (`>= v1.1.2`) |

### Key Code Paths
- In-app version check & dialog trigger: [lib/services/app_update_service.dart](../lib/services/app_update_service.dart)
- Startup auto-check (`checkAndPromptOnStartup`): [lib/screens/home_screen.dart](../lib/screens/home_screen.dart)
- Manual "Check for Updates" button (`checkManuallyAndPrompt` + OTA content check): [lib/screens/settings_screen.dart](../lib/screens/settings_screen.dart)

---

## 2. Release Cadence Policy (When to Bump Supabase)

> **MANDATORY RULE FOR EVERY APP RELEASE:** Always explicitly ask the user whether Supabase `public.app_version_config` should be bumped to the new version number (or kept at the previous milestone). **Never auto-bump or silently skip without asking.**

Because we ship app updates frequently (every **1–2 days**), **do NOT auto-sync or bump `public.app_version_config` on every minor release** — otherwise users get nagged daily.

- **Small 1–2 day polish/minor patches (e.g. `1.1.4`, `1.1.5`):**
  - Publish to App Store / Google Play and **leave Supabase `latest_version` unchanged**.
  - Let OS auto-updates roll them out quietly in the background.
- **Milestone releases or important fixes (every ~2–4 weeks, or major features like `v1.2.0`):**
  - Wait until **both** App Store and Google Play show the new version **Live**.
  - Then bump `latest_version` + `latest_build_number` + `release_notes_th` / `release_notes_en` in Supabase `public.app_version_config` with `is_force_update = false` (soft update).
- **Critical crash / breaking schema / security hotfix only:**
  - Raise `min_version` (or set `is_force_update = true`) to block older broken versions until updated.

---

## 3. Canonical Store URLs (Do Not Overwrite)

Always verify `update_url` points directly to the native Store listing (never `https://quran-th.com`):

- **iOS (`id = 'ios'`):** `https://apps.apple.com/app/id6832418287`
- **Android (`id = 'android'`):** `https://play.google.com/store/apps/details?id=com.thaiquran.app`

---

## 4. Checklist When Releasing / Bumping a Version

0. **Always ask the user first:** *"Do you want to bump Supabase `public.app_version_config` (`latest_version` / `latest_build_number`) for this release so older users get the update popup, or keep the current baseline?"*
1. **Verify Store is actually Live** before bumping Supabase (prevents prompting users before Apple/Google propagation finishes):
   ```bash
   curl -s "https://itunes.apple.com/lookup?id=6832418287&country=th" | python3 -c "import sys,json; r=json.load(sys.stdin)['results'][0]; print(r['version'], r['currentVersionReleaseDate'])"
   ```
2. **Update `public.app_version_config` in Supabase** (SQL Editor or REST PATCH with service-role key):
   ```sql
   UPDATE public.app_version_config
   SET
     latest_version = '1.2.0',
     latest_build_number = 40,
     is_force_update = false,
     release_notes_th = '• ...',
     release_notes_en = '• ...',
     updated_at = now()
   WHERE id IN ('ios', 'android');
   ```
   *(If only iOS or only Android is approved so far, update only `WHERE id = 'ios'` or `WHERE id = 'android'`.)*
3. **Verify public read via anon key** (same query `AppUpdateService` executes):
   - Confirm `is_active = true`, `latest_version`, `latest_build_number`, and `update_url` are valid.
4. **Behavior after bump:**
   - Cold launch on older builds automatically displays `AppUpdateDialog` (soft updates respect a `24h` dismissal cooldown via `softUpdateCooldown`).
   - Tapping **ตรวจสอบการอัปเดต / Check for Updates** in Settings ignores the cooldown and prompts immediately.

---

## 5. Current Live Baseline & Future Polish

- **Live baseline (`2026-12-29`):**
  - `ios`: `latest_version = '1.1.3'`, `latest_build_number = 38`, `min_version = '1.0.0'`, `is_force_update = false`, `update_url = 'https://apps.apple.com/app/id6832418287'`
  - `android`: `latest_version = '1.1.3'`, `latest_build_number = 38`, `min_version = '1.0.0'`, `is_force_update = false`, `update_url = 'https://play.google.com/store/apps/details?id=com.thaiquran.app'`
- **Optional UX improvement (future app release):**
  - Increase `AppUpdateService.softUpdateCooldown` in `lib/services/app_update_service.dart` from `Duration(hours: 24)` to `Duration(days: 3)` or `Duration(days: 7)` so users who tap "Later" aren't prompted every day.
