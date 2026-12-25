import 'dart:convert';
import 'dart:io';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_app/services.dart';
import 'package:mail_core/mail_core.dart';
import 'package:mail_imap/mail_imap.dart';

/// In-memory secure store; can start with the welcome dialog done and/or the demo account shown.
class SeededStore implements SecureStore {
  final Map<String, String> m;
  SeededStore(this.m);
  factory SeededStore.mail({bool welcomeDone = true, bool showDemo = false}) =>
      SeededStore({
        if (welcomeDone || showDemo)
          'aethryon.mail.settings': jsonEncode({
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
  final Directory dir = Directory.systemTemp.createTempSync('aeth_mail_');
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

/// Attachments "saved" during a test (no real file I/O inside widget tests).
final savedFiles = <String, List<int>>{};
Future<String> fakeSaveFile(
  FilePlatform files,
  String name,
  List<int> bytes,
) async {
  savedFiles[name] = bytes;
  return '/downloads/$name';
}

/// The in-memory "servers" created so far, by account address (so a test can make one fail).
final createdTransports = <String, MemoryMailTransport>{};

/// Every "server" is an in-memory mailbox holding one message named after the account.
MailTransport memoryFactory(
  ImapSmtpConfig c,
  Future<String> Function() secret, {
  required bool useOAuth,
}) {
  final t = MemoryMailTransport(capabilities: 'IMAP4rev1 CONDSTORE');
  t.addFolder(
    'INBOX',
    uidValidity: 1,
    messages: [
      HeaderInfo(
        uid: 1,
        subject: 'Hello ${c.username}',
        dateUtc: DateTime.utc(2026, 1, 1 + c.username.codeUnitAt(0) % 27),
      ),
    ],
  );
  for (final f in const ['Sent', 'Archive', 'Trash']) {
    t.addFolder(f, uidValidity: 1, messages: []);
  }
  t.setBody('INBOX', 1, text: 'Body of ${c.username}');
  t.addAttachment(
    'INBOX',
    1,
    name: 'note-${c.username.split('@').first}.txt',
    mime: 'text/plain',
    bytes: [104, 105],
  );
  createdTransports[c.username] = t;
  return t;
}

Future<void> acceptUnlessWrong(ImapSmtpConfig c, String pw) async {
  if (pw == 'wrong') throw StateError('rejected');
}

MailServices testServices({
  SecureStore? store,
  Future<MailDb> Function()? openDb,
  RecordingOpener? opener,
  OAuthClients clients = const OAuthClients(),
}) {
  final st = store ?? SeededStore.mail();
  final op = opener ?? RecordingOpener();
  final client = MockClient((_) async => http.Response('{}', 500));
  return MailServices(
    secureStore: st,
    files: FakeFiles(),
    opener: op,
    httpClient: client,
    openDb: openDb ?? () async => const MailDb(problem: 'disabled in tests'),
    clients: clients,
    verifyLogin: acceptUnlessWrong,
    transportFactory: memoryFactory,
    saveFile: fakeSaveFile,
    brand: BrandServices.create(
      store: st,
      opener: op,
      httpClient: client,
      info: FakeInfo(),
      linksCacheKey: 'aethryon.mail.links',
      ausBaseUrl: '',
      appId: 'com.aethryon.mail_app',
    ),
  );
}

/// A vault with 2 Google accounts and 1 Yahoo account (a "multi-client, multi-account" user).
Future<SeededStore> multiAccountStore() async {
  final store = SeededStore.mail();
  final v = AccountVault(store, 'aethryon.mail');
  Future<void> add(String id, String email, String client) => v.save(
    AccountRecord(
      id: id,
      kind: 'imap',
      label: email,
      settings: {
        'profile': 'generic_imap',
        'client': client,
        'username': email,
        'imapHost': 'imap.x.test',
        'imapPort': '993',
        'smtpHost': 'smtp.x.test',
        'smtpPort': '465',
        'smtpSecure': 'true',
        'auth': 'password',
      },
    ),
    secret: 'pw',
  );
  await add('g1', 'a@gmail.com', 'google');
  await add('g2', 'b@gmail.com', 'google');
  await add('y1', 'c@yahoo.com', 'yahoo');
  return store;
}
