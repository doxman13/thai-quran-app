// lib/providers/settings_provider.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/translation_database.dart';
import '../data/quran_repository.dart';
import '../models/recitation_event.dart';
import '../theme/app_theme.dart';
import '../theme/thai_reading_typography.dart';
import '../shared/translation_constants.dart';
import '../shared/translation_hierarchy.dart';

enum HifzInputMode {
  bluetoothShutter,
  bleSmartRing,
  inAppTally,
}

enum AppThemeModePreference {
  system,
  light,
  dark,
}

enum ReciterCategory {
  murattal,
  learning,
}

class ReciterOption {
  final int id;
  final String name;
  final String nameTh;
  final String style;
  final String everyAyahFolder;
  final ReciterCategory category;
  final String? avatarAsset;

  static const String previewVerseKey = '1:2';

  const ReciterOption({
    required this.id,
    required this.name,
    required this.nameTh,
    required this.style,
    required this.everyAyahFolder,
    required this.category,
    this.avatarAsset,
  });

  String get previewAudioUrl =>
      'https://everyayah.com/data/$everyAyahFolder/001002.mp3';

  String displayName(String languageCode) => languageCode == 'th' ? nameTh : name;
}

const List<ReciterOption> kSupportedReciters = [
  ReciterOption(
    id: 7,
    name: 'Mishary Rashid Alafasy',
    nameTh: 'มิชารี รอชิด อัลอะฟาซี',
    style: 'Murattal (128 kbps)',
    everyAyahFolder: 'Alafasy_128kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/alafasy.webp',
  ),
  ReciterOption(
    id: 159,
    name: 'Maher al-Muaiqly',
    nameTh: 'มาฮิร อัล-มุอัยกิลี',
    style: 'Murattal (128 kbps)',
    everyAyahFolder: 'MaherAlMuaiqly128kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/muaiqly.webp',
  ),
  ReciterOption(
    id: 174,
    name: 'Yasser ad-Dussary',
    nameTh: 'ยาซิร อัด-ดุซะรี',
    style: 'Murattal (128 kbps)',
    everyAyahFolder: 'Yasser_Ad-Dussary_128kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/dussary.webp',
  ),
  ReciterOption(
    id: 13,
    name: 'Saad al-Ghamdi',
    nameTh: 'สะอัด อัลฆอมิดี',
    style: 'Murattal',
    everyAyahFolder: 'Ghamadi_40kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/ghamdi.webp',
  ),
  ReciterOption(
    id: 3,
    name: 'Abdur-Rahman as-Sudais',
    nameTh: 'อับดุรเราะฮ์มาน อัส-สุดัยส์',
    style: 'Murattal (192 kbps)',
    everyAyahFolder: 'Abdurrahmaan_As-Sudais_192kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/sudais.webp',
  ),
  ReciterOption(
    id: 10,
    name: "Sa'ud ash-Shuraym",
    nameTh: 'สะอูด อัช-ชุร็อยม์',
    style: 'Murattal (128 kbps)',
    everyAyahFolder: 'Saood_ash-Shuraym_128kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/shuraym.webp',
  ),
  ReciterOption(
    id: 9,
    name: 'Mohamed Siddiq al-Minshawi (Murattal)',
    nameTh: 'มุฮัมมัด ศิดดีก อัล-มินชาวี (มุร็อตตัล)',
    style: 'Murattal (128 kbps)',
    everyAyahFolder: 'Minshawy_Murattal_128kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/minshawi.webp',
  ),
  ReciterOption(
    id: 2,
    name: 'AbdulBaset AbdulSamad (Murattal)',
    nameTh: 'อับดุลบาซิต อับดุศศอมัด (มุร็อตตัล)',
    style: 'Murattal (192 kbps)',
    everyAyahFolder: 'Abdul_Basit_Murattal_192kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/abdulbaset.webp',
  ),
  ReciterOption(
    id: 4,
    name: 'Abu Bakr Al-Shatri',
    nameTh: 'อบูบักร อัช-ชาตรี',
    style: 'Murattal (128 kbps)',
    everyAyahFolder: 'Abu_Bakr_Ash-Shaatree_128kbps',
    category: ReciterCategory.murattal,
    avatarAsset: 'assets/images/reciters/shatri.webp',
  ),
  ReciterOption(
    id: 6,
    name: 'Mahmoud Khalil Al-Husary',
    nameTh: 'มะฮ์มูด เคาะลีล อัลฮุศอรี',
    style: 'Murattal · Tajweed',
    everyAyahFolder: 'Husary_128kbps',
    category: ReciterCategory.learning,
    avatarAsset: 'assets/images/reciters/husary.webp',
  ),
  ReciterOption(
    id: 201,
    name: 'Dr. Ayman Rushdi Sowaid',
    nameTh: 'ดร.อัยมัน รุชดี สุวัยดฺ',
    style: 'Tajweed (64 kbps)',
    everyAyahFolder: 'Ayman_Sowaid_64kbps',
    category: ReciterCategory.learning,
    avatarAsset: 'assets/images/reciters/ayman-sowaid.webp',
  ),
  ReciterOption(
    id: 161,
    name: 'Khalifah Al Tunaiji',
    nameTh: 'เคาะลีฟะฮ์ อัต-ตุนัยญี',
    style: 'Murattal · Hifz',
    everyAyahFolder: 'khalefa_al_tunaiji_64kbps',
    category: ReciterCategory.learning,
    avatarAsset: 'assets/images/reciters/tunaiji.webp',
  ),
  ReciterOption(
    id: 12,
    name: 'Mahmoud Khalil Al-Husary (Muallim)',
    nameTh: 'มะฮ์มูด เคาะลีล อัลฮุศอรี (มุอัลลิม)',
    style: 'Muallim (128 kbps)',
    everyAyahFolder: 'Husary_Muallim_128kbps',
    category: ReciterCategory.learning,
    avatarAsset: 'assets/images/reciters/husary.webp',
  ),
  ReciterOption(
    id: 168,
    name: 'Mohamed Siddiq al-Minshawi (with Kids)',
    nameTh: 'มุฮัมมัด ศิดดีก อัล-มินชาวี (อ่านนำเด็ก)',
    style: 'Muallim · Kids',
    everyAyahFolder: 'Minshawy_Teacher_128kbps',
    category: ReciterCategory.learning,
    avatarAsset: 'assets/images/reciters/minshawi.webp',
  ),
];

class SettingsProvider extends ChangeNotifier with WidgetsBindingObserver {
  static const quranOnlyMode = 'quran_only';
  static const translationOnlyMode = 'translation_only';
  static const quranTranslationMode = 'quran_translation';
  static const _validDisplayModes = {
    quranOnlyMode,
    translationOnlyMode,
    quranTranslationMode,
  };
  static const String _themeModePreferenceKey = 'themeModePreference';

  AppThemeModePreference _themeModePreference = AppThemeModePreference.system;
  bool _keepAwake = true;
  String _readingDisplayMode = quranTranslationMode;
  double _arabicFontSize = 28.0;
  double _translationFontSize = 16.0;
  String _themeColor = 'teal';
  DateTime _settingsUpdatedAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _languageCode = 'th'; // Default to Thai

  // Setting for Hifz input mode (default: inAppTally)
  static const String _hifzInputModeKey = 'hifz_input_mode';
  HifzInputMode _hifzInputMode = HifzInputMode.inAppTally;

  // Setting for on-device voice recitation tracking
  static const String _voiceRecitationEnabledKey = 'voice_recitation_enabled';
  bool _voiceRecitationEnabled = true;
  bool get voiceRecitationEnabled => _voiceRecitationEnabled;

  static const String _voiceRecitationSensitivityKey = 'voice_recitation_sensitivity';
  RecitationSensitivity _voiceRecitationSensitivity = RecitationSensitivity.balanced;
  RecitationSensitivity get voiceRecitationSensitivity => _voiceRecitationSensitivity;

  static const String _voiceRecitationAdaptiveNoiseKey = 'voice_recitation_adaptive_noise';
  bool _voiceRecitationAdaptiveNoise = true;
  bool get voiceRecitationAdaptiveNoise => true;

  // Dual-slot translation model
  // Built-in ID: 'thai_v3'. Other active IDs should come from downloaded API translations.
  String _primaryTranslationId = 'thai_v3';
  String? _secondaryTranslationId;

  StreamSubscription<AuthState>? _authSubscription;

  AppThemeModePreference get themeModePreference => _themeModePreference;

  ThemeMode get flutterThemeMode {
    switch (_themeModePreference) {
      case AppThemeModePreference.system:
        return ThemeMode.system;
      case AppThemeModePreference.light:
        return ThemeMode.light;
      case AppThemeModePreference.dark:
        return ThemeMode.dark;
    }
  }

  bool get isDarkMode {
    switch (_themeModePreference) {
      case AppThemeModePreference.light:
        return false;
      case AppThemeModePreference.dark:
        return true;
      case AppThemeModePreference.system:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    }
  }
  bool get keepAwake => _keepAwake;
  String get readingDisplayMode => _readingDisplayMode;
  String get readingMode => _readingDisplayMode;
  String get languageCode => _languageCode;
  bool get isThai => _languageCode == 'th';
  bool get showArabicText =>
      _readingDisplayMode == quranOnlyMode ||
      _readingDisplayMode == quranTranslationMode;
  bool get showTranslationText =>
      _readingDisplayMode == translationOnlyMode ||
      _readingDisplayMode == quranTranslationMode;
  bool get alwaysShowArabic => showArabicText;
  bool get alwaysShowTranslation => showTranslationText;
  String _arabicFontFamily = 'UthmanicHafs';
  String get arabicFontFamily => _arabicFontFamily;
  int _preferredMushafId = 2;
  int get preferredMushafId => _preferredMushafId;
  double get arabicFontSize => _arabicFontSize;
  double get translationFontSize => _translationFontSize;
  String _thaiFontFamily = 'Noto Sans Thai';
  String get thaiFontFamily => _thaiFontFamily;
  String get themeColor => _themeColor;
  HifzInputMode get hifzInputMode => _hifzInputMode;
  // Word by word display setting (default off in meaning mode)
  bool _showWordByWord = false;
  bool get showWordByWord => _showWordByWord;
  String _wordByWordLanguage = 'th'; // 'th', 'en', 'ms'
  String get wordByWordLanguage => _wordByWordLanguage;

  // Transliteration line display setting (default off)
  bool _showTransliteration = false;
  bool get showTransliteration => _showTransliteration;

  // Tajweed color rules setting
  bool _showTajweedColors = false;
  bool get showTajweedColors => _showTajweedColors;

  // Footnotes display setting (default: true)
  bool _showFootnotes = true;
  bool get showFootnotes => _showFootnotes;

  // Reciter Voice setting (default: 7 - Mishary Rashid Alafasy)
  static const String _reciterIdKey = 'selected_reciter_id';
  int _reciterId = 7;
  int get reciterId => _reciterId;
  ReciterOption get currentReciter => kSupportedReciters.firstWhere(
    (r) => r.id == _reciterId,
    orElse: () => kSupportedReciters.first,
  );
  String get reciterName => currentReciter.name;
  String get reciterDisplayName => currentReciter.displayName(_languageCode);

  Future<void> setReciterId(int id) async {
    if (_reciterId == id) return;
    _reciterId = id;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_reciterIdKey, id);
      await _markSettingsChanged(prefs);
      await _syncToSupabase();
    } catch (e) {
      debugPrint('Error saving reciterId: $e');
    }
  }

  // Thai translation voice pairing (Umar Aphichat Sujitwansri / เพจ ด้วยรักทีวี).
  // Persisted device-locally in SharedPreferences; not synced to Supabase.
  static const String _playThaiTranslationAudioKey =
      'play_thai_translation_audio';
  bool _playThaiTranslationAudio = false;
  bool get playThaiTranslationAudio => _playThaiTranslationAudio;

  Future<void> setPlayThaiTranslationAudio(bool value) async {
    if (_playThaiTranslationAudio == value) return;
    _playThaiTranslationAudio = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_playThaiTranslationAudioKey, value);
    } catch (e) {
      debugPrint('Error saving playThaiTranslationAudio: $e');
    }
  }

  // New dual-slot getters
  String get primaryTranslationId => _primaryTranslationId;
  String? get secondaryTranslationId => _secondaryTranslationId;

  // Derived boolean getters (computed from slots — backwards compat for verse_card.dart etc.)
  bool get showThaiV3 =>
      _primaryTranslationId == 'thai_v3' ||
      _secondaryTranslationId == 'thai_v3';
  bool get showThaiV2 =>
      _primaryTranslationId == 'thai_v2' ||
      _secondaryTranslationId == 'thai_v2';
  bool get showEnglish =>
      _primaryTranslationId == 'english' ||
      _secondaryTranslationId == 'english';

  /// Effective reading typography code ('th' or 'en') derived from the active primary translation.
  String get effectiveLanguageCode {
    final lang = TranslationHierarchy.getLanguageForTranslationId(
      _primaryTranslationId,
    );
    if (lang == 'thai') return 'th';
    if (lang == 'english' || lang == 'malay') return 'en';
    return _languageCode;
  }

  SettingsProvider() {
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
    _listenToAuthChanges();
  }

  @override
  void didChangePlatformBrightness() {
    if (_themeModePreference == AppThemeModePreference.system) {
      notifyListeners();
    }
  }

  void _listenToAuthChanges() {
    try {
      _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
        data,
      ) async {
        final user = data.session?.user;
        if (user != null) {
          await loadAndApplySyncedSettings(user.id);
        }
      }, onError: (Object error, StackTrace stackTrace) {
        debugPrint('[SettingsProvider] onAuthStateChange error: $error');
      });
    } catch (e) {
      debugPrint('Supabase auth listener not initialized: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _syncToSupabase({String? userIdOverride}) async {
    final SupabaseClient client;
    try {
      client = Supabase.instance.client;
    } catch (_) {
      return;
    }
    final userId = userIdOverride ?? client.auth.currentUser?.id;
    if (userId != null) {
      try {
        final updatedAt =
            _settingsUpdatedAt.isAfter(DateTime.fromMillisecondsSinceEpoch(0))
            ? _settingsUpdatedAt
            : DateTime.now();
        // Derive legacy booleans from slots for backward compat with old Supabase rows
        // Note: is_dark_mode is intentionally omitted — theme mode is strictly device-local.
        final fullPayload = {
          'user_id': userId,
          'theme_color': _themeColor,
          'keep_awake': _keepAwake,
          'reading_display_mode': _readingDisplayMode,
          'always_show_arabic': showArabicText,
          'arabic_font_family': _arabicFontFamily,
          'arabic_font_size': _arabicFontSize,
          'thai_font_family': _thaiFontFamily,
          'thai_font_size': _translationFontSize,
          'translation_font_size': _translationFontSize,
          // Legacy boolean columns kept for web backwards compat
          'show_thai_v3': showThaiV3,
          'show_thai_v2': showThaiV2,
          'show_english': showEnglish,
          // New dual-slot columns
          'primary_translation_id': _primaryTranslationId,
          'secondary_translation_id': _secondaryTranslationId,
          'language_code': _languageCode,
          'show_word_by_word': _showWordByWord,
          'wbw_language': _wordByWordLanguage,
          'show_footnotes': _showFootnotes,
          'show_tajweed_colors': _showTajweedColors,
          'preferred_mushaf_id': _preferredMushafId,
          'reciter_id': _reciterId,
          'updated_at': updatedAt.toUtc().toIso8601String(),
        };

        try {
          await client.from('user_settings').upsert(fullPayload, onConflict: 'user_id');
        } catch (e) {
          debugPrint('Error syncing settings with new columns, retrying fallback: $e');
          final fallbackPayload = Map<String, dynamic>.from(fullPayload)
            ..remove('show_word_by_word')
            ..remove('wbw_language')
            ..remove('show_footnotes')
            ..remove('show_tajweed_colors')
            ..remove('preferred_mushaf_id')
            ..remove('thai_font_family')
            ..remove('reciter_id');
          await client.from('user_settings').upsert(fallbackPayload, onConflict: 'user_id');
        }
      } catch (e) {
        debugPrint('Error syncing settings to Supabase: $e');
        rethrow;
      }
    }
  }

  Future<void> syncWithSupabase(String userId) async {
    await loadAndApplySyncedSettings(userId);
  }

  Future<void> loadAndApplySyncedSettings(String userId) async {
    try {
      final response = await Supabase.instance.client
          .from('user_settings')
          .select('*')
          .eq('user_id', userId)
          .maybeSingle();

      final prefs = await SharedPreferences.getInstance();
      if (response == null) {
        await _syncToSupabase(userIdOverride: userId);
        return;
      }

      final hasLocalDisplayMode = prefs.containsKey('readingDisplayMode');
      final localUpdatedAt =
          DateTime.tryParse(prefs.getString('settingsUpdatedAt') ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final remoteUpdatedAt =
          DateTime.tryParse(response['updated_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);

      if (localUpdatedAt.isAfter(remoteUpdatedAt)) {
        _settingsUpdatedAt = localUpdatedAt;
        await _syncToSupabase();
        return;
      }

      _themeColor = _normalizeThemeColor(
        response['theme_color']?.toString() ?? _themeColor,
      );
      // Note: isDarkMode is strictly device-local — never overwrite from Supabase.
      _keepAwake = response['keep_awake'] ?? true;
      final remoteDisplayMode = response['reading_display_mode']?.toString();
      _readingDisplayMode =
          remoteDisplayMode != null && remoteDisplayMode.isNotEmpty
          ? _normalizeReadingDisplayMode(remoteDisplayMode)
          : hasLocalDisplayMode
          ? _readingDisplayMode
          : _modeFromLegacyFlags(
              showArabic: response['always_show_arabic'] == true,
              showTranslation: _readingDisplayMode != quranOnlyMode,
            );
      // Note: Mobile font sizes are kept Device-Local in SharedPreferences to prevent conflict with desktop screen sizes.
      _languageCode = response['language_code']?.toString() == 'en'
          ? 'en'
          : 'th';

      // Prefer new dual-slot columns; fall back to legacy booleans for old rows
      final rawPrimary = response['primary_translation_id']?.toString();
      if (rawPrimary != null && rawPrimary.isNotEmpty) {
        _primaryTranslationId = rawPrimary;
        _secondaryTranslationId = response['secondary_translation_id']
            ?.toString();
      } else {
        // Migrate from legacy boolean columns
        final v3 = response['show_thai_v3'] == true;
        final v2 = response['show_thai_v2'] == true;
        final en = response['show_english'] == true;
        final ids = _deriveSlotIds(v3: v3, v2: v2, en: en);
        _primaryTranslationId = ids.$1;
        _secondaryTranslationId = ids.$2;
      }
      final sanitizedIds = await _sanitizeTranslationSlots(
        primary: _primaryTranslationId,
        secondary: _secondaryTranslationId,
      );
      _primaryTranslationId = sanitizedIds.$1;
      _secondaryTranslationId = sanitizedIds.$2;
      _syncGlobalState();

      // Save to local SharedPreferences (excluding device-local isDarkMode)
      _arabicFontFamily = _normalizeArabicFontFamily(
        response['arabic_font_family']?.toString() ??
            prefs.getString('arabicFontFamily'),
      );
      if (response['thai_font_family'] != null) {
        _thaiFontFamily = normalizeThaiReadingFont(
          response['thai_font_family']?.toString(),
        );
        await prefs.setString('thaiFontFamily', _thaiFontFamily);
      }
      if (response['preferred_mushaf_id'] != null) {
        _preferredMushafId = _normalizePreferredMushafId(
          int.tryParse(response['preferred_mushaf_id'].toString()),
        );
        await prefs.setInt('preferredMushafId', _preferredMushafId);
      }
      await prefs.setString('themeColor', _themeColor);
      await prefs.setBool('keepAwake', _keepAwake);
      await prefs.setString('readingDisplayMode', _readingDisplayMode);
      await prefs.setBool('alwaysShowArabic', showArabicText);
      await prefs.setBool('alwaysShowTranslation', showTranslationText);
      await prefs.setString('arabicFontFamily', _arabicFontFamily);
      await prefs.setDouble('arabicFontSize', _arabicFontSize);
      await prefs.setDouble('translationFontSize', _translationFontSize);
      await prefs.setString('languageCode', _languageCode);
      await prefs.setString('primaryTranslationId', _primaryTranslationId);
      _settingsUpdatedAt = remoteUpdatedAt;
      await prefs.setString(
        'settingsUpdatedAt',
        remoteUpdatedAt.toUtc().toIso8601String(),
      );
      if (_secondaryTranslationId != null) {
        await prefs.setString(
          'secondaryTranslationId',
          _secondaryTranslationId!,
        );
      } else {
        await prefs.remove('secondaryTranslationId');
      }

      if (response['show_word_by_word'] != null) {
        _showWordByWord = response['show_word_by_word'] == true;
        await prefs.setBool('showWordByWord', _showWordByWord);
      }
      if (response['wbw_language'] != null) {
        _wordByWordLanguage = response['wbw_language'].toString();
        await prefs.setString('wordByWordLanguage', _wordByWordLanguage);
      }
      if (response['show_footnotes'] != null) {
        _showFootnotes = response['show_footnotes'] == true;
        await prefs.setBool('showFootnotes', _showFootnotes);
      }
      if (response['show_tajweed_colors'] != null) {
        _showTajweedColors = response['show_tajweed_colors'] == true;
        await prefs.setBool('showTajweedColors', _showTajweedColors);
      }
      if (response['reciter_id'] != null) {
        _reciterId = int.tryParse(response['reciter_id'].toString()) ?? _reciterId;
        await prefs.setInt(_reciterIdKey, _reciterId);
      }

      // Load Hifz input mode
      final savedHifzMode = prefs.getString(_hifzInputModeKey);
      if (savedHifzMode == HifzInputMode.bleSmartRing.toString()) {
        _hifzInputMode = HifzInputMode.bleSmartRing;
      } else if (savedHifzMode == HifzInputMode.bluetoothShutter.toString()) {
        _hifzInputMode = HifzInputMode.bluetoothShutter;
      } else {
        _hifzInputMode = HifzInputMode.inAppTally;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading/applying user settings: $e');
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _languageCode = prefs.getString('languageCode') ?? 'th';
    if (prefs.containsKey(_themeModePreferenceKey)) {
      final savedThemePref = prefs.getString(_themeModePreferenceKey);
      _themeModePreference = AppThemeModePreference.values.firstWhere(
        (e) => e.name == savedThemePref,
        orElse: () => AppThemeModePreference.system,
      );
    } else if (prefs.containsKey('isDarkMode')) {
      final legacyDark = prefs.getBool('isDarkMode') ?? false;
      _themeModePreference = legacyDark
          ? AppThemeModePreference.dark
          : AppThemeModePreference.light;
    } else {
      _themeModePreference = AppThemeModePreference.system;
    }
    _keepAwake = prefs.getBool('keepAwake') ?? true;
    _showWordByWord = prefs.getBool('showWordByWord') ?? false;
    _wordByWordLanguage = prefs.getString('wordByWordLanguage') ?? 'th';
    _showTransliteration = prefs.getBool('showTransliteration') ?? false;
    _showFootnotes = prefs.getBool('showFootnotes') ?? true;
    _showTajweedColors = prefs.getBool('showTajweedColors') ?? false;
    _thaiFontFamily = normalizeThaiReadingFont(
      prefs.getString('thaiFontFamily'),
    );
    _arabicFontFamily = _normalizeArabicFontFamily(
      prefs.getString('arabicFontFamily'),
    );
    _preferredMushafId = _normalizePreferredMushafId(
      prefs.getInt('preferredMushafId'),
    );
    _voiceRecitationEnabled = prefs.getBool(_voiceRecitationEnabledKey) ?? true;
    _voiceRecitationAdaptiveNoise = true;
    final savedSensitivity = prefs.getString(_voiceRecitationSensitivityKey);
    if (savedSensitivity != null) {
      _voiceRecitationSensitivity = RecitationSensitivity.values.firstWhere(
        (e) => e.name == savedSensitivity,
        orElse: () => RecitationSensitivity.balanced,
      );
    }

    final savedHifzMode = prefs.getString(_hifzInputModeKey);
    if (savedHifzMode == HifzInputMode.bleSmartRing.toString()) {
      _hifzInputMode = HifzInputMode.bleSmartRing;
    } else if (savedHifzMode == HifzInputMode.bluetoothShutter.toString()) {
      _hifzInputMode = HifzInputMode.bluetoothShutter;
    } else {
      _hifzInputMode = HifzInputMode.inAppTally;
    }
    final storedDisplayMode = prefs.getString('readingDisplayMode');
    if (storedDisplayMode != null && storedDisplayMode.isNotEmpty) {
      _readingDisplayMode = _normalizeReadingDisplayMode(storedDisplayMode);
    } else {
      final hasLegacyArabic = prefs.containsKey('alwaysShowArabic');
      final hasLegacyTranslation = prefs.containsKey('alwaysShowTranslation');
      _readingDisplayMode = hasLegacyArabic || hasLegacyTranslation
          ? _modeFromLegacyFlags(
              showArabic: prefs.getBool('alwaysShowArabic') ?? true,
              showTranslation: prefs.getBool('alwaysShowTranslation') ?? true,
            )
          : quranTranslationMode;
      await prefs.setString('readingDisplayMode', _readingDisplayMode);
    }
    _arabicFontSize = prefs.getDouble('arabicFontSize') ?? 28.0;
    _translationFontSize = prefs.getDouble('translationFontSize') ?? 16.0;
    _themeColor = _normalizeThemeColor(prefs.getString('themeColor') ?? 'teal');
    _reciterId = prefs.getInt(_reciterIdKey) ?? 7;
    _playThaiTranslationAudio =
        prefs.getBool(_playThaiTranslationAudioKey) ?? false;
    _settingsUpdatedAt =
        DateTime.tryParse(prefs.getString('settingsUpdatedAt') ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);

    // Load dual-slot translation state — migrate from legacy booleans if absent
    final storedPrimary = prefs.getString('primaryTranslationId');
    if (storedPrimary != null && storedPrimary.isNotEmpty) {
      _primaryTranslationId = storedPrimary;
      _secondaryTranslationId = prefs.getString('secondaryTranslationId');
      final sanitizedIds = await _sanitizeTranslationSlots(
        primary: _primaryTranslationId,
        secondary: _secondaryTranslationId,
      );
      _primaryTranslationId = sanitizedIds.$1;
      _secondaryTranslationId = sanitizedIds.$2;
      await prefs.setString('primaryTranslationId', _primaryTranslationId);
      if (_secondaryTranslationId != null) {
        await prefs.setString(
          'secondaryTranslationId',
          _secondaryTranslationId!,
        );
      } else {
        await prefs.remove('secondaryTranslationId');
      }
    } else {
      // First-run locale detection with migration from old boolean prefs
      final bool hasShowThaiV3 = prefs.containsKey('showThaiV3');
      bool v3, v2, en;
      if (!hasShowThaiV3) {
        v3 = true;
        v2 = false;
        en = false;
      } else {
        v3 = prefs.getBool('showThaiV3') ?? true;
        v2 = prefs.getBool('showThaiV2') ?? false;
        en = prefs.getBool('showEnglish') ?? false;
      }
      final ids = _deriveSlotIds(v3: v3, v2: v2, en: en);
      _primaryTranslationId = ids.$1;
      _secondaryTranslationId = ids.$2;
      // Persist migrated values
      await prefs.setString('primaryTranslationId', _primaryTranslationId);
      if (_secondaryTranslationId != null) {
        await prefs.setString(
          'secondaryTranslationId',
          _secondaryTranslationId!,
        );
      }
    }
    _syncGlobalState();
    notifyListeners();
  }

  /// Derive dual-slot IDs from legacy boolean flags.
  /// Priority: thai_v3 only. Thai 2 and English should come from API downloads.
  (String, String?) _deriveSlotIds({
    required bool v3,
    required bool v2,
    required bool en,
  }) {
    final enabled = [if (v3 || v2 || en) 'thai_v3'];
    if (enabled.isEmpty) return ('thai_v3', null);
    return (enabled[0], enabled.length > 1 ? enabled[1] : null);
  }

  String _normalizeReadingDisplayMode(String value) {
    return _validDisplayModes.contains(value) ? value : quranTranslationMode;
  }

  bool _isBundledTranslationId(String id) {
    return TranslationConstants.isBuiltIn(id) || id == 'thai_v2' || id == 'english';
  }

  Future<bool> _isTranslationAvailableOnDevice(String? id) async {
    if (id == null || id.isEmpty) return false;
    if (_isBundledTranslationId(id)) return true;
    final customId = int.tryParse(id);
    if (customId == null) return false;
    return TranslationDatabase.instance.isDownloaded(customId);
  }

  Future<(String, String?)> _sanitizeTranslationSlots({
    required String primary,
    required String? secondary,
  }) async {
    final primaryAvailable = await _isTranslationAvailableOnDevice(primary);
    final secondaryAvailable = await _isTranslationAvailableOnDevice(secondary);

    String resolvedPrimary = primaryAvailable ? primary : 'thai_v3';
    String? resolvedSecondary =
        secondaryAvailable && secondary != resolvedPrimary ? secondary : null;

    if (!primaryAvailable && secondaryAvailable && secondary != null) {
      resolvedPrimary = secondary;
      resolvedSecondary = null;
    }

    if (resolvedPrimary.isEmpty) {
      resolvedPrimary = 'thai_v3';
    }

    return (resolvedPrimary, resolvedSecondary);
  }

  String _modeFromLegacyFlags({
    required bool showArabic,
    required bool showTranslation,
  }) {
    if (showArabic && !showTranslation) return quranOnlyMode;
    if (!showArabic && showTranslation) return translationOnlyMode;
    if (showArabic && showTranslation) return quranTranslationMode;
    return quranTranslationMode;
  }

  void _syncGlobalState() {
    // Surah names are UI chrome, so they follow the app language, not the
    // language of the active primary translation.
    QuranRepository.globalIsThaiName = _languageCode == 'th';
  }

  Future<void> _markSettingsChanged(SharedPreferences prefs) async {
    _settingsUpdatedAt = DateTime.now().toUtc();
    await prefs.setString(
      'settingsUpdatedAt',
      _settingsUpdatedAt.toUtc().toIso8601String(),
    );
  }

  Future<void> setThemeModePreference(AppThemeModePreference pref) async {
    _themeModePreference = pref;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModePreferenceKey, pref.name);
    if (pref != AppThemeModePreference.system) {
      await prefs.setBool('isDarkMode', pref == AppThemeModePreference.dark);
    }
    // Device-local setting: do not sync theme mode to Supabase
  }

  void toggleDarkMode(bool value) {
    setThemeModePreference(
      value ? AppThemeModePreference.dark : AppThemeModePreference.light,
    );
  }

  void toggleKeepAwake(bool value) async {
    _keepAwake = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('keepAwake', value);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  void toggleShowWordByWord(bool value) async {
    _showWordByWord = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showWordByWord', value);
    await _markSettingsChanged(prefs);
  }

  Future<void> setShowTransliteration(bool value) async {
    if (_showTransliteration == value) return;
    _showTransliteration = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showTransliteration', value);
    await _markSettingsChanged(prefs);
  }

  void setWordByWordLanguage(String lang) async {
    if (_wordByWordLanguage == lang) return;
    _wordByWordLanguage = lang;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wordByWordLanguage', lang);
    await _markSettingsChanged(prefs);
  }

  void toggleAlwaysShowArabic(bool value) async {
    setReadingDisplayMode(
      value
          ? (showTranslationText ? quranTranslationMode : quranOnlyMode)
          : translationOnlyMode,
    );
  }

  void toggleAlwaysShowTranslation(bool value) async {
    setReadingDisplayMode(
      value
          ? (showArabicText ? quranTranslationMode : translationOnlyMode)
          : quranOnlyMode,
    );
  }

  static const Set<int> _validPreferredMushafIds = {1, 2, 6, 19, 21};

  String _normalizeArabicFontFamily(String? value) =>
      value == 'IndoPak' ? 'IndoPak' : 'UthmanicHafs';

  int _normalizePreferredMushafId(int? id) =>
      id != null && _validPreferredMushafIds.contains(id) ? id : 2;

  Future<void> setArabicFontFamily(String family) async {
    final normalized = _normalizeArabicFontFamily(family);
    if (_arabicFontFamily == normalized) return;
    _arabicFontFamily = normalized;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('arabicFontFamily', normalized);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  Future<void> setArabicScriptStyle({
    required String fontFamily,
    required bool tajweedColors,
  }) async {
    final normalizedFont = _normalizeArabicFontFamily(fontFamily);
    final normalizedTajweed =
        normalizedFont == 'IndoPak' ? false : tajweedColors;
    if (_arabicFontFamily == normalizedFont &&
        _showTajweedColors == normalizedTajweed) {
      return;
    }
    _arabicFontFamily = normalizedFont;
    _showTajweedColors = normalizedTajweed;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('arabicFontFamily', normalizedFont);
    await prefs.setBool('showTajweedColors', normalizedTajweed);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  Future<void> setPreferredMushafId(int mushafId) async {
    final normalized = _normalizePreferredMushafId(mushafId);
    if (_preferredMushafId == normalized) return;
    _preferredMushafId = normalized;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('preferredMushafId', normalized);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  void setReadingDisplayMode(String value) async {
    final normalized = _normalizeReadingDisplayMode(value);
    if (_readingDisplayMode == normalized) return;
    _readingDisplayMode = normalized;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('readingDisplayMode', normalized);
    await prefs.setBool('alwaysShowArabic', showArabicText);
    await prefs.setBool('alwaysShowTranslation', showTranslationText);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  void setArabicFontSize(double value) async {
    final rounded = value.roundToDouble();
    _arabicFontSize = rounded;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('arabicFontSize', rounded);
    // Device-local setting: keep in SharedPreferences, do not override desktop web font size
  }

  void setTranslationFontSize(double value) async {
    final rounded = value.roundToDouble();
    _translationFontSize = rounded;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('translationFontSize', rounded);
    // Device-local setting: keep in SharedPreferences, do not override desktop web font size
  }

  void setThemeColor(String value) async {
    _themeColor = _normalizeThemeColor(value);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeColor', _themeColor);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  void setLanguageCode(String value) async {
    if (value != 'th' && value != 'en') return;
    _languageCode = value;
    _syncGlobalState();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('languageCode', _languageCode);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  void setShowFootnotes(bool value) async {
    if (_showFootnotes == value) return;
    _showFootnotes = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showFootnotes', value);
    await _markSettingsChanged(prefs);
  }

  Future<void> setShowTajweedColors(bool value) async {
    if (_showTajweedColors == value) return;
    _showTajweedColors = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showTajweedColors', value);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  Future<void> setThaiFontFamily(String value) async {
    final normalized = normalizeThaiReadingFont(value);
    if (_thaiFontFamily == normalized) return;
    _thaiFontFamily = normalized;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('thaiFontFamily', normalized);
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  /// Restores all typography, display mode, word-by-word, footnotes, keepAwake,
  /// and translation slots to default values (matching Web's handleResetDefaults).
  Future<void> resetToDefaults() async {
    _arabicFontFamily = 'UthmanicHafs';
    _preferredMushafId = 2;
    _arabicFontSize = 28.0;
    _translationFontSize = 18.0;
    _thaiFontFamily = 'Noto Sans Thai';
    _readingDisplayMode = quranTranslationMode;
    _showWordByWord = false;
    _wordByWordLanguage = 'th';
    _showTransliteration = false;
    _showTajweedColors = false;
    _showFootnotes = true;
    _keepAwake = true;
    _primaryTranslationId = 'thai_v3';
    _secondaryTranslationId = null;
    _languageCode = 'th';
    _hifzInputMode = HifzInputMode.inAppTally;
    _voiceRecitationEnabled = true;
    _voiceRecitationAdaptiveNoise = true;
    _voiceRecitationSensitivity = RecitationSensitivity.balanced;

    _syncGlobalState();
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('arabicFontFamily', _arabicFontFamily);
    await prefs.setInt('preferredMushafId', _preferredMushafId);
    await prefs.setDouble('arabicFontSize', _arabicFontSize);
    await prefs.setDouble('translationFontSize', _translationFontSize);
    await prefs.setString('thaiFontFamily', _thaiFontFamily);
    await prefs.setString('readingDisplayMode', _readingDisplayMode);
    await prefs.setBool('alwaysShowArabic', showArabicText);
    await prefs.setBool('alwaysShowTranslation', showTranslationText);
    await prefs.setBool('showWordByWord', _showWordByWord);
    await prefs.setString('wordByWordLanguage', _wordByWordLanguage);
    await prefs.setBool('showTransliteration', _showTransliteration);
    await prefs.setBool('showTajweedColors', _showTajweedColors);
    await prefs.setBool('showFootnotes', _showFootnotes);
    await prefs.setBool('keepAwake', _keepAwake);
    await prefs.setString('primaryTranslationId', _primaryTranslationId);
    await prefs.remove('secondaryTranslationId');
    await prefs.setString('languageCode', _languageCode);
    await prefs.setString(_hifzInputModeKey, _hifzInputMode.toString());
    await prefs.setBool(_voiceRecitationEnabledKey, _voiceRecitationEnabled);
    await prefs.setBool(
      _voiceRecitationAdaptiveNoiseKey,
      _voiceRecitationAdaptiveNoise,
    );
    await prefs.setString(
      _voiceRecitationSensitivityKey,
      _voiceRecitationSensitivity.name,
    );
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  /// Core dual-slot mutation with Auto-Eviction collision logic.
  ///
  /// [slot] must be `'primary'` or `'secondary'`.
  /// [id] must be `'thai_v3'`, a downloaded API translation ID, or `null` (secondary only).
  ///
  /// Rules:
  /// - `primary` cannot be null.
  /// - If new primary == current secondary → secondary is evicted to null.
  /// - If new secondary == current primary → silently rejected (no-op).
  void updateTranslationSlot(String slot, String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (slot == 'primary') {
      if (id == null) return; // primary must always have a value
      final newSecondary = _secondaryTranslationId == id
          ? null
          : _secondaryTranslationId;
      _primaryTranslationId = id;
      _secondaryTranslationId = newSecondary;
    } else {
      if (id == _primaryTranslationId) return; // collision — reject
      _secondaryTranslationId = id;
    }
    _syncGlobalState();
    notifyListeners();
    await prefs.setString('primaryTranslationId', _primaryTranslationId);
    if (_secondaryTranslationId != null) {
      await prefs.setString('secondaryTranslationId', _secondaryTranslationId!);
    } else {
      await prefs.remove('secondaryTranslationId');
    }
    await _markSettingsChanged(prefs);
    await _syncToSupabase();
  }

  Future<void> setHifzInputMode(HifzInputMode mode) async {
    if (_hifzInputMode == mode) return;

    _hifzInputMode = mode;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hifzInputModeKey, mode.toString());
  }

  Future<void> setVoiceRecitationEnabled(bool enabled) async {
    if (_voiceRecitationEnabled == enabled) return;
    _voiceRecitationEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_voiceRecitationEnabledKey, enabled);
    await _markSettingsChanged(prefs);
  }

  Future<void> setVoiceRecitationSensitivity(RecitationSensitivity sensitivity) async {
    if (_voiceRecitationSensitivity == sensitivity) return;
    _voiceRecitationSensitivity = sensitivity;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_voiceRecitationSensitivityKey, sensitivity.name);
    await _markSettingsChanged(prefs);
  }

  Future<void> setVoiceRecitationAdaptiveNoise(bool enabled) async {
    _voiceRecitationAdaptiveNoise = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_voiceRecitationAdaptiveNoiseKey, true);
    await _markSettingsChanged(prefs);
  }

  // Legacy adaptor setters — delegate to updateTranslationSlot for backwards compat
  void setShowThaiV3(bool value) {
    if (value) {
      updateTranslationSlot('primary', 'thai_v3');
    } else if (_primaryTranslationId == 'thai_v3') {
      final fallback = _secondaryTranslationId ?? 'thai_v3';
      updateTranslationSlot('primary', fallback);
    } else {
      updateTranslationSlot('secondary', null);
    }
  }

  void setShowThaiV2(bool value) {
    if (_primaryTranslationId == 'thai_v2') {
      updateTranslationSlot('primary', _secondaryTranslationId ?? 'thai_v3');
    }
    if (_secondaryTranslationId == 'thai_v2') {
      updateTranslationSlot('secondary', null);
    }
  }

  void setShowEnglish(bool value) {
    if (_primaryTranslationId == 'english') {
      updateTranslationSlot('primary', _secondaryTranslationId ?? 'thai_v3');
    }
    if (_secondaryTranslationId == 'english') {
      updateTranslationSlot('secondary', null);
    }
  }

  // Helper method to get theme colors
  MaterialColor getThemeSwatch() {
    return const MaterialColor(0xFF0E5A4A, <int, Color>{
      50: Color(0xFFEAF2EE),
      100: Color(0xFFD0E2DA),
      200: Color(0xFFB7D4C7),
      300: Color(0xFF8EBBA8),
      400: Color(0xFF6BA68E),
      500: Color(0xFF0E5A4A),
      600: Color(0xFF0C5042),
      700: Color(0xFF0A4437),
      800: Color(0xFF08392E),
      900: Color(0xFF05271F),
    });
  }

  AppThemeColors getAppColors() {
    return AppTheme.colors(isDark: isDarkMode, palette: 'teal');
  }

  Color getPrimaryColor() {
    return getAppColors().primary;
  }

  Color getHighlightColor() {
    return getAppColors().accent;
  }

  String _normalizeThemeColor(String value) {
    return 'teal';
  }
}
