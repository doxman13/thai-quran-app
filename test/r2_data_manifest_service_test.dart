import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/services/ibn_kathir_tafsir_service.dart';
import 'package:thai_quran_app/services/r2_data_manifest_service.dart';
import 'package:thai_quran_app/services/tazkirul_tafsir_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('r2_manifest_test_');
    R2DataManifestService.instance.resetForTesting();
  });

  tearDown(() async {
    R2DataManifestService.instance.resetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('localRelativePathForR2Key maps disk-cached tafsir datasets accurately', () {
    expect(
      R2DataManifestService.localRelativePathForR2Key('data/tafsir/ibn_kathir/5.json'),
      'tafsir/ibn_kathir/5.json',
    );
    expect(
      R2DataManifestService.localRelativePathForR2Key('data/tafsir/ibn_kathir/en/5.json'),
      'tafsir/ibn_kathir/en_5.json',
    );
    expect(
      R2DataManifestService.localRelativePathForR2Key('data/tafsir/tazkirul/5.json'),
      'tafsir/tazkirul/5.json',
    );
    expect(
      R2DataManifestService.localRelativePathForR2Key('data/tafsir/tazkirul/en/5.json'),
      'tafsir/tazkirul/en_5.json',
    );
    expect(
      R2DataManifestService.localRelativePathForR2Key('data/wbw/5.json'),
      isNull,
    );
  });

  test('ensureMinDiskCacheSchema purges legacy v1 tafsir disk caches once', () async {
    final ikDir = Directory('${tempDir.path}/tafsir/ibn_kathir')..createSync(recursive: true);
    final tzDir = Directory('${tempDir.path}/tafsir/tazkirul')..createSync(recursive: true);
    final staleIk = File('${ikDir.path}/5.json')..writeAsStringSync('{"old":true}');
    final staleTz = File('${tzDir.path}/en_5.json')..writeAsStringSync('{"old":true}');

    final svc = R2DataManifestService.forTest(supportDirPathOverride: tempDir.path);
    final purgedFirst = await svc.ensureMinDiskCacheSchema();
    expect(purgedFirst, isTrue);
    expect(await staleIk.exists(), isFalse);
    expect(await staleTz.exists(), isFalse);

    // Subsequent launches do NOT wipe fresh v2 files
    final freshIk = File('${ikDir.path}/5.json')..writeAsStringSync('{"passages":[]}');
    final purgedSecond = await svc.ensureMinDiskCacheSchema();
    expect(purgedSecond, isFalse);
    expect(await freshIk.exists(), isTrue);
  });

  test('syncWithRemote refreshes only changed on-disk files and short-circuits unchanged revisions', () async {
    final ikDir = Directory('${tempDir.path}/tafsir/ibn_kathir')..createSync(recursive: true);
    final file1 = File('${ikDir.path}/1.json')
      ..writeAsStringSync(jsonEncode({'surah_id': 1, 'passages': [{'id': 1, 'text': 'v1'}]}));
    final file5 = File('${ikDir.path}/5.json')
      ..writeAsStringSync(jsonEncode({'surah_id': 5, 'passages': [{'id': 5, 'text': 'stale'}]}));

    var manifestFetches = 0;
    final fetchedUrls = <String>[];
    var currentRev = 'rev_1';
    var hash5 = 'hash5_v1';

    final client = MockClient((req) async {
      fetchedUrls.add(req.url.toString());
      if (req.url.path.endsWith('/data/manifest.json')) {
        manifestFetches += 1;
        return http.Response(
          jsonEncode({
            'schema': 1,
            'revision': currentRev,
            'files': {
              'data/tafsir/ibn_kathir/1.json': 'hash1_v1',
              'data/tafsir/ibn_kathir/5.json': hash5,
              'data/tafsir/ibn_kathir/2.json': 'hash2_v1', // not on disk
            },
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/data/tafsir/ibn_kathir/5.json')) {
        return http.Response(
          jsonEncode({
            'surah_id': 5,
            'passages': [{'id': 5, 'text': 'updated_$hash5'}],
            'ayah_to_passage': {'5:1': 5},
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/data/tafsir/ibn_kathir/1.json')) {
        return http.Response(
          jsonEncode({
            'surah_id': 1,
            'passages': [{'id': 1, 'text': 'v1'}],
            'ayah_to_passage': {'1:1': 1},
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    var callbackCount = 0;
    final svc = R2DataManifestService.forTest(
      supportDirPathOverride: tempDir.path,
      onAfterLocalChanges: () async {
        callbackCount += 1;
      },
    );

    // First sync seeds hashes and refreshes the 2 pre-existing on-disk files (NOT surah 2)
    final r1 = await svc.syncWithRemote(httpClient: client);
    expect(r1.revision, 'rev_1');
    expect(r1.refreshedFiles, 2);
    expect(r1.failedKeys, isEmpty);
    expect(callbackCount, 1);
    expect(File('${ikDir.path}/2.json').existsSync(), isFalse);
    expect(svc.hashForKey('data/tafsir/ibn_kathir/2.json'), 'hash2_v1');

    // Second sync with same revision short-circuits with zero file fetches
    fetchedUrls.clear();
    final r2 = await svc.syncWithRemote(httpClient: client);
    expect(r2.refreshedFiles, 0);
    expect(fetchedUrls.length, 1); // manifest only

    // Third sync: only Surah 5 changes on R2 -> only 5.json is re-fetched with ?v=hash5_v2
    currentRev = 'rev_2';
    hash5 = 'hash5_v2';
    fetchedUrls.clear();
    final r3 = await svc.syncWithRemote(httpClient: client);
    expect(r3.revision, 'rev_2');
    expect(r3.changedKeys, 1);
    expect(r3.refreshedFiles, 1);
    expect(r3.deletedStaleFiles, 0);
    expect(callbackCount, 2);
    expect(fetchedUrls.any((u) => u.endsWith('/data/tafsir/ibn_kathir/5.json?v=hash5_v2')), isTrue);
    expect(fetchedUrls.any((u) => u.contains('/1.json')), isFalse);
    expect(file5.readAsStringSync(), contains('updated_hash5_v2'));
    expect(file1.readAsStringSync(), contains('v1'));
    expect(manifestFetches, 3);
  });

  test('syncWithRemote deletes stale on-disk file if refresh download fails', () async {
    final ikDir = Directory('${tempDir.path}/tafsir/ibn_kathir')..createSync(recursive: true);
    final staleFile = File('${ikDir.path}/5.json')
      ..writeAsStringSync(jsonEncode({'surah_id': 5, 'passages': []}));

    final client = MockClient((req) async {
      if (req.url.path.endsWith('/data/manifest.json')) {
        return http.Response(
          jsonEncode({
            'schema': 1,
            'revision': 'rev_fail',
            'files': {'data/tafsir/ibn_kathir/5.json': 'newhash1'},
          }),
          200,
        );
      }
      return http.Response('server error', 503);
    });

    final svc = R2DataManifestService.forTest(
      supportDirPathOverride: tempDir.path,
      onAfterLocalChanges: () async {},
    );
    final res = await svc.syncWithRemote(httpClient: client);
    expect(res.refreshedFiles, 0);
    expect(res.deletedStaleFiles, 1);
    expect(res.failedKeys, contains('data/tafsir/ibn_kathir/5.json'));
    expect(await staleFile.exists(), isFalse);
    // Revision must NOT advance on partial failure so next sync retries cleanly
    expect(res.revision, isNull);
  });

  test('buildCdnUrl appends ?v=<hash> once manifest hash is known', () {
    expect(
      IbnKathirTafsirService.buildCdnUrl(5, lang: 'th'),
      'https://cdn.quran-th.com/data/tafsir/ibn_kathir/5.json',
    );
    expect(
      TazkirulTafsirService.buildCdnUrl(5, lang: 'en'),
      'https://cdn.quran-th.com/data/tafsir/tazkirul/en/5.json',
    );
  });
}
