import 'dart:convert';
import 'dart:io';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:drive_app/services.dart';
import 'package:drive_core/drive_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class SeededStore implements SecureStore {
  final Map<String, String> m;
  SeededStore(this.m);
  factory SeededStore.drive({bool welcomeDone = true, bool showDemo = false}) =>
      SeededStore({
        if (welcomeDone || showDemo)
          'aethryon.drive.settings': jsonEncode({
            if (welcomeDone) 'welcomeDone': true,
            if (showDemo) 'showDemo': true,
          }),
      });
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
  @override
  Future<void> delete(String key) async => m.remove(key);
}

class FakeFiles implements FilePlatform {
  final Directory dir = Directory.systemTemp.createTempSync('aeth_app_');
  @override
  Future<PickedFile?> pickFile() async => null;
  @override
  Future<String> appDataDir() async => dir.path;
  @override
  Future<String> downloadsDir() async => dir.path;
}

class RecordingOpener implements UrlOpener {
  final opened = <Uri>[];
  @override
  Future<void> open(Uri url) async => opened.add(url);
}

class FakeInfo implements AppInfo {
  @override
  Future<AppVersion> load() async => const AppVersion('1.2.3', '45');
}

/// Every account is an in-memory drive holding one file named after the account.
StorageAdapter memoryDrive(AccountRecord r) =>
    MemoryStorageAdapter()..seedFile(r.id, '/${r.label} notes.txt', [1, 2, 3]);

Future<void> acceptUnlessWrong(String url, String user, String password) async {
  if (password == 'wrong') throw ProviderHttpError(401, 'no');
}

DriveServices testServices({
  SecureStore? store,
  Future<DriveDb> Function()? openDb,
  RecordingOpener? opener,
  OAuthClients clients = const OAuthClients(),
}) {
  final st = store ?? SeededStore.drive();
  final op = opener ?? RecordingOpener();
  final client = MockClient((_) async => http.Response('{}', 500));
  return DriveServices(
    secureStore: st,
    files: FakeFiles(),
    opener: op,
    httpClient: client,
    openDb: openDb ?? () async => const DriveDb(problem: 'disabled in tests'),
    clients: clients,
    verifyWebDav: acceptUnlessWrong,
    adapterFactory: memoryDrive,
    brand: BrandServices.create(
      store: st,
      opener: op,
      httpClient: client,
      info: FakeInfo(),
      linksCacheKey: 'aethryon.drive.links',
      ausBaseUrl: '',
      appId: 'com.aethryon.drive_app',
    ),
  );
}

/// A vault with 2 Google Drive accounts and 1 Nextcloud account.
Future<SeededStore> multiAccountStore() async {
  final store = SeededStore.drive();
  final v = AccountVault(store, 'aethryon.drive');
  await v.save(
    AccountRecord(
      id: 'gd1',
      kind: 'gdrive',
      label: 'a@gmail.com',
      settings: {'username': 'a@gmail.com', 'clientId': 'c'},
    ),
    secret: '',
  );
  await v.save(
    AccountRecord(
      id: 'gd2',
      kind: 'gdrive',
      label: 'b@gmail.com',
      settings: {'username': 'b@gmail.com', 'clientId': 'c'},
    ),
    secret: '',
  );
  await v.save(
    AccountRecord(
      id: 'w1',
      kind: 'webdav',
      label: 'me @ cloud.example.com',
      settings: {
        'url': 'https://cloud.example.com/remote.php/dav/files/me/',
        'username': 'me',
      },
    ),
    secret: 'pw',
  );
  return store;
}
