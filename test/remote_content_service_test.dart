import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/services/remote_content_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempDocsDir;

  setUp(() async {
    RemoteContentService.instance.resetInMemoryStateForTesting();
    tempDocsDir = await Directory.systemTemp.createTemp('remote_content_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDocsDir.path;
      }
      return tempDocsDir.path;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDocsDir.exists()) {
      await tempDocsDir.delete(recursive: true);
    }
  });

  group('RemoteContentService.cleanOnAppUpgrade', () {
    test('clears stale OTA cache when upgrading from build 31 to 32', () async {
      final remoteDir = Directory('${tempDocsDir.path}/remote_content');
      await remoteDir.create(recursive: true);
      final cachedFile = File('${remoteDir.path}/ota_overrides.json');
      await cachedFile.writeAsString('{"thai_v3":{"1:1":"stale"}}');

      SharedPreferences.setMockInitialValues({
        'lastKnownAppBuildCode': 31,
        'otaContentVersion': 55,
        'remoteContentVersion_thai_v3': '1.2.1',
        'remoteContentVersion_quran_themes': '1.0.2',
      });
      PackageInfo.setMockInitialValues(
        appName: 'Thai Quran',
        packageName: 'com.thaiquran.app',
        version: '1.0.9',
        buildNumber: '32',
        buildSignature: '',
      );

      await RemoteContentService.instance.cleanOnAppUpgrade();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('lastKnownAppBuildCode'), 32);
      expect(
        prefs.getInt('otaContentVersion'),
        RemoteContentService.bundledContentVersion,
      );
      expect(prefs.getString('remoteContentVersion_thai_v3'), isNull);
      expect(prefs.getString('remoteContentVersion_quran_themes'), isNull);
      expect(await cachedFile.exists(), isFalse);
    });

    test('uses runtime buildNumber above appBuildCode for future releases', () async {
      SharedPreferences.setMockInitialValues({
        'lastKnownAppBuildCode': 32,
        'remoteContentVersion_thai_v3': '1.2.1',
      });
      PackageInfo.setMockInitialValues(
        appName: 'Thai Quran',
        packageName: 'com.thaiquran.app',
        version: '1.0.9',
        buildNumber: '33',
        buildSignature: '',
      );

      await RemoteContentService.instance.cleanOnAppUpgrade();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('lastKnownAppBuildCode'), 33);
      expect(prefs.getString('remoteContentVersion_thai_v3'), isNull);
    });
  });

  group('RemoteContentService R2 delta patches', () {
    test('downloads, verifies sha256, and applies delta patch atomically', () async {
      SharedPreferences.setMockInitialValues({
        'lastKnownAppBuildCode': 32,
        'otaContentVersion': 52,
      });

      final patchPayload = {
        'schema_version': 1,
        'version': 53,
        'summary': 'Sample typo fix',
        'verses': {
          '3:170': {'translation_th': 'patched verse 3:170'},
        },
        'words': {
          '3:170:9': {'translation_th': 'และพวกเขาปีติยินดี'},
        },
        'footnotes': {
          '3:166': {
            'annotated': 'patched annotated 3:166',
            'footnotes': [
              {'id': 2, 'origId': 212, 'text': 'กฎสภาวการณ์'},
            ],
          },
        },
        'tafsir_mokhtasar': {
          '3:173': 'patched mokhtasar 3:173',
        },
        'tafsir_tazkirul': {
          '3': {
            '141': {
              'verse_range': '3:1-3:4',
              'paragraphs': ['patched tazkirul paragraph'],
            },
          },
        },
      };

      final patchBytes = utf8.encode(jsonEncode(patchPayload));
      final patchSha = sha256.convert(patchBytes).toString();
      final manifestJson = jsonEncode({
        'schema_version': 1,
        'base_version': 52,
        'latest_version': 53,
        'patches': [
          {
            'version': 53,
            'path': 'ota/patches/patch_53.json',
            'sha256': patchSha,
            'size_bytes': patchBytes.length,
          },
        ],
      });

      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/ota/manifest.json')) {
          return http.Response.bytes(
            utf8.encode(manifestJson),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path.endsWith('/ota/patches/patch_53.json')) {
          return http.Response.bytes(
            patchBytes,
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not found', 404);
      });

      final appliedToSqlite = <Map<String, dynamic>>[];
      final result = await RemoteContentService.instance.updateAll(
        httpClient: mockClient,
        sqlitePatchApplier: (patch) async => appliedToSqlite.add(patch),
        refreshInMemoryServices: false,
      );

      expect(result.hasFailures, isFalse);
      expect(result.updated, 1);
      expect(result.contentVersion, 53);
      expect(appliedToSqlite.length, 1);
      expect(appliedToSqlite.first['version'], 53);

      final fnOverrides =
          await RemoteContentService.instance.getFootnoteOverrides();
      expect(fnOverrides?['3:166']?['annotated'], 'patched annotated 3:166');

      final tazOverrides =
          await RemoteContentService.instance.getTazkirulSurahOverrides(3);
      expect(
        (tazOverrides?['141']?['paragraphs'] as List).first,
        'patched tazkirul paragraph',
      );

      final repoOverrides =
          await RemoteContentService.instance.getRepositoryOverrides();
      expect(repoOverrides.thaiV3['3:170'], 'patched verse 3:170');
      expect(repoOverrides.mokhtasar['3:173'], 'patched mokhtasar 3:173');
    });

    test('rejects corrupted patch with sha256 mismatch without advancing version', () async {
      SharedPreferences.setMockInitialValues({
        'lastKnownAppBuildCode': 32,
        'otaContentVersion': 52,
      });

      final manifestJson = jsonEncode({
        'schema_version': 1,
        'base_version': 52,
        'latest_version': 53,
        'patches': [
          {
            'version': 53,
            'path': 'ota/patches/patch_53.json',
            'sha256': '0000000000000000000000000000000000000000000000000000000000000000',
          },
        ],
      });

      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/ota/manifest.json')) {
          return http.Response(manifestJson, 200);
        }
        return http.Response('{"version":53}', 200);
      });

      var sqliteCalled = false;
      final result = await RemoteContentService.instance.updateAll(
        httpClient: mockClient,
        sqlitePatchApplier: (_) async => sqliteCalled = true,
        refreshInMemoryServices: false,
      );

      expect(result.hasFailures, isTrue);
      expect(result.failedKeys, contains('patch_53:sha256_mismatch'));
      expect(result.updated, 0);
      expect(result.contentVersion, 52);
      expect(sqliteCalled, isFalse);
    });
  });
}
