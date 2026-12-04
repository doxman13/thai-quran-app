import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/services/remote_content_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempDocsDir;

  setUp(() async {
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
    test('clears stale OTA cache when upgrading from build 24 to 25', () async {
      final remoteDir = Directory('${tempDocsDir.path}/remote_content');
      await remoteDir.create(recursive: true);
      final cachedFile = File('${remoteDir.path}/thai_v3.json');
      await cachedFile.writeAsString('{"1:1":"stale"}');

      SharedPreferences.setMockInitialValues({
        'lastKnownAppBuildCode': 24,
        'remoteContentVersion_thai_v3': '1.2.1',
        'remoteContentVersion_quran_themes': '1.0.2',
      });
      PackageInfo.setMockInitialValues(
        appName: 'Thai Quran',
        packageName: 'com.thaiquran.app',
        version: '1.0.5',
        buildNumber: '25',
        buildSignature: '',
      );

      await RemoteContentService.instance.cleanOnAppUpgrade();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('lastKnownAppBuildCode'), 25);
      expect(prefs.getString('remoteContentVersion_thai_v3'), isNull);
      expect(prefs.getString('remoteContentVersion_quran_themes'), isNull);
      expect(await cachedFile.exists(), isFalse);
    });

    test('uses runtime buildNumber above appBuildCode for future releases', () async {
      SharedPreferences.setMockInitialValues({
        'lastKnownAppBuildCode': 25,
        'remoteContentVersion_thai_v3': '1.2.1',
      });
      PackageInfo.setMockInitialValues(
        appName: 'Thai Quran',
        packageName: 'com.thaiquran.app',
        version: '1.0.6',
        buildNumber: '26',
        buildSignature: '',
      );

      await RemoteContentService.instance.cleanOnAppUpgrade();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('lastKnownAppBuildCode'), 26);
      expect(prefs.getString('remoteContentVersion_thai_v3'), isNull);
    });
  });
}
