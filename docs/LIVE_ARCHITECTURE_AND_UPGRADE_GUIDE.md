# Live Architecture & Upgrade Guide: `thai-quran-web` & `thai-quran-app`

> [!IMPORTANT]
> **LIVING SOURCE OF TRUTH MANDATE (READ BEFORE ANY UPGRADE)**
> This document (`LIVE_ARCHITECTURE_AND_UPGRADE_GUIDE.md`) is the **Live Source of Truth** for how `thai-quran-web` (Website), `thai-quran-app` (iOS & Android App), `thai-quran-master-data` (Canonical Data Hub), and Supabase work together.
> **Mandatory Rule for All AI Agents & Developers**: Any time you upgrade, add, remove, or modify a font, translation, data pipeline, storage key, API endpoint, audio source, or Supabase table/sync rule in either repository, you **MUST** update this file in the same commit/session.

---

## 1. System Topology & Repositories

| Repository / Service | Local Path | Stack & Runtime | Production Target | Role |
| :--- | :--- | :--- | :--- | :--- |
| **`thai-quran-master-data`** | `/Users/admin/Documents/gits/thai-quran-master-data` | SQLite (`sqlite/thai_quran_master.db`), JSON, CSV, Python build scripts | GitHub (`thai-quran/thai-quran-master-data`) | **Single Canonical Source of Truth** for all Quran Arabic text, Thai translations (`thai_v3`), WBW glosses, footnotes, Al-Mukhtasar tafsir, ayah themes, topics, and mutashabihat. |
| **`thai-quran-web`** | `/Users/admin/Documents/gits/thai-quran-web` | Next.js `16.2.9` (App Router), React `19.2.4`, TypeScript `5`, Tailwind v4 | Vercel (`https://quran-th.com`) | Public web reader, Mushaf reader, Hifz studio, search, and admin moderation portals. |
| **Cloudflare R2 Asset CDN** | `/Users/admin/Documents/gits/thai-quran-web/cloudflare/asset-cdn` | Cloudflare Worker + R2 Bucket (`thai-quran-assets`, APAC) | `https://thai-quran-assets.doxman13.workers.dev` (override via `NEXT_PUBLIC_ASSET_CDN_URL`) | Zero-egress CDN for heavy immutable static assets: Tilawa AI ONNX/WASM (`152 MB`), 604 QCF v1 Mushaf fonts (`92 MB`), and 604 QCF v1 page JSONs (`26 MB`). |
| **`thai-quran-app`** | `/Users/admin/Documents/gits/thai-quran-app` | Flutter (`^3.12.0`), Provider, `sqflite` (SQLite), `just_audio`, `onnxruntime_v2` | iOS App Store & Google Play (`com.abuzayd.iqra`) | 100% offline-capable native mobile reader, Mushaf, Hifz AI recitation tracker, and BLE smart-ring counter. |
| **Supabase** | Shared Cloud Backend | PostgreSQL + Supabase Auth + Realtime + Storage (`app-content`) | `https://atouicznofujiwqavxer.supabase.co` | Cross-device authentication, reading goals, bookmarks, Tadabbur reflections, Hifz logs, and mobile OTA content delivery. |

---

## 2. Where Quran Fonts Are Loaded From

### 2.1 Website (`thai-quran-web`)
1. **Static Base Fonts (`src/app/layout.tsx:12-22`, `src/app/globals.css:1, 86-117`)**:
   - **`UthmanicHafs` (Default Meaning-Mode & WBW Arabic Script)**:
     - Preloaded via `next/font/local` from [`public/fonts/UthmanicHafs.ttf`](file:///Users/admin/Documents/gits/thai-quran-web/public/fonts/UthmanicHafs.ttf) (`--font-uthmanic-hafs`).
     - Fallback `@font-face` in `globals.css:86-93` points to `/fonts/UthmanicHafs.ttf` and remote WOFF2 `https://verses.quran.foundation/fonts/quran/hafs/uthmanic_hafs/UthmanicHafs1Ver18.woff2`.
   - **`Tajweed` (DigitalKhatt Color/Tajweed Script)**:
     - Loaded via `next/font/local` and `@font-face` from [`public/fonts/DigitalKhattQuranicV1.otf`](file:///Users/admin/Documents/gits/thai-quran-web/public/fonts/DigitalKhattQuranicV1.otf) (`--font-tajweed`).
   - **`IndoPakNastaleeq` (IndoPak Waqf Lazim Script — Meaning Mode & 15-Line Majeedi Mushaf)**:
     - Loaded via `@font-face` in `globals.css` from [`public/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.woff2`](file:///Users/admin/Documents/gits/thai-quran-web/public/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.woff2) (`82 KB`, with `.ttf` fallback).
     - Used in Meaning Mode when `arabicFontFamily === 'IndoPak'` (reading `/quran_indopak.json` from Cloudflare R2) and in Mushaf Mode when `mushafId === 6`.
   - **`QcfSurahName` (Surah Header Calligraphy Ligatures)**:
     - Loaded via `@font-face` in `globals.css:103-109` from [`public/fonts/qcf_quran/surah-name-v2.woff`](file:///Users/admin/Documents/gits/thai-quran-web/public/fonts/qcf_quran/surah-name-v2.woff) (renders ligatures `surah001`..`surah114`).
   - **UI & Thai Fonts**:
     - Loaded via Google Fonts in `globals.css:1`: `Noto Sans Thai`, `Sarabun`, `Inter`, `Amiri Quran`, and `Scheherazade New`.
     - UI chrome stays on `--font-sans` (`Noto Sans Thai`), while `thaiFontFamily` (`AppContext.tsx`, normalized via `src/lib/thaiFont.ts`) syncs `--font-thai-reading` (`.font-thai-reading`) across all Thai reading & study surfaces (translations, footnotes, WBW strip/modal, Tafsir, Mushaf verse panel/modal, Topics, Roots, Search, Bookmarks, Tadabbur excerpts, Hifz translation, and Share cards).
2. **Dynamic Per-Page Mushaf Fonts (`src/lib/quranFoundationClient.ts:69-167`)**:
   - Uses the browser `FontFace` API (`document.fonts.add(fontFace)`) with in-memory deduplication (`loadedFontKeys` / `loadingFontPromises`) and **adjacent-page prefetching (`page N`, `N+1`, `N-1`)**:
     - **Mushaf ID `2` (Madinah 1405H) & ID `20` (Madinah 1421H)**: Dynamically loads `qcf_v1_p${pageNumber}` from the Cloudflare R2 Asset CDN (`${NEXT_PUBLIC_ASSET_CDN_URL}/fonts/qcf_v1/p${pageNumber}.ttf`, immutable 1-year cache + CORS/CORP headers via `src/lib/assetCdn.ts`; falls back to local `public/fonts/qcf_v1/` when `NEXT_PUBLIC_ASSET_CDN_URL=""`).
     - **Mushaf ID `21` (Tajweed QUL)**: Renders words using `Tajweed` (`/fonts/DigitalKhattQuranicV1.otf`) with color rule spans, and simultaneously loads `qcf_v1_p${pageNumber}` (`${NEXT_PUBLIC_ASSET_CDN_URL}/fonts/qcf_v1/p${pageNumber}.ttf`) so end-of-ayah markers (`charTypeName === 'end'`) use authentic Medina page glyphs.
     - **Mushaf ID `1` (Madinah 1422H / `QCF V2`)**: Loads `qcf_v2_p${pageNumber}` (`v2/woff2/p${pageNumber}.woff2`) from `verses.quran.foundation` using `code_v2` glyphs and slimmed `qcf_v2_pages/page_${pageNumber}.json` on Cloudflare R2 (falling back to `/api/quran-foundation/page` + `CacheStorage`).
     - **Mushaf ID `19` (Madinah 1439H+ / `QCF V4`)**: Loads `p${pageNumber}-v4` (`v4/colrv1/woff2/p${pageNumber}.woff2`) from `verses.quran.foundation` using `code_v2` glyphs and slimmed `qcf_v4_pages/page_${pageNumber}.json` on Cloudflare R2. Supports both **1439H+ Plain** (`CPAL` Palette `3`/`4` with green/pink ayah rosettes) and **1439H+ Tajweed** (`CPAL` Palette `0`/`1` remapped via `@font-palette-values` to `getTajweedColor()`).
     - **Mushaf ID `6` (IndoPak 15-Line Majeedi · `610` pages)**: Loads single Unicode font `'IndoPakNastaleeq'` (`/fonts/indopak-nastaleeq-waqf-lazim-v4.2.1.woff2`) and slimmed `mushaf/indopak_15_pages/page_1.json`..`page_610.json` (`9.6 MB`, `text_indopak_nastaleeq`) from Cloudflare R2 via `assetCdnUrl`. Uses standalone `.indopak-*` CSS classes calibrated to its intrinsic `2.11` `hhea` metrics (without inheriting Madinah spacing), narrower centered justified opening block on Pages 1–2, centered short Surah-ending lines, and dynamic `604 ↔ 610` projection across Search, Browse, Home, Bookmarks, Recent Reads, and Goals.

### 2.2 Mobile App (`thai-quran-app`)
1. **Static Bundled Fonts (`pubspec.yaml:88-97`)**:
   - `UthmanicHafs`: [`assets/fonts/UthmanicHafs.ttf`](file:///Users/admin/Documents/gits/thai-quran-app/assets/fonts/UthmanicHafs.ttf) — Meaning Mode, WBW, and general Arabic text.
   - `Tajweed`: [`assets/Tajweed/DigitalKhattQuranicV1.otf`](file:///Users/admin/Documents/gits/thai-quran-app/assets/Tajweed/DigitalKhattQuranicV1.otf) — Tajweed Mushaf (`id = 21`) and Tajweed verse rendering.
   - `QcfSurahName`: [`assets/fonts/surah-name-v2.ttf`](file:///Users/admin/Documents/gits/thai-quran-app/assets/fonts/surah-name-v2.ttf) — Surah calligraphy headers.
   - Thai & Latin UI fonts (`Sarabun`, `Prompt`, `NotoSansThai`, `IBM Plex Sans Thai`, `Amiri`, `ScheherazadeNew`, `Lateef`) are resolved via `google_fonts` and prewarmed in [`lib/theme/app_theme.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/theme/app_theme.dart).
2. **Dynamic Per-Page Mushaf Fonts (`lib/data/quran_foundation_repository.dart`)**:
   - **Bundled 604 QCF V1 Fonts (`assets/qcf_v1_fonts/p1.ttf` .. `p604.ttf`, `mushafId = 2`)**:
     - `DynamicFontLoader.loadFont()` loads `assets/qcf_v1_fonts/p$page.ttf` into Flutter's engine at runtime via `FontLoader('qcf_v1_p$page')` with zero network requests (also powers Hifz Studio).
   - **Medina 1422H (`mushafId = 1`, QCF V2) & Medina 1439H+ (`mushafId = 19`, QCF V4 Plain + Tajweed via CPAL Patching)**:
     - `mushafId = 1` loads `qcf_v2_p$page` from `https://verses.quran.foundation/fonts/quran/hafs/v2/ttf/p$page.ttf` and slimmed page layout JSONs from Cloudflare R2 (`/mushaf/qcf_v2_pages/page_$page.json`).
     - `mushafId = 19` downloads one unstripped `.ttf` per page (`fonts/qcf_v4_plain_light/p$page.ttf`, cached on disk as `fonts/p$page-v4.ttf`, ~155 MB full offline pack) and page layout JSONs from R2 (`/mushaf/qcf_v4_pages/page_$page.json`). At load time, `DynamicFontLoader.patchCpalPalette0()` patches the 16 BGRA entries of `CPAL` palette 0 in memory into 4 theme/mode variants (`p$page-v4-{plain,tajweed}-{light,dark}`, toggled by `MushafReadingProvider.v4TajweedEnabled`), with automatic `stripColorFontTables()` fallback if color registration fails. Both font registration (6s) and page fetch (20s) enforce timeouts, background offline downloads run persistently via `MushafOfflineDownloadManager`, and failed loads surface a 1-tap fallback to offline `1405H`. Mushaf verse highlighting is painted cleanly behind words via `_MushafHighlightBackdrop` (`RenderProxyBox`) rather than `TextSpan.backgroundColor`.

---

## 3. Where Quran Text, Translations, WBW, Tafsir, Themes & Audio Are Loaded From

### 3.1 Master Comparison Table (Web vs. App)

| Content Domain | Canonical Master Source (`thai-quran-master-data`) | Website (`thai-quran-web`) Source & Loader | Mobile App (`thai-quran-app`) Source & Loader |
| :--- | :--- | :--- | :--- |
| **Arabic Verse Text (Uthmani)** | `sqlite/thai_quran_master.db` -> `quran_verses.text_uthmani` | `/public/quran_arabic.json` fetched & sanitized in [`src/lib/quranArabic.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/quranArabic.ts) | `assets/quran_offline.db` (`verses.text_uthmani`) via [`OfflineQuranDatabaseService`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/offline_quran_database_service.dart) |
| **604 Mushaf Pages & Glyph Lines** | QCF V1 1405H 15-line layout | Cloudflare R2 CDN (`${NEXT_PUBLIC_ASSET_CDN_URL}/mushaf/qcf_v1_pages/page_1.json`..`page_604.json`, mirrored in `public/mushaf/qcf_v1_pages/`) via [`src/lib/quranFoundationClient.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/quranFoundationClient.ts) | `assets/qcf_v1_pages/page_1.json`..`page_604.json` via [`QuranFoundationRepository`](file:///Users/admin/Documents/gits/thai-quran-app/lib/data/quran_foundation_repository.dart) |
| **Tajweed Color Rules** | QUL Hafs Tajweed markup | `/public/data/Tajweed/qul-hafs-tajweed.json` parsed by [`src/lib/tajweedService.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/tajweedService.ts) | `assets/Tajweed/qul-hafs-tajweed.json` + `verses.text_tajweed` parsed by [`lib/services/tajweed_service.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/tajweed_service.dart) |
| **Default Thai Translation (`thai_v3`)** | `quran_verses.translation_th_clean` & `json/thai_v3.json` | `src/data/thai_v3.json` via [`src/lib/translations/resolveVerseTranslation.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/translations/resolveVerseTranslation.ts) | `assets/quran_offline.db` (`verses.translation_th`) + `assets/thai_v3.json` + OTA via [`RemoteContentService`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/remote_content_service.dart) |
| **All Built-in Translations (100% Offline-First)** | `thai_v3`, `en_saheeh`, `en_hilali_khan`, `en_bridges`, `en_usmani`, `en_haleem`, `ms_basmeih` | `src/data/*.json` via [`resolveVerseTranslation.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/translations/resolveVerseTranslation.ts) | All 7 translations are 100% bundled offline-first in `assets/` (`thai_v3.json`, `en_saheeh.json`, `en_hilali_khan.json`, `en_bridges.json`, `en_usmani.json`, `en_haleem.json`, `ms_basmeih.json`) + `quran_offline.db`. No runtime background downloads or `FOREGROUND_SERVICE_DATA_SYNC` required. |
| **Downloadable Extra Translations** | Quran.com v4 API (`api.quran.com/api/v4`) | Proxied via `/api/quran-foundation/translation` and stored in **IndexedDB** (`thai-quran-translations`, [`downloadStore.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/translations/downloadStore.ts)) | Optional extra API downloads via [`TranslationDownloader`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/translation_downloader.dart) into SQLite **`translations.db`** (runs in standard UI overlay, no foreground service). |
| **Footnotes (`thai_footnotes`, etc.)** | `thai_footnotes` table & `json/thai_footnotes.json` | `src/data/thai_footnotes.json` & `en_*_footnotes.json` via [`src/lib/thaiFootnotes.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/thaiFootnotes.ts) | `assets/footnotes/*.json` loaded by [`FootnoteService`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/footnote_service.dart) + live API for downloaded translations |
| **Short Tafsir (Al-Mukhtasar)** | `tafsir_mukhtasar` table & `json/tafsir_thai_mokhtasar.json` | `src/data/tafsir_thai_mokhtasar.json`, `tafsir_eng_mokhtasar.json`, `indonesian-mokhtasar.json` via [`src/lib/shortTafsir.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/shortTafsir.ts) | `assets/quran_offline.db` (`verses.tafsir_th`) + `assets/tafsir_*_mokhtasar.json` + OTA key `mokhtasar_short_tafsir` |
| **Tafsir Tazkirul Quran (ตัซกีรุลกุรอาน)** | `public/data/tafsir/tazkirul/{1..114}.json` | Per-surah JSON (`public/data/tafsir/tazkirul/{id}.json`) via [`src/lib/tazkirulTafsir.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/tazkirulTafsir.ts) & [`src/components/TafsirViewer.tsx`](file:///Users/admin/Documents/gits/thai-quran-web/src/components/TafsirViewer.tsx) | Bundled offline per-surah JSONs (`assets/tafsir/tazkirul/1.json`..`114.json`) via [`TazkirulTafsirService`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/tazkirul_tafsir_service.dart) & [`TafsirViewer`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/tafsir_viewer.dart) |
| **Word-by-Word (WBW) (83,665 words)** | `wbw_words` table (`th`, `en`, `ms`, `root_arabic`, `transliteration`) | `/public/data/wbw/1.json`..`114.json` fetched per surah in [`src/lib/useWordByWord.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/useWordByWord.ts) | `assets/quran_offline.db` (`words` table) queried by `OfflineQuranDatabaseService.getVerseWords()` |
| **Ayah Themes & Topics** | `ayah_themes` & `quran_topics` tables | `src/data/reconciled_thai_quran_themes.json`, `qul_ayah_themes.json`, `topics.json` | `assets/quran_offline.db` (`qul_ayah_themes`, `topics`, `topic_verses`) + `assets/reconciled_thai_quran_themes.json` (OTA `quran_themes`) |
| **Triliteral Roots & Mutashabihat** | `wbw_words.root_arabic` & `mutashabihat` table | `src/data/roots_index.json`, `/public/data/root_forms.json`, `src/data/mutashabihat.json` | `assets/quran_offline.db` (`words.root_arabic`, `mutashabihat` table) |
| **Verse Audio Recitations (14 Qaris + Thai Translation Audio)** | Quran Foundation API + EveryAyah CDN + DuayRak TV (`@AlhamdTV` — Umar Aphichat Sujitwansri) | Arabic via `/api/quran-foundation/audio` (`useVerseAudio.ts`) + optional paired Thai voice (`audio/thai/umar/{SSS}{AAA}.mp3` & `intro/{SSS}.mp3` on R2 CDN via `umarThaiAudio.ts`) | `QuranFoundationRepository` + EveryAyah fallback + optional paired R2 Thai clip in [`MushafAudioProvider`](file:///Users/admin/Documents/gits/thai-quran-app/lib/providers/mushaf_audio_provider.dart) |
| **WBW Word Tap Audio** | QuranCDN WBW Audio | `https://audio.qurancdn.com/wbw/${sPad}_${vPad}_${wPad}.mp3` | `https://audio.qurancdn.com/$audioPath` (`lib/widgets/word_by_word_strip.dart:124-179`) |
| **AI Recitation / Voice Search Model** | Tilawa / FastConformer ONNX | Cloudflare R2 CDN (`spliced-clean-1-int8.onnx` ~65 MB + WASM runtime) cached permanently in browser `CacheStorage` for both Hifz & Voice Search | `assets/models/fastconformer_full_mixed.onnx` extracted to `${supportDir}/fastconformer_full_mixed.onnx` (`lib/services/recitation_engine.dart`) |

---

## 4. How the Website (`thai-quran-web`) Works

### 4.1 App Router & Core Screens
- **`src/app/layout.tsx`**: Loads `UthmanicHafs` and `Tajweed` fonts, wraps the app in `<AppProvider>` (`src/context/AppContext.tsx`), and renders global navigation and audio player bars.
- **`src/app/page.tsx` (`HomeLaunchpad` / `SurahList`)**: Displays Continue Reading cards (Verse Goals & Mushaf Goals), Quick Links (system + custom user-pinned surahs), Streak & Daily Stats, and the 114 Surah / 30 Juz index.
- **`src/app/surah/[id]/page.tsx` (`SurahReader.tsx`)**: Meaning Mode reader. Supports Verse-by-Verse and Reading/Continuous display modes, up to 2 simultaneous translations (`primaryTranslationId`, `secondaryTranslationId`), interactive Word-by-Word (`useWordByWord.ts`), inline clickable footnotes (`thaiFootnotes.ts`), Al-Mukhtasar short tafsir drawer (`shortTafsir.ts`), Ayah themes, Mutashabihat (similar verses) indicators, and Tadabbur personal/public reflections.
- **`src/app/mushaf/[profileId]/page.tsx`**: 604-page Mushaf reader supporting Medina 1405H (`mushafId = 2`) and Tajweed QUL (`mushafId = 21`), page-range goals, page bookmarks, and verse bookmarks.
- **`src/app/hifz/page.tsx`**: Takrar Memorization & Review studio (`src/lib/hifz/hifzEngine.ts`) with hands-free Tilawa AI microphone tracking (`src/lib/tilawaRecitation.ts`).

### 4.2 State Management & Multi-User Local Storage Scoping
- `AppContext.tsx` is the central state container.
- All browser `localStorage` keys are scoped per user via [`src/lib/shared/userScope.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/shared/userScope.ts) (`<baseKey>:<userId>` when logged in, `<baseKey>:local` when guest) so multiple accounts on the same browser never overwrite or leak into one another.

---

## 5. How the Mobile App (`thai-quran-app`) Works

### 5.1 Bootstrap & Provider Architecture
- **Startup (`lib/main.dart:45-63`)**:
  1. `FootnoteService().init()` loads bundled footnote JSONs.
  2. `RemoteContentService.instance.cleanOnAppUpgrade()` clears stale OTA JSON files when `package_info_plus` detects an app version bump.
  3. `Firebase.initializeApp()` and `Supabase.initialize()` initialize cloud clients.
  4. `JustAudioBackground.init()` sets up lock-screen media playback notifications.
  5. `initializeDownloadService()` configures background translation downloads.
- **SQLite Versioned Offline Database (`lib/services/offline_quran_database_service.dart`)**:
  - `assets/quran_offline.db` is copied into the device database directory on first run or whenever `SharedPreferences` `offline_quran_db_version < _targetDbVersion` (currently **`45`**, `line 11`).
  - **CRITICAL UPGRADE RULE**: Whenever you rebuild `assets/quran_offline.db` with updated verses, WBW, topics, or themes, you **MUST increment `_targetDbVersion`** in `lib/services/offline_quran_database_service.dart:11` (and set `PRAGMA user_version`) so existing users' devices overwrite their cached SQLite file on upgrade!

### 5.2 OTA Remote Content Updates (`lib/services/remote_content_service.dart`)
- Every 24 hours (`_checkCooldown = Duration(hours: 24)`), `WelcomeScreen` triggers `RemoteContentService.instance.updateAllIfDue()`.
- It queries Supabase table `public.app_content_versions` for active keys (`thai_v3`, `quran_themes`, `mokhtasar_short_tafsir`).
- If `remote.version > localVersion`, it downloads the JSON file from Supabase Storage bucket `app-content` into `${supportDir}/remote_content/` and, for `thai_v3`, runs `OfflineQuranDatabaseService.updateThaiTranslation()` to batch-update `verses.translation_th` inside `quran_offline.db`.
- *(Note: On `thai-quran-web`, OTA downloads from Supabase Storage are intentionally bypassed in `src/lib/supabase/remoteContent.ts:46-50` so web traffic serves static Vercel assets without consuming Supabase Storage bandwidth.)*

### 5.3 In-App Version Check & Force Update (`lib/services/app_update_service.dart`)
- On launch in [`HomeScreen`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/home_screen.dart) (`checkAndPromptOnStartup`) and manually from [`SettingsScreen`](file:///Users/admin/Documents/gits/thai-quran-app/lib/screens/settings_screen.dart) (`checkManuallyAndPrompt`), `AppUpdateService` compares `PackageInfo` (`version`, `buildNumber`) against `public.app_version_config` (`id = 'android' | 'ios'`).
- **Force Update**: Triggered when the installed version/build is below `min_version` / `min_build_number`, or below `latest_version` / `latest_build_number` with `is_force_update = true`. Presents [`AppUpdateDialog`](file:///Users/admin/Documents/gits/thai-quran-app/lib/widgets/app_update_dialog.dart) with `barrierDismissible = false` and `PopScope(canPop: false)`.
- **Soft Update**: Triggered when below `latest_version` / `latest_build_number` without force flag. Users can tap **Later** (`ไว้ภายหลัง`), which stores `app_update_dismissed_version` and `app_update_dismissed_at` in `SharedPreferences` for a 24-hour cooldown.

---

## 6. Cross-Device Database Sync Architecture (`Supabase`)

Both `thai-quran-web` and `thai-quran-app` connect to Supabase project `atouicznofujiwqavxer` (`https://atouicznofujiwqavxer.supabase.co`).

| Domain | Supabase Table(s) | Web Module | App Provider / Repo | Conflict Resolution Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **Free Read (Meaning)** | `user_reading_state`, `reading_profiles` (`slug='free_read'`) | `src/lib/supabase/userReadingState.ts` | `LocalReadingProvider` | `furthest_unread_index = max(local, remote)`; `last_viewed_index` uses newer `updated_at` (clamped if >5m in future). |
| **Verse Reading Goals** | `reading_profiles`, `user_reading_profiles` (linked via `web_profile_id`) | `src/lib/supabase/readingProfiles.ts` | `LocalReadingProvider` | Matched by `id` / `web_profile_id` / `slug`. `furthest_unread_index = max(local, remote)`. Soft-delete tombstone `deleted_at` always wins and purges after 30 days. |
| **Meaning Recent Readings** | `recent_readings` | `src/lib/supabase/recentReadings.ts` | `LocalReadingProvider` | Keyed by `(user_id, surah_id, profile_id)`. Newer `read_at`/`updated_at` wins; top 20 retained. |
| **Mushaf Goals & Free Read** | `mushaf_profiles` | `src/lib/supabase/mushaf.ts` | `MushafReadingProvider` | Matched by `(mushaf_id, slug)`. `furthest_unread_page = max(local, remote)`, `last_viewed_page` by newer `updated_at`, `deleted_at` tombstone always wins. |
| **Mushaf Recent Readings** | `mushaf_recent_readings` | `src/lib/supabase/mushaf.ts` | `MushafReadingProvider` | Keyed by `(user_id, mushaf_id, recent_key)` where `recent_key` is `free:surah:<id>` or `profile:<uuid>`. Newer `read_at` wins. |
| **Verse Bookmarks** | `bookmark_categories`, `bookmarks` | `src/lib/supabase/bookmarks.ts` | `LocalReadingProvider` | Keyed by `(user_id, category_id, surah_id, verse_id)`. Deletion tombstones flushed before union merge. |
| **Mushaf Bookmarks** | `mushaf_page_bookmarks`, `mushaf_verse_bookmarks` | `src/lib/supabase/mushaf.ts` | `MushafReadingProvider` | Page bookmarks keyed by `(user_id, mushaf_id, page_number)`; verse bookmarks by `(user_id, mushaf_id, page_number, verse_key)`. |
| **Tadabbur Notes & Likes** | `tadabbur_notes`, `tadabbur_likes` + RPC `toggle_tadabbur_like` | `src/lib/supabase/tadabbur.ts` | `NotesProvider` / `TadabburRepository` | Keyed by `(user_id, surah_id, verse_id)`. Timestamp LWW (`updated_at`) + deletion tombstones (`deleted_note_keys_v1` / `quran_deleted_notes_meta`). |
| **Tadabbur UGC Moderation** | `tadabbur_reports`, `user_blocks` | `src/lib/supabase/tadabbur.ts` | `TadabburRepository` | Reports upserted on `(note_id, reporter_user_id)`; blocked user IDs synced via `user_blocks` + local storage fallback. |
| **Daily Streaks & History** | `user_reading_history` | `src/lib/supabase/readingHistory.ts` | `StatsProvider` | Additive union on `(user_id, read_date, verse_key)`. |
| **Completed Surahs** | `user_completed_surahs` | `src/lib/supabase/completedSurahs.ts` | `LocalReadingProvider` | Keyed by `(user_id, mode, surah_id)` with deletion tombstones (`_deletedCompletedReadSurahs`). |
| **Pinned Quick Links** | `custom_quick_links` | `src/lib/supabase/customQuickLinks.ts` | `HomeScreen` | LWW on `updated_at` + deletion tombstones. |
| **Hifz Progress, Midway Session & Logs** | `hifz_progress`, `hifz_history`, `hifz_active_sessions` | `src/lib/hifz/hifzRepository.ts` | `HifzRepository` | `new_verses_completed = local \|\| remote`, `review_count = max(local, remote)`, history deletion tombstones (`hifz_deleted_history_ids`), active midway session uses newer `last_updated_ms` with `is_cleared` tombstone, synced on login & app resume. |
| **User Settings** | `user_settings` | `src/lib/supabase/userSettings.ts` | `SettingsProvider` | LWW comparing local `settings_updated_at` vs remote `updated_at` (includes fonts, dark mode, translation slots, WBW toggle/lang, footnotes, Tajweed colors, reciter ID). |
| **Account Deletion** | RPC `public.delete_own_account()` | `src/context/AppContext.tsx` (`/profile`) | `SupabaseProvider.deleteAccount()` (`SettingsScreen`) | `SECURITY DEFINER` RPC deletes all user rows across every table (including public/anonymous Tadabbur notes) + `auth.users` record, followed by local storage/SQLite wipe. |
| **App Version Control** | `app_version_config` | *(Admin / Supabase Table Editor)* | `AppUpdateService` (`HomeScreen`, `SettingsScreen`) | Public read (`is_active = true`) for `anon`/`authenticated`; compares `PackageInfo` semver & build number against `min_*` and `latest_*` with 24h soft-update dismissal cooldown. |

---

## 7. Step-by-Step Playbooks for Future Upgrades

### Playbook A: Updating Thai Translation (`thai_v3`), Footnotes, WBW, or Tafsir
Whenever a scholarly correction or typo fix is made to Quranic text, Thai translation, WBW, footnotes, or Al-Mukhtasar tafsir:
1. **Update Canonical Source (`thai-quran-master-data`)**:
   - Edit or run the compilation script in `/Users/admin/Documents/gits/thai-quran-master-data`:
     ```bash
     cd /Users/admin/Documents/gits/thai-quran-master-data
     python3 scripts/build_master_datasets.py
     python3 scripts/verify_master_datasets.py
     python3 scripts/export_db_for_web.py
     ```
2. **Propagate to `thai-quran-web`**:
   - Ensure updated JSON files are written to `thai-quran-web/src/data/` (`thai_v3.json`, `thai_footnotes.json`, `tafsir_thai_mokhtasar.json`, `reconciled_thai_quran_themes.json`) and `thai-quran-web/public/data/wbw/1.json`..`114.json`.
3. **Propagate to `thai-quran-app`**:
   - Copy updated JSONs to `thai-quran-app/assets/` (`thai_v3.json`, `assets/footnotes/thai_footnotes.json`, `tafsir_thai_mokhtasar.json`, `reconciled_thai_quran_themes.json`).
   - Rebuild `thai-quran-app/assets/quran_offline.db` and **increment `_targetDbVersion`** (e.g., from `41` to `42`) in [`lib/services/offline_quran_database_service.dart:10`](file:///Users/admin/Documents/gits/thai-quran-app/lib/services/offline_quran_database_service.dart#L10).
   - *(Optional Instant OTA for Mobile Users)*: Upload the updated JSON (`thai_v3.json`, `reconciled_thai_quran_themes.json`, or `tafsir_thai_mokhtasar.json`) to Supabase Storage bucket `app-content`, update `version` and `sha256` in `public.app_content_versions`, and mobile devices will pull it within 24 hours without an App Store / Play Store update.

### Playbook B: Adding or Updating a Downloadable Translation
1. **Web (`thai-quran-web`)**:
   - Add the translation metadata and Quran.com `resourceId` to [`src/lib/translations/hierarchy.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/translations/hierarchy.ts) and [`src/lib/translationLabels.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/translationLabels.ts).
   - Verify `/api/quran-foundation/translation?translationId=<resourceId>` returns all 6,236 verses and caches in IndexedDB (`src/lib/translations/downloadStore.ts`).
2. **App (`thai-quran-app`)**:
   - Add the translation entry to [`lib/shared/translation_hierarchy.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/shared/translation_hierarchy.dart) and [`lib/providers/settings_provider.dart`](file:///Users/admin/Documents/gits/thai-quran-app/lib/providers/settings_provider.dart).
   - `TranslationDownloader` (`lib/services/translation_downloader.dart`) will automatically support downloading it into `translations.db`.

### Playbook C: Adding or Modifying a Cross-Device Synced Feature
1. Write a new SQL migration in `thai-quran-web/supabase/migrations/<timestamp>_<name>.sql` with `ENABLE ROW LEVEL SECURITY` and explicit `auth.uid() = user_id` policies.
2. Mirror the schema documentation in `docs/SHARED_DATABASE_SCHEMA.sql` in both `thai-quran-web` and `thai-quran-app`.
3. On Web: Scope any new `localStorage` keys using `scopedStorageKey(baseKey, userId)` in [`src/lib/shared/userScope.ts`](file:///Users/admin/Documents/gits/thai-quran-web/src/lib/shared/userScope.ts) and wire sync into `syncAllWithSupabaseInternal` in `src/context/AppContext.tsx`.
4. On App: Wire sync into `_syncExternalProvidersWithAuth` and `_resumeSync` in [`lib/main.dart:144-220`](file:///Users/admin/Documents/gits/thai-quran-app/lib/main.dart#L144-L220), and ensure `delete_own_account` cleans up the new table.
5. Update **Section 6** of this `LIVE_ARCHITECTURE_AND_UPGRADE_GUIDE.md` file.

---

## 8. Upgrade Changelog (Living Log)

| Date | Author / Agent | Platform(s) | Summary of Upgrade |
| :--- | :--- | :--- | :--- |
| `2026-11-14` | Antigravity AI | Web + App + Master Data | Initialized `LIVE_ARCHITECTURE_AND_UPGRADE_GUIDE.md` as the central living architecture & upgrade reference alongside `LAUNCH_AND_AUDIT_PLAN.md`. |
| `2026-11-14` | Antigravity AI | Web + App + Supabase | Completed Phase 1–3 Launch & Sync Audit upgrades: added `delete_own_account()` RPC & UI (`SYNC-01`), fixed Web Mushaf bookmark sync & tombstones (`SYNC-02`), added App `user_completed_surahs` sync (`SYNC-03`), removed fake `1:1` rows from `user_reading_history` (`SYNC-04`), fixed App `NotesProvider` server UUID & tombstones (`SYNC-05`), unified Web/App `user_settings` & Hifz sync (`SYNC-06..08`), fixed Mushaf verse counts & `/profile` reports (`BUG-WEB-01..02`), added iOS `PrivacyInfo.xcprivacy` + `DEVELOPMENT_TEAM = Q79G7KWMQG` (`IOS-01..02`), configured Android release signing + `proguard-rules.pro` + optional BLE (`AND-01..03`), and added Tadabbur UGC moderation (`tadabbur_reports`, `user_blocks`), IAP policy compliance, and Privacy Policy links (`POL-01..03`). |
| `2026-11-14` | Antigravity AI (Flash) | App (`thai-quran-app`) | Removed duplicate legacy Mushaf floating translation card (`_TranslationPanel`) in `lib/screens/mushaf_reader_screen.dart` so long-pressing a verse exclusively opens the modern `_MushafVerseDetailSheet` meaning & tafsir modal. |
| `2026-11-14` | Antigravity AI (Flash) | Web (`thai-quran-web`) | Removed mobile-app-only settings from `src/app/settings/page.tsx`: "Keep Screen Awake / เปิดหน้าจอตลอดขณะอ่าน" (`keepAwake`) and "Offline Content / เนื้อหาออฟไลน์" (`showOfflineModal`). |
| `2026-11-14` | Antigravity AI (Flash) | App (`thai-quran-app`) | Removed web-only / dead settings and dead code: removed `webHostUrl` / `web_host_url`, `meaningDisplayMode` from `SettingsProvider` and `localization.dart`, and removed duplicate ~340-line `_AuthBottomSheetContent` widget in `lib/screens/settings_screen.dart` delegating directly to canonical `AuthBottomSheet`. |
| `2026-11-16` | Antigravity AI | App + Supabase | Added Supabase-driven In-App Update & Force Update system (`public.app_version_config`, `AppUpdateService`, `AppUpdateDialog`, Settings manual check + dynamic `PackageInfo` display), bumped app to `1.0.2+5`. |
| `2026-11-23` | Antigravity AI (Flash) | Web + App + Supabase | Fixed PC Share Card right-edge clipping (`VerseShareModal.tsx`); upgraded Mobile Share Studio (`VerseShareSheet`) to 4-button Web parity (`คัดลอกข้อความ`, `คัดลอกรูป`, `บันทึกภาพ`, `แชร์`) via native `com.thaiquran.app/media_share` channel on iOS & Android with Facebook/Instagram smart image-only activity source; added `บันทึกตะดับบุร` to Meaning Mode (`reading_screen.dart` & `verse_card.dart`); added `auth.getUser()` cross-device display name sync (`AppContext.tsx` & `SupabaseProvider`); hardened Hifz (`กำลังท่องจำ`) active session flush & resume sync; enforced mandatory admin review on all Community/Private Tadabbur posts & text edits (`20261123000000_enforce_tadabbur_public_review.sql`); optimized Supabase Nano connection concurrency and query batching (`hifz_progress` batch upsert, `hifz_history` bounded query, 15s `refreshCurrentUser` cooldown, staged bootstrap concurrency, and removal of legacy `recent_readings` `42703` fallback); bumped app to `1.0.3+13`. |
| `2026-11-26` | Antigravity AI | Master Data + Web + App | Verified full datasource parity (`thai_v3`, 83,665 WBW words incl. `42:36:5`, 7,351 footnotes, Short Tafsir Al-Mukhtasar, Ayah Themes, Topics, EN/MS translations); synced Hifz hidden-stage verse-by-verse reveal + auto-tally + above-the-fold UI parity across App & Web; synced `wbw_thai_gloss_map.json`; bumped `OfflineQuranDatabaseService._targetDbVersion` & `PRAGMA user_version` to `44` and app version to `1.0.4+16`. |
| `2026-11-29` | Antigravity AI | Master Data + Web + App + Hifz + WBW | Completed deep AI + final gate audit across all 1,085 ayah themes (900 stage-2 fixes + 125 reviewed flags + 65 sibling-language syncs, 0 prescan findings); rebuilt & verified `thai_quran_master.db` & `json/quran_themes.json`; synced `qul_ayah_themes*.json` & SQLite offline DBs across Web, Mobile, Hifz, and WBW; bumped `OfflineQuranDatabaseService._targetDbVersion` & `PRAGMA user_version` to `45` (`thai-quran-app`) and `42` (`hifz-quran-app`). |
| `2026-12-11` | Antigravity AI | Web + App + Cloudflare R2 (`thai-quran-assets`) | Extracted, QC-audited, and uploaded 6,233 Thai-only per-verse narrations (`audio/thai/umar/{SSS}{AAA}.mp3`, omitting source-truncated tails `67:30`, `69:52`, `70:44`) plus 114 surah intros (`audio/thai/umar/intro/{SSS}.mp3`) by **คุณอุมัร อภิชาต สุจิตวรรณศรี (เพจ ด้วยรักทีวี)** to Cloudflare R2 (`thai-quran-assets`). Wired **"เล่นพร้อมเสียงแปลไทยหลังจบอายะฮฺ"** pairing toggle across `ReciterPicker`, `SurahReader`, `VerseAccordion`, and Mushaf Mode (`useVerseAudio` / `useVerseAudioPlaylist` on Web; `SettingsProvider` / `ReciterPickerSheet` / `MushafAudioProvider` on Flutter App), while keeping Hifz memorization loops Arabic-only. |
| `2026-12-11` | Antigravity AI | Web + App | Added dual-source **Tazkirul Quran (ตัซกีรุลกุรอาน)** tafsir (`assets/tafsir/tazkirul/1..114.json` bundled offline in `thai-quran-app`, served via `TazkirulTafsirService` & editorial `TafsirViewer` with `[หมายเหตุ: ...]` callouts, comfortable larger typography, full-width landscape placement, and expandable reader) across Meaning Mode (`VerseCard`), `VerseActionSheet`, and Mushaf Verse Detail Sheet (`_MushafVerseDetailSheet`); aligned landscape Meaning/Arabic top baseline (`topSpacing: 0`); added Meaning Mode `_MeaningAudioControlBar` continuous surah playback (`playSurahVerses`) swapping the bottom action bar during active playback; fixed Android 13+/release media playback notifications via `requestAndroidNotificationPermission()` in `MushafAudioProvider` and `android/app/src/main/res/raw/keep.xml`. |
| `2026-12-12` | Antigravity AI | Web (`thai-quran-web`) | Loaded `Sarabun` in `globals.css`, added `src/lib/thaiFont.ts` normalization & `--font-thai-reading` CSS variable sync in `AppContext.tsx`, and applied `.font-thai-reading` across all Thai reading & study surfaces (WBW strip, `TafsirViewer`, Mushaf verse panel/modal, Topics, Roots, `AyahThemeCard`, Global Search, Bookmarks, Tadabbur excerpts, Hifz translation, and `ShareSlideCard` / `VerseShareModal` measurement) while keeping UI chrome on `Noto Sans Thai`. |
| `2026-12-12` | Antigravity AI | Web + App | Added circular WebP portraits (`public/images/reciters/*.webp` on Web, `assets/images/reciters/*.webp` on `thai-quran-app`) for all 14 reciter entries (`ReciterPicker` / `ReciterPickerSheet` & `ReciterSelectorTile`); opened Hifz WBW root-explorer links in a new tab with `pointer-events-none` while blurred (`WordDetailModal`, `VerseWordByWordModal`, `HifzVerseDisplay`); refined single-ayah theme header in `SurahReader.tsx` (`text-xs` with inline ayah range). |
| `2026-12-15` | Antigravity AI | App + Web + R2 CDN | Enabled **Medina 1422H (`mushafId = 1`, QCF V2)** and **Medina 1439H+ Plain (`mushafId = 19`, QCF V4)** alongside `1405H (2)` & `Tajweed (21)` (`visibleMushafTypeIds = {2, 1, 19, 21}`); generated & uploaded 1,208 CPAL-patched Light/Dark V4 `.ttf` fonts to Cloudflare R2 (`fonts/qcf_v4_plain_{light,dark}/p1..604.ttf`); added `medinaV2PageStarts` and canonical 1405H Custom Goal dynamic page-range mapping (`resolveMushafGoalDisplayRange`, `mapCanonicalGoalPageToDisplay`, `mapDisplayGoalPageToCanonical`) across Goals, Home, Browse, Bookmarks, and Reader; added dynamic Surah banner placement across V1/V2/V4 and 1-tap `1405H` offline fallback; unified the brightened 4-color `TajweedPalette` and upgraded `TajweedColorGuideSheet` with 4-color filters, Silent letters rule (#7), and 14 Al-Husary audio clips. |
| `2026-12-15` | Antigravity AI | App (`thai-quran-app`) | Fixed Android `1439H+` (`mushafId = 19`) `FontLoader.load()` Impeller deadlock & retry poisoning: added pure-Dart `DynamicFontLoader.stripColorFontTables()` to strip `COLR`/`CPAL` tables and recalculate SFNT checksums (`0xB1B0AFBA`), unified `1439H+` to the single monochrome `p{N}-v4-light` font family (~155 MB offline instead of ~320 MB, themed via `TextStyle.color`), added 6s `FontLoader.load()` & 20s `_fetchPageImpl` timeouts with clean `_inFlightPageFetches`/`_inFlightLoads` eviction and `font=` stage diagnostics. |
| `2026-12-15` | Antigravity AI | App (`thai-quran-app`) | Fixed cyclic `.whenComplete` self-deadlock in `DynamicFontLoader.loadFont` and removed plain-TCP `connectionFactory` (`HTTP 400` on R2 HTTPS); added persistent `MushafOfflineDownloadManager` background downloads, `[2, 1, 19, 21]` `1405`-first Mushaf ordering, and unready-Mushaf selection blocking; added zero-extra-download `1439H+` Tajweed toggle (`MushafReadingProvider.v4TajweedEnabled`) via single-file `p{N}-v4.ttf` storage + runtime `DynamicFontLoader.patchCpalPalette0()`; replaced `TextSpan.backgroundColor` with `_MushafHighlightBackdrop` (`RenderProxyBox`) merged manuscript gold highlighting across all 4 Mushafs. |
| `2026-12-19` | Antigravity AI | App (`thai-quran-app`) | Ported the Web audio player loop/settings to the phone for parity: added `PlaybackMode` (`once`, `continuous`, `continuous-next-surah`, `repeat-ayah`, `repeat-surah`, `repeat-range`), playback speed (`0.75–2.0x` via `just_audio.setSpeed`), finite/infinite repeat counts (`∞/1×/2×/3×/5×/10×`), and verse-number-based `repeat-range` looping. Added `lib/models/playback_settings.dart` and the `AudioPlaybackSettingsSheet` (mode / range / loop-count / speed / reset-to-default), wired a "Audio Settings" (`tune`) button into the Mushaf reader floating audio bar and the Meaning Mode audio bar, and added device-level `quran_playback_mode` / `quran_playback_speed` / `quran_playback_repeat_count` SharedPreferences keys (range stays session-only). Completion is now mode-aware in `MushafAudioProvider` (surah-end stop for `continuous`, cross-surah/page advance for `continuous-next-surah`, pre-expanded finite loops or `LoopMode.all` for infinite loops), while Hifz `playRange` keeps its own Arabic-only repeat behaviour. |
| `2026-12-24` | Antigravity AI | Web (`thai-quran-web`) + Cloudflare R2 | Added **IndoPak 15-Line (Majeedi · `mushafId = 6`, 610 pages)** across Mushaf Mode and **IndoPak (`IndoPakNastaleeq`) script** as a 3rd Arabic font style (`Uthmani` / `Tajweed` / `IndoPak`) in Meaning Mode (`SettingsModal.tsx`, `/settings`, `VerseAccordion.tsx`, `quranArabic.ts`). Uploaded 610 slimmed `mushaf/indopak_15_pages/page_*.json` (`9.6 MB`), `quran_indopak.json` (`1.6 MB`), and `indopak-nastaleeq-waqf-lazim-v4.2.1.{woff2,ttf}` to Cloudflare R2 (`thai-quran-assets`) and added them to `.vercelignore` & `scripts/upload-r2-assets.mjs`. Built shared 2-level `MushafEditionPicker` (Madinah 1405H/1422H/1439H+ vs IndoPak 15-Line + unified Tajweed toggle) across `/settings` and `MushafQuickSettingsModal`, removed redundant top-bar audio controls in Mushaf reader so the Settings gear is prominent, added graceful `user_settings.preferred_mushaf_id` sync (`20261224000000_add_preferred_mushaf_id.sql`), generalized `mushafPageMapper.ts` & `mushafStore.ts` from hardcoded `604` to dynamic `getPagesCountForMushaf` (604/610), dropped manual `page_range` for new Mushaf goals (By Juz / By Surah only; legacy `page_range` goals remain mapped), wired dynamic `preferredMushafId` projection across Global Search, Browse, Home, Shortcuts, `useLatestReading`, Bookmarks, Goals, and Meaning→Mushaf links, and crafted standalone `.indopak-*` typography (grouped ayah-end markers, centered narrower justified Pages 1–2, centered short Surah-ending lines, matched `560px` sheet width & `0.5rem` mobile padding). |
