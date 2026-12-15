# Mobile Implementation Plan: Mushaf `1439H+` (`QCF V4`), `1422H` (`QCF V2`), Unified Tajweed & Canonical Goal Mapping (`thai-quran-app`)

> **Status:** Planning Document (ready for Phase 1 execution; matches `thai-quran-web` branch `feat/mushaf-1439-v2-v4`)
> **Scope:** Flutter app (`thai-quran-app` for iOS & Android) + Cloudflare R2 `thai-quran-assets` font build
> **Important:** Hifz Studio (`hifz_memorize_screen.dart`, `hifz_wizard_setup_screen.dart`, `hifz_mushaf_range_picker_screen.dart`) remains pinned to **Madinah `1405H` (`mushafId = 2`)** and its offline `assets/qcf_v1_fonts/` bundle.

---

## 1. Decisions & Architecture Parity with Web

| Decision | Spec for `thai-quran-app` |
|---|---|
| **Visible Mushaf Editions (`visibleMushafTypeIds`)** | `{2, 1, 19, 21}` — `1405H` (`2`), `1422H` (`1`, QCF V2), `1439H+` (`19`, QCF V4 Plain), `Tajweed 1405H` (`21`). *(Keep `qcfPackageMushafId = 20` as internal offline fallback.)* |
| **`1439H+` (`mushafId = 19`) Color Mode** | **Plain `1439H+` only** (no Tajweed toggle inside `1439H+` to avoid confusion with 7-rule Tajweed). |
| **Tajweed System (`mushafId = 21` & Meaning Mode)** | Adopt Web's **unified brightened 4-color editorial system**: **Green** (`#2B8A3E` / `#7EE07E`) for all 4 two-harakat nasal holds (Ghunnah, Idgham with Ghunnah, Ikhfa, Iqlab), **Blue** (`#3B66A8` / `#8CB4F0`) for Qalqalah, **Red** (`#C93B3B` / `#F27D7D`) for Madd 2–5, **Deep Crimson** (`#A11D2D` / `#FF9494`) for Madd 6 Lazim, **Grey** (`#9E988E` / `#A8A49A`) for Silent & Idgham without Ghunnah. |
| **Goal Creation & Storage** | No Mushaf picker in `goals_screen.dart`. Goals always store canonical **`1405H` (`V1`)** `startPage` / `targetPage` / `furthestUnreadPage` / `lastViewedPage` for 100% Supabase + cross-device parity, while the reader dynamically maps bounds (`594..594` → `594..595` for Surah 90 under `1422H`/`1439H+`, `532..534` → `531..534`, etc.). |
| **App Store / Play Store Bundle Size** | **Zero** V2/V4 fonts or JSONs bundled inside `.ipa`/`.aab`. Load slimmed page JSONs from Cloudflare R2 (`https://thai-quran-assets.doxman13.workers.dev`) + `.ttf` fonts cached permanently in `ApplicationSupportDirectory/fonts/`. |

---

## 2. Solving the Flutter `QCF V4` (`COLRv1` / `CPAL`) Constraint

### Why Flutter Cannot Reuse Web's `@font-palette-values` Trick
- Web loads `v4/colrv1/woff2/p{1..604}.woff2` from `verses.quran.foundation` and switches from Tajweed (`Palette 0`) to Plain (`Palette 3`/`4`) at runtime via CSS `@font-palette-values` + `font-palette`.
- Flutter (`Skia` / `Impeller` + `FontLoader`) **ignores CSS palette overrides** and always renders **`CPAL Palette 0`** inside a `.ttf` font. Loading raw `v4/colrv1/ttf/p{1..604}.ttf` directly on mobile would:
  1. Force Dar Al-Ma'arifah Tajweed colors even though `1439H+` is Plain mode.
  2. Paint base Arabic glyphs `#000000` (invisible against Dark Mode `#0D0D0D`!).

### Mobile Solution: Two Pre-Baked `CPAL` `.ttf` Packs on Cloudflare R2
Write a one-time Python `fontTools` build script (`scripts/build_v4_mobile_plain_ttfs.py` in `thai-quran-web` or asset repo) that downloads `v4/colrv1/ttf/p{1..604}.ttf`, overwrites `CPAL Palette 0` cleanly, and uploads both sets to R2 (`thai-quran-assets.doxman13.workers.dev`):

| Pack on R2 | `CPAL Palette 0` Base Text (`0..9, 13..15`) | `CPAL Palette 0` Markers / Rosettes (`10, 11, 12`) | Dynamic Font Family Name |
|---|---|---|---|
| `fonts/qcf_v4_plain_light/p{1..604}.ttf` | `#020617` | `#0E5A4A`, `#8A6530`, `#EAF2EE` | `p${page}-v4-light` |
| `fonts/qcf_v4_plain_dark/p{1..604}.ttf` | `#F8FAFC` | `#5CD6C1`, `#F0B94E`, `#1E2924` | `p${page}-v4-dark` |

> **Note on `QCF V2` (`mushafId = 1`):** `https://verses.quran.foundation/fonts/quran/hafs/v2/ttf/p{1..604}.ttf` already consists of standard monochrome glyphs (`qcf_v2_p{page}`), so Flutter `TextStyle(color: colors.textStrong)` handles Light and Dark mode natively with zero `.ttf` modification.

### R2 Reuse Already Uploaded During Web Phase
The slimmed page layout JSONs are already live on `https://thai-quran-assets.doxman13.workers.dev`:
- `/mushaf/qcf_v2_pages/page_{1..604}.json` (`5.93 MB` total)
- `/mushaf/qcf_v4_pages/page_{1..604}.json` (`5.93 MB` total)

Mobile should read from `local file cache` → `R2 JSON` → fallback to `Quran Foundation API /verses/by_page/{page}`.

---

## 3. Exact File-by-File Changes in `thai-quran-app`

### 3.1 Catalog & Repository (`lib/models/mushaf_models.dart`, `lib/data/quran_foundation_repository.dart`)
1. **`lib/models/mushaf_models.dart`:**
   - Update `mushafTypes` entry `id: 1` (`'Mushaf Al Madinah (1422H)'`) and fix entry `id: 19` (`'Mushaf Al Madinah (1439H+)'` — currently mislabeled `'Mushaf Al Madinah (1421H) Tajweed'`).
   - Expand `visibleMushafTypeIds` from `{2, 21}` to `{2, 1, 19, 21}`.
   - Keep `surahsWithFrameOnPreviousPage` & `surahFrameOnPageBottom` untouched for Hifz screens (`1405H`).
2. **`lib/data/quran_foundation_repository.dart`:**
   - **Fix `_contentMushafId(19)` (line 174):** Return `19` instead of `4`.
   - **Fix `_wordText()` (line 1192):** For `mushafId == 19`, prioritize `'code_v2'` before `'code'` (matching `mushafId == 1`).
   - **Clean `fetchPage` query (line 268):** Drop `'fields': 'text_uthmani_tajweed'` when `mushafId == 19` (keep for `mushafId == 11`).
   - **Add R2 source before QF API:** For `mushafId == 1` and `19`, fetch `https://thai-quran-assets.doxman13.workers.dev/mushaf/qcf_v${mushafId == 1 ? 2 : 4}_pages/page_$safePage.json` on cache miss, persist locally via `_writeCachedJson`, and fall back to QF API only if R2 fails.
   - **Theme-aware `getFontFamily` & `getFontUrl` (lines 279–320):**
     - `mushafId == 19`: pass `isDark` into `getFontFamily(mushafId, page, {bool isDark = false})` → `p$page-v4-${isDark ? 'dark' : 'light'}` and `https://thai-quran-assets.doxman13.workers.dev/fonts/qcf_v4_plain_${isDark ? 'dark' : 'light'}/p$page.ttf`.
     - Ensure `DynamicFontLoader` caches `${fontsDir.path}/$fontFamily.ttf` cleanly and handles sequential/neighbor prefetch (`page`, `page + 1`, `page - 1`) without blocking UI.
   - **Optional Offline Pack Manager (`mushaf_reading_provider.dart` / `settings_screen.dart`):** Allow users on `1422H` or `1439H+` to pre-download all 604 page JSONs + `.ttf` fonts with a cancellable progress bar for airplane/masjid offline reading.

### 3.2 Shared 604-Page & Canonical Goal Mappers (`lib/data/medina_mushaf_pages.dart`, `lib/providers/mushaf_reading_provider.dart`)
Mirror Web's [`mushafPageMapper.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/shared/mushafPageMapper.ts):
1. Add `medinaV1PageStarts` (604 `[surah, verse]` tuples) and `medinaV2PageStarts` (604 tuples — covers the 25 shifted page-start boundaries between `V1` and `V2`/`V4`, plus the 6 Juz Amma surahs `80, 84, 88, 90, 94, 96` ending `+1` page later).
2. Make page lookups edition-aware (`{int? mushafId}`):
   - `getMedinaMushafPageNumber(surah, verse, {int? mushafId})`
   - `getMedinaSurahPageRange(surah, {int? mushafId})`
   - `getSurahsOnMedinaPage(page, {int? mushafId})`
   - `getPrimarySurahOnMedinaPage(page, {int? preferredSurahId, int? mushafId})`
3. Add Canonical `1405H` ↔ Display mapping functions for Goals:
   - `getMedinaPageEndVerse(page, {int? mushafId})`
   - `resolveMushafGoalDisplayRange(canonicalStart, canonicalTarget, {int? mushafId})`
   - `mapCanonicalGoalPageToDisplay(canonicalPage, canonicalStart, canonicalTarget, {int? mushafId})`
   - `mapDisplayGoalPageToCanonical(displayPage, canonicalStart, canonicalTarget, {int? mushafId})`
4. Update `MushafReadingProvider` (`lib/providers/mushaf_reading_provider.dart`):
   - `openFreeRead(int mushafId, {int? pageNumber})`: allow passing target `pageNumber` so switching edition preserves the current page instead of reverting to an old `lastViewedPage`.
   - When opening or updating progress on a custom Goal (`!profile.isFreeRead`):
     - Compute display range via `resolveMushafGoalDisplayRange(profile.startPage, profile.targetPage, mushafId: activeMushafId)`.
     - Map `displayPage` → `canonicalPage` via `mapDisplayGoalPageToCanonical` before saving `furthestUnreadPage` & `lastViewedPage`.

### 3.3 Mushaf Reader Screen (`lib/screens/mushaf_reader_screen.dart`)
1. **Dynamic Surah Frame Placement (lines 2445–2485):**
   - Replace hardcoded `surahsWithFrameOnPreviousPage` & `surahFrameOnPageBottom` in `mushaf_reader_screen.dart` with dynamic line inference matching Web:
     - Above-line header (`surahStartsByLine[line.first.lineNumber]`): `showSurahFrame: surahId == '1' || surahId == '9' || line.first.lineNumber != 2`.
     - Bottom-of-page frame: check if next page's first verse starts on `lineNumber == 2` (or `maxLineOnPage == 14 && pageNumber >= 3 && pageNumber <= 600` alongside `getSurahsOnMedinaPage(pageNumber + 1, mushafId: activeMushafId)`).
2. **Preserve Page & Focused Verse on Mushaf Switch:**
   - Clear stale highlighted verse (`_selectedVerseKey = null`) whenever navigating to another page.
   - Inside `onDisplayMushafChanged(newMushafId)`:
     - Only re-map via `getMedinaMushafPageNumber(s, v, mushafId: newMushafId)` if the highlighted verse is actually on the visible page(s); otherwise preserve `currentPage` (clamped inside `resolveMushafGoalDisplayRange` for custom goals).
     - Pass target page into `openFreeRead(newMushafId, pageNumber: targetPage)`.
3. **Pass `isDark` when loading/rendering `mushafId == 19` fonts:**
   - Reload `loadFontForPage(mushafId: 19, pageNumber: p, isDark: isDark)` cleanly when user toggles Dark/Light theme while viewing `1439H+`.
4. **Update Quick Settings Picker UI:**
   - Replace dropdown with a clean 4-card / radio selector matching Web's Thai labels (`มุศหัฟมะดีนะฮฺ 1405H`, `1422H (V2)`, `1439H+ (ฉบับใหม่)`, `ตัจญ์วีด 1405H`), strictly following `THAI_ISLAMIC_TERMINOLOGY_STANDARDS.md` (`ซูเราะฮฺ`, `อายะฮฺ`, `ญุซอ์`, `มุศหัฟ`).

### 3.4 Tajweed Palette & Guide Parity (`lib/theme/app_theme.dart`, `lib/widgets/tajweed_color_guide_sheet.dart`, `lib/screens/settings_screen.dart`)
1. **`lib/theme/app_theme.dart` (`TajweedPalette.getColor`):**
   - Update hexes to match Web's unified 4-color brightened palette:
     - `ghunnah`, `idgham*` (with ghunnah), `ikhfa*`, `iqlab` → Light `0xFF2B8A3E` / Dark `0xFF7EE07E`
     - `qalqalah`, `qalaqah` → Light `0xFF3B66A8` / Dark `0xFF8CB4F0`
     - `madda_normal`, `madda_permissible`, `madda_obligatory*` → Light `0xFFC93B3B` / Dark `0xFFF27D7D`
     - `madda_necessary` → Light `0xFFA11D2D` / Dark `0xFFFF9494`
     - `ham_wasl`, `laam_shamsiyah`, `silent`, `slnt`, `idgham_wo_ghunnah`, `idgham_mutajanisayn`, `idgham_mutaqaribayn` → Light `0xFF9E988E` / Dark `0xFFA8A49A`
2. **`lib/widgets/tajweed_color_guide_sheet.dart`:**
   - Add **Silent / Assimilated Letters** as rule #7 (`#9E988E`).
   - Add **Color Group filter chips** (`ทั้งหมด (7)`, `สีเขียว · หน่วงเสียง (4)`, `สีน้ำเงิน · ก็อลเกาะละฮ์`, `สีแดง · มัดด์ 2–6`, `สีเทา · ไม่ออกเสียง`).
   - Update Madd card to cover **2–6 Harakat** (natural `ـٰ` 2, wajib `ٓ` 4–5, lazim `ٓ` 6).
   - Highlight target letters inside Arabic phrases with `TajweedPalette.getColor` (keeping consistent `fontWeight` so Arabic cursive shaping does not break).
   - Add per-sample **Play / Stop audio buttons** using `just_audio` / `AudioPlayer` clipped to Sheikh Al-Husary's verified `[startMs, endMs]` bounds on `https://mirrors.quranicaudio.com/everyayah/Husary_64kbps/SSSVVV.mp3` (zero backend cost).
3. **`lib/screens/settings_screen.dart`:**
   - Sync the Tajweed color mini-legend chips (Red `2–6 ฮารอกาต`, Green `ฆุนนะฮฺ · อิคฟาอ์ · อิกลาบ · อิดฆอม`, Blue `ก็อลเกาะละฮฺ`, Grey `ไม่ออกเสียง`) to `TajweedPalette`.

### 3.5 Goals & Cross-Screen Navigation
- **`lib/screens/goals_screen.dart`:** Keep `GoalDialog` picker-free, always create/edit custom goals in canonical `1405H` bounds (`mushafId = 2` for `getMedinaSurahPageRange`), preview display range for `preferredMedinaMushafId()`, and open goals at `mapCanonicalGoalPageToDisplay(profile.furthestUnreadPage, ...)`.
- **`lib/screens/browse_screen.dart`, `bookmarks_screen.dart`, `reading_screen.dart`, `voice_search_sheet.dart`, `home_screen.dart`:** Resolve Mushaf deep links using `preferredMedinaMushafId()` and `getMedinaMushafPageNumber(..., mushafId: preferred)` / `getMedinaSurahPageRange(..., mushafId: preferred)`.

---

## 4. Rollout Phases & Test Verification

1. **Phase A (Asset Build):** Run `fontTools` script to generate `qcf_v4_plain_light` & `qcf_v4_plain_dark` `.ttf` fonts (604 × 2) and upload to `thai-quran-assets` R2 bucket; verify HTTP `200` + CORS/byte-size + visual render in headless test.
2. **Phase B (Core Data & Mappers):** Update `mushaf_models.dart`, `medina_mushaf_pages.dart`, and `quran_foundation_repository.dart`; add Flutter unit tests for all 25 shifted boundaries, 6 Juz Amma spillover ends, and `resolveMushafGoalDisplayRange` / `mapDisplayGoalPageToCanonical` / `mapCanonicalGoalPageToDisplay`.
3. **Phase C (Reader UI & Font Switching):** Wire `mushaf_reader_screen.dart` dynamic Surah banners, theme-aware V4 fonts (`light`/`dark`), quick edition switcher, and page/goal preservation.
4. **Phase D (Tajweed Unified Palette & Audio Guide):** Update `TajweedPalette`, `settings_screen.dart`, and `tajweed_color_guide_sheet.dart` with playable Husary audio segments.
5. **Phase E (Physical iOS & Android Device Verification):**
   - Test `1422H` (`1`), `1439H+` (`19`) on both **iOS** and **Android** in Light & Dark modes (`FontLoader` + `Skia`/`Impeller` `COLR` rendering — confirm verse rosettes render cleanly and text contrast passes in Dark Mode!).
   - Verify pages `1`, `2`, `76–77`, `120–121`, `531–532`, `594–595`, `604`.
   - Verify switching Mushaf on Page `594` (with/without verse selected) keeps exact expected page; verify Goal `594..594` (Surah 90) expands to `594..595` under `1439H+` without breaking canonical `%`.
   - Confirm offline Hifz Studio (`1405H` only) and `flutter analyze` / `flutter test` pass cleanly.
