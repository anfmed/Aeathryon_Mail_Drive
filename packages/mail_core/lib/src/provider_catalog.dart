/// Reference catalog of e-mail providers: what works in this app, how, and how sure we are.
/// ONE source of truth: automatic server detection (autoconfig.dart) is derived from it.
enum MailSupport {
  ready, // e-mail + password (IMAP/SMTP) just works
  appPassword, // e-mail + an app-specific password
  oauth, // "Continue with ..." (the provider no longer accepts passwords)
  bridge, // needs the provider's own desktop bridge app
  notSupported, // the provider offers no IMAP/SMTP access at all
}

class MailProviderEntry {
  final String id;
  final String name;
  final String clientId; // account-switcher group
  final String clientName;
  final List<String> domains; // addresses that are detected automatically
  final String imapHost;
  final int imapPort;
  final String smtpHost;
  final int smtpPort;
  final bool smtpSsl;
  final MailSupport support;
  final String note;
  final String? oauthProvider; // aethryon_auth provider id
  final String verification; // where the server names come from
  const MailProviderEntry({
    required this.id,
    required this.name,
    required this.clientId,
    required this.clientName,
    this.domains = const [],
    this.imapHost = '',
    this.imapPort = 993,
    this.smtpHost = '',
    this.smtpPort = 465,
    this.smtpSsl = true,
    required this.support,
    this.note = '',
    this.oauthProvider,
    required this.verification,
  });
  bool get verified => verification.startsWith('verified');
  bool get usable =>
      support != MailSupport.notSupported && support != MailSupport.bridge;
}

const _v = 'verified: ';
const _u =
    'UNVERIFIED: server names from general knowledge, not re-checked in this project';

const mailCatalog = <MailProviderEntry>[
  MailProviderEntry(
    id: 'gmail',
    name: 'Gmail',
    clientId: 'google',
    clientName: 'Google',
    domains: ['gmail.com', 'googlemail.com'],
    imapHost: 'imap.gmail.com',
    smtpHost: 'smtp.gmail.com',
    support: MailSupport.oauth,
    oauthProvider: 'google_mail',
    note: 'Google does not accept your normal password here. Use "Continue with Google", or create an App Password (myaccount.google.com/apppasswords).',
    verification:
        '${_v}servers match the provider lists consulted; App Password page confirmed in them',
  ),
  MailProviderEntry(
    id: 'outlook',
    name: 'Outlook.com / Hotmail / Live',
    clientId: 'microsoft',
    clientName: 'Microsoft',
    domains: ['outlook.com', 'hotmail.com', 'live.com', 'msn.com'],
    imapHost: 'outlook.office365.com',
    smtpHost: 'smtp-mail.outlook.com',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.oauth,
    oauthProvider: 'microsoft_mail',
    note: 'Microsoft no longer accepts passwords for mail apps. Use "Continue with Microsoft".',
    verification: '${_v}teltarif.de server list',
  ),
  MailProviderEntry(
    id: 'm365',
    name: 'Microsoft 365 (work or school)',
    clientId: 'microsoft',
    clientName: 'Microsoft',
    imapHost: 'outlook.office365.com',
    smtpHost: 'smtp.office365.com',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.oauth,
    oauthProvider: 'microsoft_mail',
    note:
        'Sign in with Microsoft. Your organisation may need to allow the app.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'yahoo',
    name: 'Yahoo Mail',
    clientId: 'yahoo',
    clientName: 'Yahoo',
    domains: ['yahoo.com', 'ymail.com', 'rocketmail.com'],
    imapHost: 'imap.mail.yahoo.com',
    smtpHost: 'smtp.mail.yahoo.com',
    support: MailSupport.appPassword,
    note: 'Yahoo needs an app password (Account security).',
    verification: '${_v}teltarif.de server list',
  ),
  MailProviderEntry(
    id: 'icloud',
    name: 'iCloud Mail',
    clientId: 'icloud',
    clientName: 'iCloud',
    domains: ['icloud.com', 'me.com', 'mac.com'],
    imapHost: 'imap.mail.me.com',
    smtpHost: 'smtp.mail.me.com',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.appPassword,
    note: 'iCloud needs an app-specific password (appleid.apple.com).',
    verification: '${_v}provider lists consulted',
  ),
  MailProviderEntry(
    id: 'aol',
    name: 'AOL Mail',
    clientId: 'aol',
    clientName: 'AOL',
    domains: ['aol.com'],
    imapHost: 'imap.aol.com',
    smtpHost: 'smtp.aol.com',
    support: MailSupport.appPassword,
    note: 'AOL may need an app password.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'fastmail',
    name: 'Fastmail',
    clientId: 'fastmail',
    clientName: 'Fastmail',
    domains: ['fastmail.com', 'fastmail.fm'],
    imapHost: 'imap.fastmail.com',
    smtpHost: 'smtp.fastmail.com',
    support: MailSupport.appPassword,
    note: 'Create an app password in Fastmail settings.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'mailbox_org',
    name: 'mailbox.org',
    clientId: 'mailbox_org',
    clientName: 'mailbox.org',
    domains: ['mailbox.org'],
    imapHost: 'imap.mailbox.org',
    smtpHost: 'smtp.mailbox.org',
    support: MailSupport.ready,
    verification: '${_v}kb.mailbox.org (official)',
  ),
  MailProviderEntry(
    id: 'posteo',
    name: 'Posteo',
    clientId: 'posteo',
    clientName: 'Posteo',
    domains: ['posteo.de', 'posteo.net', 'posteo.org', 'posteo.eu'],
    imapHost: 'posteo.de',
    smtpHost: 'posteo.de',
    support: MailSupport.ready,
    verification: '${_v}third-party setup guides',
  ),
  MailProviderEntry(
    id: 'webde',
    name: 'WEB.DE',
    clientId: 'webde',
    clientName: 'WEB.DE',
    domains: ['web.de'],
    imapHost: 'imap.web.de',
    smtpHost: 'smtp.web.de',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.ready,
    note: 'Switch on "POP3/IMAP" in your WEB.DE settings first.',
    verification:
        '${_v}teltarif.de server list (the settings switch: UNVERIFIED)',
  ),
  MailProviderEntry(
    id: 'gmx',
    name: 'GMX',
    clientId: 'gmx',
    clientName: 'GMX',
    domains: ['gmx.net', 'gmx.de', 'gmx.at', 'gmx.ch', 'gmx.com'],
    imapHost: 'imap.gmx.net',
    smtpHost: 'mail.gmx.net',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.ready,
    note: 'Switch on external mail-program access in your GMX settings first.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'ionos',
    name: 'IONOS (1&1)',
    clientId: 'ionos',
    clientName: 'IONOS',
    imapHost: 'imap.ionos.de',
    smtpHost: 'smtp.ionos.de',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.ready,
    note: 'For addresses on your own domain hosted at IONOS. Outside Germany the names end in .com / .co.uk.',
    verification: '${_v}teltarif.de server list (.de)',
  ),
  MailProviderEntry(
    id: 'mailde',
    name: 'mail.de',
    clientId: 'mailde',
    clientName: 'mail.de',
    domains: ['mail.de'],
    imapHost: 'imap.mail.de',
    smtpHost: 'smtp.mail.de',
    smtpPort: 587,
    smtpSsl: false,
    support: MailSupport.ready,
    verification: _u,
  ),
  MailProviderEntry(
    id: 'zoho',
    name: 'Zoho Mail',
    clientId: 'zoho',
    clientName: 'Zoho',
    domains: ['zoho.com', 'zohomail.com'],
    imapHost: 'imap.zoho.com',
    smtpHost: 'smtp.zoho.com',
    support: MailSupport.appPassword,
    note: 'Other regions use zoho.eu / zoho.in server names; turn on IMAP in Zoho settings.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'yandex',
    name: 'Yandex Mail',
    clientId: 'yandex',
    clientName: 'Yandex',
    domains: ['yandex.com', 'yandex.ru', 'ya.ru'],
    imapHost: 'imap.yandex.com',
    smtpHost: 'smtp.yandex.com',
    support: MailSupport.appPassword,
    note: 'Turn on IMAP and create an app password in Yandex ID settings.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'mailru',
    name: 'Mail.ru',
    clientId: 'mailru',
    clientName: 'Mail.ru',
    domains: ['mail.ru', 'inbox.ru', 'list.ru', 'bk.ru'],
    imapHost: 'imap.mail.ru',
    smtpHost: 'smtp.mail.ru',
    support: MailSupport.appPassword,
    note: 'Create an "external apps" password in Mail.ru security settings.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'qq',
    name: 'QQ Mail',
    clientId: 'qq',
    clientName: 'QQ',
    domains: ['qq.com'],
    imapHost: 'imap.qq.com',
    smtpHost: 'smtp.qq.com',
    support: MailSupport.appPassword,
    note: 'QQ uses an "authorization code" instead of your password.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'netease163',
    name: 'NetEase 163',
    clientId: 'netease',
    clientName: 'NetEase',
    domains: ['163.com', '126.com'],
    imapHost: 'imap.163.com',
    smtpHost: 'smtp.163.com',
    support: MailSupport.appPassword,
    note: '163/126 use an "authorization code" instead of your password.',
    verification: _u,
  ),
  MailProviderEntry(
    id: 'proton',
    name: 'Proton Mail',
    clientId: 'proton',
    clientName: 'Proton',
    domains: ['proton.me', 'protonmail.com', 'pm.me'],
    support: MailSupport.bridge,
    note: 'Proton Mail needs its desktop Bridge app. Connecting through Bridge is not available in Aethryon yet.',
    verification: '${_v}Phase-0 research (S17)',
  ),
  MailProviderEntry(
    id: 'tuta',
    name: 'Tuta (Tutanota)',
    clientId: 'tuta',
    clientName: 'Tuta',
    domains: ['tuta.com', 'tutanota.com', 'tutanota.de', 'tuta.io'],
    support: MailSupport.notSupported,
    note: 'Tuta deliberately offers no IMAP/SMTP access, so no third-party mail app can connect. Use the Tuta app.',
    verification:
        'UNVERIFIED: common knowledge, not re-checked in this project',
  ),
  MailProviderEntry(
    id: 'hey',
    name: 'HEY',
    clientId: 'hey',
    clientName: 'HEY',
    domains: ['hey.com'],
    support: MailSupport.notSupported,
    note: 'HEY offers no IMAP/SMTP access, so third-party mail apps cannot connect.',
    verification:
        'UNVERIFIED: common knowledge, not re-checked in this project',
  ),
  MailProviderEntry(
    id: 'other',
    name: 'Other (any IMAP/SMTP provider)',
    clientId: 'other',
    clientName: 'Other',
    support: MailSupport.ready,
    note: 'Type your address and password; the servers are detected automatically.',
    verification: '${_v}Mozilla ISP database + guess at sign-in',
  ),
];

MailProviderEntry? mailProviderById(String id) =>
    mailCatalog.where((e) => e.id == id).firstOrNull;

MailProviderEntry? mailProviderForDomain(String domain) {
  final d = domain.toLowerCase();
  return mailCatalog.where((e) => e.domains.contains(d)).firstOrNull;
}
