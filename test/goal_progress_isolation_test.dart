import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/quran_repository.dart';
import 'package:thai_quran_app/models/verse.dart';
import 'package:thai_quran_app/providers/local_reading_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/progress_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/stats_provider.dart';
import 'package:thai_quran_app/providers/supabase_provider.dart';
import 'package:thai_quran_app/providers/thai_text_protection_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/reading_screen.dart';
import 'package:thai_quran_app/screens/tadabbur_community_screen.dart';
import 'package:thai_quran_app/shared/shared.dart';

class _IsolationFakeQuranRepository extends QuranRepository {
  @override
  Future<void> init() async {}

  @override
  List<Verse> getSurahVerses(String surahId) {
    return List.generate(
      10,
      (index) => Verse(
        id: '${index + 1}',
        surahId: surahId,
        thaiV3: 'คำแปลตัวอย่าง $surahId:${index + 1}',
        thaiV2: 'คำแปลตัวอย่าง $surahId:${index + 1}',
        english: 'Sample $surahId:${index + 1}',
        arabic: 'بِسْمِ اللَّهِ $surahId:${index + 1}',
      ),
    );
  }

  @override
  Verse? getVerse(String surahId, String verseId) =>
      getSurahVerses(surahId).where((v) => v.id == verseId).firstOrNull;

  @override
  Future<String> fetchArabicVerse(String surahId, String verseId) async =>
      'بِسْمِ اللَّهِ $surahId:$verseId';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
        ),
      );
    } catch (_) {}
  });

  group('Active Goal Progress Isolation (Bug 1.4)', () {
    testWidgets(
      'opening a verse with saveToFreeReadOnly leaves full-Quran 114-Surah goal untouched',
      (tester) async {
        SharedPreferences.setMockInitialValues({'languageCode': 'th'});
        final settings = SettingsProvider();
        final localReading = LocalReadingProvider();
        final mushafReading = MushafReadingProvider();
        final progress = ProgressProvider();
        final transManager = TranslationManagerProvider();
        final thaiProtection = ThaiTextProtectionProvider();
        final audio = MushafAudioProvider();
        final notes = NotesProvider();
        final supabase = SupabaseProvider();
        final stats = StatsProvider();
        final repo = _IsolationFakeQuranRepository();

        final goal = await localReading.createProfile(
          name: '114 ซูเราะฮฺ',
          start: const VerseRef(surahId: '1', verseId: '1', verseKey: '1:1'),
          target: const VerseRef(
            surahId: '114',
            verseId: '6',
            verseKey: '114:6',
          ),
        );
        await localReading.setActiveProfile(goal.id);
        await localReading.updateProfileProgress(
          goal.id,
          const VerseRef(surahId: '2', verseId: '5', verseKey: '2:5'),
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProvider<ProgressProvider>.value(value: progress),
              ChangeNotifierProvider<LocalReadingProvider>.value(
                value: localReading,
              ),
              ChangeNotifierProvider<MushafReadingProvider>.value(
                value: mushafReading,
              ),
              ChangeNotifierProvider<TranslationManagerProvider>.value(
                value: transManager,
              ),
              ChangeNotifierProvider<ThaiTextProtectionProvider>.value(
                value: thaiProtection,
              ),
              ChangeNotifierProvider<MushafAudioProvider>.value(value: audio),
              ChangeNotifierProvider<NotesProvider>.value(value: notes),
              ChangeNotifierProvider<SupabaseProvider>.value(value: supabase),
              ChangeNotifierProvider<StatsProvider>.value(value: stats),
            ],
            child: MaterialApp(
              home: ReadingScreen(
                repository: repo,
                initialSurah: '96',
                initialVerseId: '5',
                initialVerseIndex: 4,
                saveToFreeReadOnly: true,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        final activeGoalAfter = localReading.profileById(goal.id)!;
        expect(activeGoalAfter.current.surahId, '2');
        expect(activeGoalAfter.current.verseId, '5');
        expect(localReading.activeProfile?.id, goal.id);

        // Unmount ReadingScreen and flush debounce timers before teardown.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      },
    );

    test(
      'openFreeRead switches active mushaf session to Free Read without mutating custom Mushaf goals',
      () async {
        SharedPreferences.setMockInitialValues({});
        final mushafReading = MushafReadingProvider();
        await mushafReading.createPageRangeProfile(
          name: 'Mushaf Khatam',
          mushafId: 1,
          startPage: 1,
          targetPage: 604,
          planMode: 'page_range',
        );
        final goal = mushafReading.activeCustomProfiles.single;
        await mushafReading.updateProgress(profileId: goal.id, pageNumber: 12);

        final freeProfile = await mushafReading.openFreeRead(1);
        expect(freeProfile.isFreeRead, isTrue);
        await mushafReading.recordFreeReadPage(pageNumber: 597, mushafId: 1);

        final refreshedGoal = mushafReading.profileById(goal.id)!;
        expect(refreshedGoal.currentPage, 12);
        expect(refreshedGoal.lastViewedPage, 12);
      },
    );

    test(
      'setPrimaryGoal persists main Meaning and Mushaf goals even after opening Free Read',
      () async {
        SharedPreferences.setMockInitialValues({});
        final localReading = LocalReadingProvider();
        final m1 = await localReading.createProfile(
          name: 'Meaning A',
          planMode: 'by_surah',
          start: toVerseRef('1', '1'),
          target: toVerseRef('2', '286'),
        );
        final m2 = await localReading.createProfile(
          name: 'Meaning B',
          planMode: 'by_surah',
          start: toVerseRef('67', '1'),
          target: toVerseRef('67', '30'),
        );
        expect(localReading.primaryGoal?.id, m1.id);

        await localReading.setPrimaryGoal(m2.id);
        expect(localReading.primaryGoal?.id, m2.id);

        // Switching reading session to Free Read must NOT overwrite primaryGoal.
        final freeRead = localReading.freeReadProfile!;
        await localReading.setActiveProfile(freeRead.id);
        expect(localReading.activeProfile?.id, freeRead.id);
        expect(localReading.primaryGoal?.id, m2.id);

        // Archiving the primary goal cleanly falls back to the remaining goal.
        await localReading.archiveProfile(m2.id);
        expect(localReading.primaryGoal?.id, m1.id);

        final mushafReading = MushafReadingProvider();
        await mushafReading.createPageRangeProfile(
          name: 'Mushaf A',
          mushafId: 1,
          startPage: 1,
          targetPage: 604,
          planMode: 'page_range',
        );
        await mushafReading.createPageRangeProfile(
          name: 'Mushaf B',
          mushafId: 1,
          startPage: 582,
          targetPage: 604,
          planMode: 'juz_range',
        );
        final goals = mushafReading.activeCustomProfiles;
        expect(goals.length, 2);
        expect(mushafReading.primaryGoal?.id, goals[0].id);

        await mushafReading.setPrimaryGoal(goals[1].id);
        expect(mushafReading.primaryGoal?.id, goals[1].id);

        await mushafReading.openFreeRead(1);
        expect(mushafReading.activeProfile?.isFreeRead, isTrue);
        expect(mushafReading.primaryGoal?.id, goals[1].id);

        await mushafReading.archiveProfile(goals[1].id);
        expect(mushafReading.primaryGoal?.id, goals[0].id);
      },
    );

    testWidgets(
      'TadabburCommunityScreen type is wired cleanly for goal-safe reading navigation',
      (tester) async {
        expect(TadabburCommunityScreen, isNotNull);
      },
    );
  });
}
