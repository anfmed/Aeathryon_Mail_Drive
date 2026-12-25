import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:aethryon_store/aethryon_store.dart';
import 'package:drive_core/drive_core.dart' show uniqueFile;
import 'package:http/http.dart' as http;
import 'package:mail_core/mail_core.dart';
import 'package:mail_imap/mail_imap.dart';

class MailDb {
  final SqliteMailStore? store;
  final String? problem;
  final bool recreated;
  const MailDb({this.store, this.problem, this.recreated = false});
}

typedef SaveFile = Future<String> Function(
  FilePlatform files,
  String name,
  List<int> bytes,
);

/// Writes an attachment into the downloads folder under a safe, never-overwriting name.
Future<String> realSaveFile(
  FilePlatform files,
  String name,
  List<int> bytes,
) async {
  final f = uniqueFile(await files.downloadsDir(), name);
  await f.writeAsBytes(bytes);
  return f.path;
}

typedef TransportFactory = MailTransport Function(
  ImapSmtpConfig config,
  Future<String> Function() secret, {
  required bool useOAuth,
});

MailTransport realTransport(
  ImapSmtpConfig config,
  Future<String> Function() secret, {
  required bool useOAuth,
}) => ImapSmtpTransport(config, secret, useOAuth: useOAuth);

/// Really connects and signs in (like Thunderbird's "Done" button) so a typo is caught BEFORE saving.
Future<void> realVerifyLogin(ImapSmtpConfig config, String password) async {
  final t = ImapSmtpTransport(config, () async => password);
  try {
    await t.capabilityLine().timeout(const Duration(seconds: 25));
  } finally {
    await t.close();
  }
}

class MailServices {
  final SecureStore secureStore;
  final FilePlatform files;
  final UrlOpener opener;
  final http.Client httpClient;
  final Future<MailDb> Function() openDb;
  final BrandServices brand;
  final OAuthClients clients;
  final Future<void> Function(ImapSmtpConfig config, String password)
  verifyLogin;
  final TransportFactory transportFactory;
  final SaveFile saveFile;
  const MailServices({
    required this.secureStore,
    required this.files,
    required this.opener,
    required this.httpClient,
    required this.openDb,
    required this.brand,
    this.clients = OAuthClients.fromBuild,
    this.verifyLogin = realVerifyLogin,
    this.transportFactory = realTransport,
    this.saveFile = realSaveFile,
  });
}

Future<MailDb> openProductionDb(SecureStore store, FilePlatform files) async {
  final dir = await files.appDataDir();
  final r = await openAppDatabase(
    store: store,
    namespace: 'aethryon.mail',
    path: '$dir/mail.db',
    schema: mailSchemaV1,
  );
  return MailDb(
    store: r.db == null ? null : SqliteMailStore(r.db!),
    problem: r.problem,
    recreated: r.recreated,
  );
}
