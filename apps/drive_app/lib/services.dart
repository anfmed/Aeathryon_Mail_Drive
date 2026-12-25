import 'dart:convert';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:aethryon_store/aethryon_store.dart';
import 'package:drive_core/drive_core.dart';
import 'package:http/http.dart' as http;

import 'errors.dart';

class DriveDb {
  final DriveStore? store;
  final String? problem;
  final bool recreated;
  const DriveDb({this.store, this.problem, this.recreated = false});
}

WebDavAdapter buildWebDav(
  String url,
  String user,
  Future<String?> Function() password,
) => WebDavAdapter(
  baseUrl: Uri.parse(url),
  authorizationHeader: (_) async {
    final pw = await password() ?? '';
    return 'Basic ${base64Encode(utf8.encode('$user:$pw'))}';
  },
);

/// Really signs in (lists the root) so a typo is caught BEFORE the account is saved.
Future<void> realVerifyWebDav(String url, String user, String password) async {
  await buildWebDav(url, user, () async => password).listChildren('test', '/');
}

class DriveServices {
  final SecureStore secureStore;
  final FilePlatform files;
  final UrlOpener opener;
  final http.Client httpClient;
  final Future<DriveDb> Function() openDb;
  final BrandServices brand;
  final OAuthClients clients;
  final Future<void> Function(String url, String user, String password)
  verifyWebDav;
  final StorageAdapter Function(AccountRecord record)?
  adapterFactory; // tests only
  late final TransferController transfers = TransferController(
    files,
    explain: explainError,
  );
  DriveServices({
    required this.secureStore,
    required this.files,
    required this.opener,
    required this.httpClient,
    required this.openDb,
    required this.brand,
    this.clients = OAuthClients.fromBuild,
    this.verifyWebDav = realVerifyWebDav,
    this.adapterFactory,
  });
}

Future<DriveDb> openProductionDb(SecureStore store, FilePlatform files) async {
  final dir = await files.appDataDir();
  final r = await openAppDatabase(
    store: store,
    namespace: 'aethryon.drive',
    path: '$dir/drive.db',
    schema: driveSchemaV1,
  );
  return DriveDb(
    store: r.db == null ? null : DriveStore(r.db!),
    problem: r.problem,
    recreated: r.recreated,
  );
}
