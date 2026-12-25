import 'url_rules.dart';

/// Reference catalog of cloud-storage providers: what works in this app, how, and how sure we are.
enum DriveSupport {
  ready, // sign in now
  webdavPreset, // WebDAV with a known address: just username + password
  helperApp, // needs a small helper program on a desktop (MEGAcmd, rclone)
  experimental, // written, not yet verified against a real account
  planned, // needs its own adapter: not built yet
  unavailable, // no usable public access exists (see note)
}

enum DriveLogin { oauthBuiltin, webdavPassword, webdavNoLogin, byoOauth, none }

class DriveProviderEntry {
  final String id; // also the account-switcher "client"
  final String name;
  final DriveSupport support;
  final DriveLogin login;
  final String? webdavUrl; // preset; may contain {username}
  final String urlHint; // what to type when there is no preset
  final bool desktopOnly;
  final String note;
  final String guide; // step-by-step for helper apps
  final String verification;
  const DriveProviderEntry({
    required this.id,
    required this.name,
    required this.support,
    required this.login,
    this.webdavUrl,
    this.urlHint = '',
    this.desktopOnly = false,
    this.note = '',
    this.guide = '',
    required this.verification,
  });
  bool get verified => verification.startsWith('verified');
  bool get canConnect =>
      support == DriveSupport.ready ||
      support == DriveSupport.webdavPreset ||
      support == DriveSupport.helperApp ||
      support == DriveSupport.experimental;

  /// The WebDAV address for [username] (replaces `{username}`), or null when this provider has no preset.
  String? presetUrl(String username) => webdavUrl == null
      ? null
      : webdavUrl!.replaceAll(
          '{username}',
          Uri.encodeComponent(username.trim()),
        );
}

const _cm =
    'verified: docs.cryptomator.org "supported cloud services" (secondary source)';
const _guess = 'UNVERIFIED: general knowledge, not re-checked in this project';

const driveCatalog = <DriveProviderEntry>[
  // ---- sign in now ----
  DriveProviderEntry(
    id: 'google_drive',
    name: 'Google Drive',
    support: DriveSupport.ready,
    login: DriveLogin.oauthBuiltin,
    note: 'Continue with Google. Docs/Sheets download as PDF. Unverified-app warning and a 100-user limit apply (see OWNER_SETUP_GOOGLE).',
    verification: 'UNVERIFIED: REST v3 adapter written from general knowledge; verify with the account self-test',
  ),
  DriveProviderEntry(
    id: 'nextcloud',
    name: 'Nextcloud',
    support: DriveSupport.ready,
    login: DriveLogin.webdavPassword,
    urlHint: 'cloud.example.com',
    note: 'Just type the server name; the WebDAV path is added for you. An app password is best.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'owncloud',
    name: 'ownCloud',
    support: DriveSupport.ready,
    login: DriveLogin.webdavPassword,
    urlHint: 'https://cloud.example.com/remote.php/webdav',
    note: 'Type the full WebDAV address.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'seafile',
    name: 'Seafile',
    support: DriveSupport.ready,
    login: DriveLogin.webdavPassword,
    urlHint: 'https://seafile.example.com/seafdav',
    note: 'Type your server address followed by /seafdav.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'webdav',
    name: 'Any WebDAV server (NAS, hosting…)',
    support: DriveSupport.ready,
    login: DriveLogin.webdavPassword,
    urlHint: 'https://nas.example.com/webdav',
    note: 'Synology, QNAP, Apache/nginx WebDAV and similar. https is required (http only for this computer).',
    verification: 'verified: WebDAV is a standard; the adapter is tested against mocks, live test pending',
  ),
  // ---- WebDAV with a known address ----
  DriveProviderEntry(
    id: 'koofr',
    name: 'Koofr',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://app.koofr.net/dav/Koofr',
    note: 'Use an app password created in Koofr settings.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'pcloud_eu',
    name: 'pCloud (Europe)',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://ewebdav.pcloud.com',
    note: 'Paid plans only; not available while two-factor sign-in is on.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'pcloud_us',
    name: 'pCloud (US)',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.pcloud.com',
    note: 'Paid plans only; not available while two-factor sign-in is on.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'yandex_disk',
    name: 'Yandex Disk',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.yandex.com',
    note: 'Create an app password. Yandex states that from 22 June 2026 WebDAV needs a Yandex 360 plan.',
    verification: 'verified: yandex.com/support/disk/webdav (official) and Cryptomator docs',
  ),
  DriveProviderEntry(
    id: 'hidrive_ionos',
    name: 'HiDrive (IONOS)',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.hidrive.ionos.com',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'hidrive_strato',
    name: 'HiDrive (STRATO)',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.hidrive.strato.com',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'gmx_cloud',
    name: 'GMX Cloud',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.mc.gmx.net',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'webde_cloud',
    name: 'WEB.DE Online-Speicher',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.smartdrive.web.de',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'magentacloud',
    name: 'MagentaCLOUD',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://magentacloud.de/remote.php/webdav',
    note: 'Use the separate "protocol password" from your account.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'mailbox_drive',
    name: 'mailbox.org Drive',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://dav.mailbox.org/servlet/webdav.infostore/',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'mailru_cloud',
    name: 'Mail.ru Cloud',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.cloud.mail.ru',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'kdrive',
    name: 'kDrive (Infomaniak)',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://connect.drive.infomaniak.com',
    note: 'Paid plans only (disabled for free accounts).',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'icedrive',
    name: 'Icedrive',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://webdav.icedrive.io/',
    note: 'Paid plans only.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'stack',
    name: 'STACK (TransIP)',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://{username}.stackstorage.com/remote.php/webdav',
    note: 'Your STACK name is part of the address.',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'switchdrive',
    name: 'SWITCHdrive',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://drive.switch.ch/remote.php/dav/files/{username}',
    verification: _cm,
  ),
  DriveProviderEntry(
    id: 'woelkli',
    name: 'wölkli',
    support: DriveSupport.webdavPreset,
    login: DriveLogin.webdavPassword,
    webdavUrl: 'https://cloud.woelkli.com/remote.php/webdav',
    verification: _cm,
  ),
  // ---- helper program on a desktop ----
  DriveProviderEntry(
    id: 'mega',
    name: 'MEGA',
    support: DriveSupport.helperApp,
    login: DriveLogin.webdavNoLogin,
    desktopOnly: true,
    urlHint: 'http://127.0.0.1:4443/…',
    note: 'MEGA is end-to-end encrypted, so it is reached through MEGA\'s own command-line app (MEGAcmd) running on this computer. Your MEGA password never enters Aethryon.',
    guide: '1. Install MEGAcmd (mega.io/cmd).\n2. In a terminal: mega-login you@example.com\n3. Then: mega-webdav /   (or a folder path, e.g. mega-webdav /Photos)\n4. Copy the address it prints (it starts with http://127.0.0.1:4443/) and paste it here.\n5. Keep MEGAcmd running while you use the account.',
    verification: 'verified: MEGAcmd documentation (webdav command: local server, default port 4443, prints the folder URL)',
  ),
  DriveProviderEntry(
    id: 'rclone',
    name: 'Any other service (via rclone)',
    support: DriveSupport.helperApp,
    login: DriveLogin.webdavNoLogin,
    desktopOnly: true,
    urlHint: 'http://127.0.0.1:8080/',
    note: 'rclone can open dozens of services (Jottacloud, Zoho WorkDrive, Backblaze B2, S3 …) as a local WebDAV server.',
    guide: '1. Install rclone and set up your service: rclone config\n2. Start a local WebDAV server: rclone serve webdav remotename: --addr 127.0.0.1:8080\n3. Paste http://127.0.0.1:8080/ here.\n4. Keep that terminal open while you use the account.',
    verification: _guess,
  ),
  // ---- written but not yet verified ----
  DriveProviderEntry(
    id: 'dropbox',
    name: 'Dropbox',
    support: DriveSupport.experimental,
    login: DriveLogin.byoOauth,
    note: 'Needs your own Dropbox app registration (client ID). Written, not yet verified against a real account.',
    verification:
        'UNVERIFIED: adapter written from general knowledge; use the self-test',
  ),
  DriveProviderEntry(
    id: 'onedrive',
    name: 'OneDrive',
    support: DriveSupport.experimental,
    login: DriveLogin.byoOauth,
    note: 'Needs your own Microsoft app registration (client ID). Written, not yet verified against a real account.',
    verification:
        'UNVERIFIED: adapter written from general knowledge; use the self-test',
  ),
  // ---- planned ----
  DriveProviderEntry(
    id: 'box',
    name: 'Box',
    support: DriveSupport.planned,
    login: DriveLogin.none,
    note: 'Needs its own adapter (Box REST API). Not built yet.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 's3',
    name:
        'S3-compatible storage (AWS S3, Backblaze B2, Wasabi, Cloudflare R2…)',
    support: DriveSupport.planned,
    login: DriveLogin.none,
    note: 'Needs an S3 adapter. Not built yet. On a desktop, rclone can bridge it today.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 'zoho_workdrive',
    name: 'Zoho WorkDrive',
    support: DriveSupport.planned,
    login: DriveLogin.none,
    note: 'Needs its own adapter. Not built yet. On a desktop, rclone can bridge it today.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 'jottacloud',
    name: 'Jottacloud',
    support: DriveSupport.planned,
    login: DriveLogin.none,
    note: 'Needs its own adapter. Not built yet. On a desktop, rclone can bridge it today.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 'filen',
    name: 'Filen',
    support: DriveSupport.planned,
    login: DriveLogin.none,
    note: 'End-to-end encrypted with its own client library. Not built yet.',
    verification: _guess,
  ),
  // ---- not possible, and why ----
  DriveProviderEntry(
    id: 'icloud_drive',
    name: 'iCloud Drive',
    support: DriveSupport.unavailable,
    login: DriveLogin.none,
    note: 'Apple offers no public access for third-party apps on Android/Windows/Linux.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 'proton_drive',
    name: 'Proton Drive',
    support: DriveSupport.unavailable,
    login: DriveLogin.none,
    note: 'End-to-end encrypted with no public API for third-party apps.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 'sync_tresorit',
    name: 'Sync.com / Tresorit',
    support: DriveSupport.unavailable,
    login: DriveLogin.none,
    note: 'End-to-end encrypted services without a public API for third-party apps.',
    verification: _guess,
  ),
  DriveProviderEntry(
    id: 'idrive_degoo',
    name: 'IDrive / Degoo',
    support: DriveSupport.unavailable,
    login: DriveLogin.none,
    note: 'Reported to offer no WebDAV or public API.',
    verification:
        'verified: Cryptomator community thread (secondary, user reports)',
  ),
];

DriveProviderEntry? driveProviderById(String id) =>
    driveCatalog.where((e) => e.id == id).firstOrNull;

/// Every preset address must be acceptable to the same safety rule as typed addresses.
String? validatePresetUrl(DriveProviderEntry e) {
  final u = e.presetUrl('user');
  return u == null ? null : validateServerUrl(u);
}
