# IndoPak 15-Line Mushaf (610p) & IndoPak Script — Mobile Implementation Plan (`thai-quran-app`)

> **Status**: Planning / Ready for Implementation  
> **Reference Web Implementation**: Merged to `thai-quran-web` `main` (`5f835d84`, branch `feat/indopak-mushaf-and-script`)  
> **Pre-Built CDN Assets Already Live on Cloudflare R2 (`https://cdn.quran-th.com`)**:
> - `https://cdn.quran-th.com/mushaf/indopak_15_pages/page_1.json` .. `page_610.json` (`9.6 MB` total, 610 pages, 6,236/6,236 unique verses verified)
> - `https://cdn.quran-th.com/quran_indopak.json` (`1.6 MB`, all 6,236 verses for Meaning Mode)
> - `https://cdn.quran-th.com/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.ttf` (`328 KB` single Unicode font for all 610 pages + Meaning Mode)

---

## 1. Goals & Architectural Decisions (Parity with Web)

1. **Add IndoPak 15-Line (Majeedi · `mushafId = 6`, 610 pages)** to Mushaf Mode alongside Madinah `1405H (2)`, `1422H (1)`, `1439H+ (19)`, and `Tajweed (21)`.
2. **Add IndoPak (`IndoPakNastaleeq`) script** as a 3rd Arabic font style option (`Uthmani` / `Tajweed` / `IndoPak`) in **Meaning Mode** (`ReadingScreen`, `VerseCard`, `SettingsScreen`).
3. **Global Display Preference (`displayMushafId` ↔ `user_settings.preferred_mushaf_id`)**:
   - Treat Mushaf edition strictly as a **global display preference**, never a per-goal variable.
   - All existing & new Mushaf goals stay stored in **canonical 1405H (604-page)** coordinates in Supabase (`mushaf_profiles`) and dynamically project into `604` or `610` pages whenever `displayMushafId` changes.
   - Switching Mushaf inside the reader preserves the exact current verse (`verseKey` anchor) and lands on its corresponding page in the new Mushaf (`page 1..604 ↔ 1..610`).
4. **Simplify New Mushaf Goals**:
   - Drop manual `page_range` input for newly created Mushaf goals — offer **By Juz (`juz_range`)** and **By Surah (`surah_range`)** only, plus dynamic presets (`Khatam` shows `604` or `610` pages dynamically depending on `displayMushafId`).
   - Keep legacy `page_range` goals 100% readable and dynamically mapped via canonical 1405H coordinates.
5. **Hifz Mode Scope**:
   - Keep Hifz Mode (`hifz_wizard_setup_screen.dart`, `hifz_review_setup_screen.dart`, `hifz_new_verses_setup_screen.dart`, `hifz_session_screen.dart`) on 604-page Madinah QCF V1 for v1. Do **not** alter Hifz 604-page clamps yet.
6. **Zero-Friction Offline Architecture for IndoPak**:
   - Bundle the single `328 KB` font `assets/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.ttf` directly inside the app (`pubspec.yaml`).
   - That means the IndoPak 15-Line offline pack requires **zero per-page font downloads** — only the `610` slimmed JSON files (`~9.6 MB` total, vs `~155 MB` for 1422H/1439H+), making offline download 15× faster and smaller!
   - For Meaning Mode IndoPak text, bundle `assets/quran_indopak.json` (`1.6 MB`, lazy-loaded per surah and cached in memory, identical to `assets/en_saheeh.json`) — **no SQLite rebuild or `_targetDbVersion` bump required**.

---

## 2. Phase-by-Phase Implementation Blueprint

### Phase 1 — Bundled Font & Meaning-Mode Data Assets
**Files to add / update:**
1. Copy from `thai-quran-web/public/`:
   - `assets/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.ttf` (`328 KB`)
   - `assets/quran_indopak.json` (`1.6 MB`)
2. [`pubspec.yaml`](file:///Users/admin/Documents/gits/thai-quran-app/pubspec.yaml) (lines 90–105):
   - Add `- assets/quran_indopak.json` under `flutter.assets`.
   - Register font family under `flutter.fonts`:
     ```yaml
     - family: IndoPakNastaleeq
       fonts:
         - asset: assets/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.ttf
     ```
3. Create lightweight `lib/services/indopak_text_service.dart`:
   - Lazy-loads and parses `assets/quran_indopak.json` once into `Map<String, String>` (`"surah:ayah" -> text_indopak_nastaleeq`).
   - Exposes `Future<void> ensureLoaded()`, `String? getVerseText(int surah, int ayah)`, and `bool get isLoaded`.
   - Only loads when `settings.arabicFontFamily == 'IndoPak'` (zero startup overhead for Uthmani users).

---

### Phase 2 — Canonical `604 ↔ 610` Page Mapper (`lib/data/medina_mushaf_pages.dart`)
**File:** [`lib/data/medina_mushaf_pages.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/data/medina_mushaf_pages.dart)

Port the exact verified 610-entry `INDOPAK_15_PAGE_STARTS` tuple table and generalized functions from `thai-quran-web/src/lib/shared/mushafPageMapper.ts`:
1. Add `const List<(int, int)> indopak15PageStarts = [ ... ];` (exact 610 `(surah, verse)` tuples; page 1 = `(1, 1)`, page 610 = `(112, 1)`).
2. Add canonical `const List<(int, int)> juzVerseStarts = [ (1,1), (2,142), ..., (78,1) ];` (30 entries).
3. Add helper functions:
   - `bool isIndoPak15Layout(int? mushafId) => mushafId == 6;`
   - `int getPagesCountForMushaf(int? mushafId) => mushafId == 6 ? 610 : 604;`
   - `List<(int, int)>? _pageStartsForMushaf(int? mushafId)` returning `indopak15PageStarts` for `6`, `medinaV2PageStarts` for `1 | 19`, and `null` (V1 `medinaMushafPages`) otherwise.
   - `List<int> getJuzStartPagesForMushaf(int? mushafId)` (30 start pages computed dynamically from `juzVerseStarts` via `getMedinaMushafPageNumber(..., mushafId: mushafId)`).
   - `List<int> getSurahStartPagesForMushaf(int? mushafId)` (114 start pages).
4. **Generalize ALL hardcoded `604` clamps** in:
   - `_pageStartForMushaf(int page, int? mushafId)` → clamp to `getPagesCountForMushaf(mushafId)`
   - `getMushafPageEndVerse(int pageNumber, {int? mushafId})` → `maxPage = getPagesCountForMushaf(mushafId)`
   - `_binarySearchPageStarts(List<(int, int)> starts, int surah, int ayah)` (replaces `_binarySearchMedinaV2Page`)
   - `getMedinaMushafPageNumber(int surah, int ayah, {int? mushafId})` → handle `mushafId == 6` via `_binarySearchPageStarts(indopak15PageStarts, ...)`
   - `getMedinaMushafPageData(int page, {int? mushafId})` → bounds check against `getPagesCountForMushaf(mushafId)`
   - `getMedinaMushafStartPageForSurah` & `getMedinaMushafEndPageForSurah` → handle `s >= 114 ? getPagesCountForMushaf(mushafId) : ...`
   - `getPrimarySurahOnMedinaPage` → clamp to `getPagesCountForMushaf(mushafId)`
   - `resolveMushafGoalDisplayRange`, `mapCanonicalGoalPageToDisplay`, `mapDisplayGoalPageToCanonical` → replace `_isMedinaV2Layout(activeMushafId)` guard with `_usesPageStartsTable(activeMushafId)` (`mushafId == 1 || mushafId == 19 || mushafId == 6`).
5. Add Dart unit test `test/medina_mushaf_pages_test.dart` mirroring all 8 test cases from `thai-quran-web/src/lib/shared/__tests__/mushafPageMapper.test.mjs` (610 pages, Surah 1..114 boundaries, Juz 1..30 boundaries, Khatam `1..604 → 1..610`, Juz 30 `582..604 → 586..610`, monotonic round-trip mapping).

---

### Phase 3 — Models, R2 Page Loader & Offline Download Manager
**Files:**
1. [`lib/models/mushaf_models.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/models/mushaf_models.dart):
   - Update `MushafType(id: 6)` display name/description for consistency:
     ```dart
     MushafType(
       id: 6,
       name: 'IndoPak 15-Line (Majeedi)',
       pageCount: 610,
       description: 'IndoPak 15-line Majeedi script (610 pages)',
     ),
     ```
   - Update `visibleMushafOrder = [2, 1, 19, 21, 6];` and `visibleMushafTypeIds = {2, 1, 19, 21, 6};`.
2. [`lib/data/quran_foundation_repository.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/data/quran_foundation_repository.dart):
   - In `_fetchR2PageJson(int mushafId, int safePage)` (lines 204–210):
     Add `mushafId == 6 ? 'indopak_15_pages'` so pages fetch directly from `https://cdn.quran-th.com/mushaf/indopak_15_pages/page_$safePage.json`.
   - In `getFontFamily(mushafId, pageNumber, ...)` & `DynamicFontLoader.loadFont(...)`:
     For `mushafId == 6`, return `'IndoPakNastaleeq'` immediately (bundled static font — **zero network font fetch, zero `FontLoader.load()` call, instant readiness**).
   - In `_wordText(Map<String, dynamic> map, int mushafId)` (line 1831):
     Prioritize `'text_indopak_nastaleeq'` first for `mushafId == 6`:
     ```dart
     } else if (mushafId == 6 || mushafId == 7) {
       return _stringValue(map, ['text_indopak_nastaleeq', 'text_indopak', 'text', 'text_uthmani']);
     }
     ```
     **IMPORTANT:** Do **NOT** pass IndoPak text through `_normalizeUthmaniGlyphs()` if that strips IndoPak waqf/diacritic marks (`U+06D6..U+06ED`, `U+0656`, `U+0657`, `U+0670`, etc.) — verify `_normalizeUthmaniGlyphs` and bypass it for `mushafId == 6`!
   - In `countOfflinePages`, `downloadFullMushaf`, and `deleteOfflineMushaf`:
     - Replace hardcoded `604` with `final totalPages = mushafTypeById(mushafId).pageCount;`.
     - For `mushafId == 6`, `countOfflinePages` and `downloadFullMushaf` only check/download the page JSON cache (`page_1.json`..`page_610.json`, ~9.6 MB), skipping font file download entirely!
3. [`lib/services/mushaf_offline_download_manager.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/mushaf_offline_download_manager.dart):
   - Update `counts = {1: 0, 19: 0, 6: 0};` and refresh `c6 = await repo.countOfflinePages(mushafId: 6, isDark: isDark);`.
   - Update guard: `if (mushafId != 1 && mushafId != 19 && mushafId != 6) return;`.
   - Replace hardcoded `total = 604` with `total = mushafTypeById(mushafId).pageCount;` (`610` for IndoPak).
   - Fix completion notification string to use `$total` instead of hardcoded `604`.
4. [`lib/widgets/offline_mushaf_sheet.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/offline_mushaf_sheet.dart):
   - Replace hardcoded `604` with `final pageCount = mushaf.pageCount;`.
   - Show accurate size estimate: `mushaf.id == 6 ? '~10 MB' : '~155 MB'`.

---

### Phase 4 — Providers & Cross-Device Supabase Sync
**Files:**
1. [`lib/providers/settings_provider.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/providers/settings_provider.dart):
   - Un-hardcode `arabicFontFamily` (currently line 268 returns `'UthmanicHafs'`):
     - Add backing field `String _arabicFontFamily = 'UthmanicHafs';` (`'UthmanicHafs'` | `'IndoPak'`).
     - Add `setArabicFontFamily(String family)` persisting to `SharedPreferences('arabicFontFamily')`, calling `_markSettingsChanged(prefs)` and `_syncToSupabase()`.
     - Note: selecting `'IndoPak'` keeps `showTajweedColors` state intact or forces `showTajweedColors = false` (matching Web's 3-way selector: `Uthmani` = `UthmanicHafs` + `tajweed:false`, `Tajweed` = `UthmanicHafs` + `tajweed:true`, `IndoPak` = `IndoPak` + `tajweed:false`).
   - Add `int _preferredMushafId = 2;` (`preferred_mushaf_id` in `user_settings`):
     - Sync with `MushafReadingProvider.displayMushafId` on load & update so Web ↔ iOS ↔ Android stay synchronized.
     - Include `'preferred_mushaf_id': _preferredMushafId` in `fullPayload` and strip it in `fallbackPayload` (lines 443–452) for graceful fallback if the DB migration hasn't run yet.
2. [`lib/providers/mushaf_reading_provider.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/providers/mushaf_reading_provider.dart):
   - **Critical audit of `pageCount == 604` checks** (lines 409, 414, 425, 463, 559, 1098):
     - Replace `pageCount == 604` with a shared helper `bool isSupportedDynamicMushaf(int mushafId) => visibleMushafTypeIds.contains(mushafId);` (covering `2, 1, 19, 21, 6`) so `610`-page IndoPak gets full goal mapping, recent read projection, and page bookmark normalization!
   - Replace hardcoded `604` clamps (lines 2319–2321 and anywhere clamping `pageNumber`) with `getPagesCountForMushaf(mushafId)`.
   - When `setDisplayMushafId(newId)` is called, also propagate to `SettingsProvider.setPreferredMushafId(newId)` for Supabase cloud sync.
3. [`lib/providers/mushaf_audio_provider.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/providers/mushaf_audio_provider.dart):
   - Line 573: Replace `if (mushafTypeById(effectiveMushafId).pageCount == 604)` with `if (visibleMushafTypeIds.contains(effectiveMushafId))` so verse-to-page lookup and cross-page continuous audio playback work seamlessly across all `610` IndoPak pages!

---

### Phase 5 — Mushaf Reader UI & Standalone IndoPak Typography (Lessons Learned from Web!)
**File:** [`lib/screens/mushaf_reader_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/mushaf_reader_screen.dart)

> [!IMPORTANT]
> **Critical Typography Lessons Verified on Web (Do Not Repeat These Pitfalls!)**
> 1. **Font Intrinsic `hhea` Metrics = `2.11×`**: `indopak-nastaleeq-waqf-lazim-v4.2.1.ttf` has `UPM=2048`, `ascent=2700`, `descent=-1475`, `lineGap=150`. In Flutter, leaving `TextStyle.height == null` lets the engine allocate `2.11×` line height per line, making pages overflow or shrink tiny inside `FittedBox`! Explicitly set `height: 1.52–1.58` with `TextHeightBehavior(applyHeightToFirstAscent: false, applyHeightToLastDescent: false)` and `StrutStyle(forceStrutHeight: true)` (test visually on both iOS CoreText & Android Impeller/Skia to ensure no diacritic clipping!).
> 2. **Match Uthmanic Canvas Width**: Set `MushafLayoutProfile.forMushaf(6)` to `pageWidth: 412, lineWidth: 412, horizontalPadding: 14` (same as `mushafId == 2`), NOT `390 / 358`, so IndoPak uses the full mobile screen width without excess left/right whitespace.
> 3. **Group Ayah-End Markers with Preceding Word**: In justified lines, never place a `charTypeName == 'end'` rosette as a standalone flex/row child — glue it onto the preceding word (e.g., inside the same cluster widget or non-breaking join) so justification never orphans an ayah number on the left edge.
> 4. **Pages 1–2 Opening Block (Al-Fatihah & Start of Al-Baqarah)**: Do **not** center-align Pages 1–2 like Madinah (`pageNumber <= 2 => isShortLine = true`). Instead, render Pages 1–2 **flush justified inside a narrower centered block (`~82%` of `lineWidth`)** with natural word spacing — matching printed 15-line Majeedi Mushafs.
> 5. **Juz 30 & Short Surah-Ending Lines**: Do **not** force `pageNumber >= 582 => isShortLine = true` for IndoPak! On IndoPak, Juz 30 lines stay **justified** EXCEPT genuine short Surah-ending lines — detect by checking if the line contains the Surah's final verse (`verseNum == _medinaSurahVerseCounts[surahId - 1]`) AND (`baseChars < 36 || nonEndWords <= 5`), then center that line.
> 6. **No Bottom-of-Page Surah Frames**: All 610 IndoPak pages have `0` split-across-pages Surah frames (`bottomFrameSurah` is always `null` when `mushafId == 6` — already guarded by `pageCount == 604`, keep it that way!).

**Additional Reader Wiring Checklist in `mushaf_reader_screen.dart`:**
- Replace all hardcoded `604` in:
  - `PageView.builder` `itemCount` → `mushafTypeById(displayMushafId).pageCount`
  - Jump-to-page dialog (lines 4935–5007): use `totalPages = getPagesCountForMushaf(displayMushafId)`, dynamic `"1 - $totalPages"`, and Surah 114 shortcut pointing to `totalPages`.
  - Juz jumper helper (line 5172): use `getJuzStartPagesForMushaf(displayMushafId)` and `endPage = juzIndex < 29 ? starts[juzIndex + 1] - 1 : totalPages`.
  - Verse-anchored Mushaf switching (lines 1575–1587): replace `pageCount == 604` check with `visibleMushafTypeIds.contains(displayMushafId)` so switching `1405H ↔ IndoPak 15-Line` lands on the exact same ayah!
- **Unified 2-Level Mushaf Picker Sheet** (lines 1900–2100):
  - Upgrade the 4-edition flat list into a clean 2-level selector matching Web's `MushafEditionPicker`:
    - **Script / Layout**: `มุศหัฟมะดีนะฮฺ (604 หน้า)` (sub-choices: `1405H`, `1422H`, `1439H+`) vs `มุศหัฟอินโดปาก 15 บรรทัด (610 หน้า)`
    - **Tajweed Color Toggle** (visible for Madinah `1405H ↔ 21` and `1439H+` `v4TajweedEnabled`; cleanly disabled/hidden with explanatory note for `1422H` and `IndoPak 15-Line`).
    - Show per-edition offline readiness (`พร้อมใช้` / `~10 MB` download button for IndoPak vs `~155 MB` for 1422H/1439H+).
  - **Fix `isReady` check** (lines 1922–1923, 2082): use `final totalPages = mushaf.pageCount;` (`610` for IndoPak) and `isRemoteEdition = mushaf.id == 1 || mushaf.id == 19 || mushaf.id == 6;`.

---

### Phase 6 — Meaning Mode IndoPak Script, Sarabun Thai Font & Clean Defaults
**Files:**
1. `lib/theme/thai_reading_typography.dart` (new):
   - Exposes `kSupportedThaiReadingFonts = ['Noto Sans Thai', 'Sarabun']`, `normalizeThaiReadingFont(...)`, and `thaiReadingTextStyle(String fontFamily, ...)` mapping `'Sarabun'` → `GoogleFonts.sarabun(...)` and `'Noto Sans Thai'` → `GoogleFonts.notoSansThai(...)`.
2. [`lib/providers/settings_provider.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/providers/settings_provider.dart):
   - Guarantee Meaning Mode clutter toggles (`showWordByWord`, `showTransliteration` / karaoke transliteration, and `showTajweedColors`) strictly default to `false` on fresh install and `resetToDefaults()` so first-time users see a clean, uncramped verse card.
   - Sync `thai_font_family` (`'Noto Sans Thai'` | `'Sarabun'`) with Supabase `user_settings`.
3. [`lib/widgets/verse_card.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/verse_card.dart) (lines 928, 1299), [`lib/widgets/tafsir_viewer.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/tafsir_viewer.dart), [`lib/widgets/word_by_word_strip.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/word_by_word_strip.dart):
   - When `settings.arabicFontFamily == 'IndoPak'`:
     - Resolve verse text from `IndoPakTextService.instance.getVerseText(surahId, verseNumber)` (fallback to `verse.arabicText` while loading).
     - Render with `fontFamily: 'IndoPakNastaleeq'`, `fontSize: settings.arabicFontSize * 1.08`, `height: 1.85` (optical size parity with `UthmanicHafs`).
     - Bypass `settings.showTajweedColors` rendering branch (`if (settings.showTajweedColors && settings.arabicFontFamily != 'IndoPak')`).
   - Apply `thaiReadingTextStyle(settings.thaiFontFamily, ...)` to Thai translation, tafsir, and WBW reading text while keeping UI chrome on `Noto Sans Thai`.
4. [`lib/screens/reading_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/reading_screen.dart) (lines 914, 1398, 2295):
   - Trigger `IndoPakTextService.instance.ensureLoaded()` when `arabicFontFamily == 'IndoPak'`.
   - In the Reading Settings bottom sheet, replace the standalone Tajweed switch with the **3-way Arabic Script Style segmented picker** (`อุษมานี` / `ตัจญ์วีด` / `อินโดปาก`) + **Thai Translation Font selector (`Noto Sans Thai` / `Sarabun`)** with live preview!
   - Keep WBW, Transliteration (karaoke), and Tajweed all OFF by default.
   - Also apply `IndoPakNastaleeq` to Bismillah header / continuous reading view when selected.
5. [`lib/screens/settings_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/settings_screen.dart) (lines 823, 931, 970, 1476):
   - Add the **3-way Arabic Font Style selector** (`Uthmani` / `Tajweed` / `IndoPak`) and **Thai Translation Font selector** (`Noto Sans Thai` / `Sarabun`) with live preview in Reading Preferences / Font Settings.
   - Add a **Default Mushaf Edition (`ฉบับมุศหัฟเริ่มต้น`)** tile that opens the shared 2-level Mushaf Edition Picker and updates `MushafReadingProvider.setDisplayMushafId(...)` globally (in addition to keeping the `OfflineMushafSheet` download manager tile).

---

### Phase 7 — Dynamic `604 ↔ 610` Projection Across All Remaining Screens
Audit every screen that displays or navigates to Mushaf page numbers:

| Screen / File | Required Changes |
| :--- | :--- |
| [`lib/screens/goals_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/goals_screen.dart) | • Remove `('page_range', ...)` tab (line 1610) for new Mushaf goals — keep **By Juz (`juz_range`)** and **By Surah (`surah_range`)** only.<br>• Preserve legacy `page_range` goals when editing/displaying.<br>• Dynamic preset copy: replace hardcoded `604` / `582–604` in presets (lines 86–95, 170–181, 755, 934) with `getPagesCountForMushaf(displayMushafId)` & `resolveMushafGoalDisplayRange(...)`.<br>• Replace `.clamp(1, 604)` (line 445) with `.clamp(1, getPagesCountForMushaf(displayMushafId))`. |
| [`lib/screens/browse_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/browse_screen.dart) | • Page tab grid count: `getPagesCountForMushaf(displayMushafId)` (`604` or `610`).<br>• Juz tab page ranges: use `getJuzStartPagesForMushaf(displayMushafId)` + `totalPages` (line 1245).<br>• Surah tab start page badges: use `getMedinaMushafStartPageForSurah(surahId, mushafId: displayMushafId)`. |
| [`lib/screens/home_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/home_screen.dart) | • Verify Continue Reading cards & Custom Mushaf Goal cards (lines 2554, 2645) project canonical pages through `resolveMushafGoalDisplayRange` / `mapCanonicalGoalPageToDisplay` with `displayMushafId`, and display `totalPages` (`604` or `610`) cleanly. |
| [`lib/screens/bookmarks_screen.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/bookmarks_screen.dart) | • Project Mushaf page/verse bookmarks via `displayMushafId` when displaying page numbers and launching `MushafReaderScreen` (if a bookmark was saved in `1405H` and user is in `IndoPak`, map its anchor verse to the IndoPak page). |
| [`lib/widgets/voice_search_sheet.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/voice_search_sheet.dart) & Global Search | • If search allows jumping to a page number (e.g. typing `608`), validate against `1..getPagesCountForMushaf(displayMushafId)` and display the page badge for `displayMushafId`. |

---

### Phase 8 — Cross-Platform Schema & Live Architecture Sync
1. **Apply Supabase Migration** (if not yet executed on production project `atouicznofujiwqavxer`):
   - Run `thai-quran-web/supabase/migrations/20261224000000_add_preferred_mushaf_id.sql` (`ALTER TABLE public.user_settings ADD COLUMN IF NOT EXISTS preferred_mushaf_id integer DEFAULT 2;`).
   - Update `thai-quran-app/docs/SHARED_DATABASE_SCHEMA.sql` to mirror `preferred_mushaf_id`.
2. Update `thai-quran-app/docs/LIVE_ARCHITECTURE_AND_UPGRADE_GUIDE.md` Section 2.2, Section 3.1, and Section 8 changelog upon completion, and sync back to `thai-quran-web/docs/LIVE_ARCHITECTURE_AND_UPGRADE_GUIDE.md`.

---

## 3. Verification & QA Testing Matrix

1. **Automated Tests**:
   - `flutter test test/medina_mushaf_pages_test.dart` (all `604 ↔ 610` boundary, Surah, Juz, and Goal mapping assertions).
   - `flutter analyze` (0 errors, 0 new warnings).
2. **Physical Device Typography Audit (Both iOS & Android — Critical for Nastaleeq!)**:
   - Inspect **Page 1** (Al-Fatihah), **Page 2** (Al-Baqarah 1–5), **Page 3** (standard 15-line dense page), **Page 293–294** (multi-surah transition), **Page 586** (Juz 30 start), **Page 602–603** (short Surah-ending lines like Al-Lail), and **Page 610** (Al-Ikhlas, Al-Falaq, An-Nas).
   - Verify **zero** clipped diacritics/waqf marks, **zero** orphaned ayah-end markers, **zero** excessive horizontal whitespace on 375–430pt phone screens, and crisp manuscript gold verse highlighting (`_MushafHighlightBackdrop`) in both Light & Dark modes.
3. **Offline & Performance QA**:
   - Download IndoPak 15-Line via `OfflineMushafSheet` (`610/610`, ~10 MB) → toggle Airplane Mode → swipe Pages `1 → 610` and verify instant zero-lag rendering.
   - Verify deleting IndoPak offline pack cleanly falls back `displayMushafId` to `2` (`1405H`).
4. **Dynamic Projection & Cross-Device Sync QA**:
   - Switch global Mushaf `1405H → IndoPak 15-Line`: verify Browse Pages updates `604 → 610`, Juz 30 updates `582–604 → 586–610`, existing Khatam goal projects `1..610`, and switching mid-read stays anchored on the exact same verse.
   - Change `preferred_mushaf_id` and `arabic_font_family = 'IndoPak'` on Web → open `thai-quran-app` logged into the same account → verify both settings sync seamlessly.
   - Verify Hifz Mode remains unaffected on 604-page Madinah QCF V1.
