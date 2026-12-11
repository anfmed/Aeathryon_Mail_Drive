import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

enum DetectionSource { builtin, ispdb, guess }

class DetectedMail {
  final String imapHost;
  final int imapPort;
  final String smtpHost;
  final int smtpPort;
  final bool smtpSsl; // true = implicit TLS (465), false = STARTTLS (587)
  final DetectionSource source;
  final String? profileId;
  final String clientId; // grouping key for the account switcher: google, microsoft, yahoo, icloud, ...
  final bool oauthOnly; // plain passwords are refused by this provider (use "Continue with ...")
  final bool companionOnly; // e.g. Proton: needs a desktop bridge
  final String? note;
  const DetectedMail({
    required this.imapHost,
    this.imapPort = 993,
    required this.smtpHost,
    this.smtpPort = 465,
    this.smtpSsl = true,
    required this.source,
    this.profileId,
    this.clientId = 'other',
    this.oauthOnly = false,
    this.companionOnly = false,
    this.note,
  });
}

String? domainOf(String email) {
  final e = email.trim().toLowerCase();
  final at = e.lastIndexOf('@');
  if (at <= 0 || at == e.length - 1) return null;
  final d = e.substring(at + 1);
  return RegExp(r'^[a-z0-9]([a-z0-9.-]*[a-z0-9])?\.[a-z]{2,}$').hasMatch(d) &&
          !d.contains('..')
      ? d
      : null;
}

const _google = DetectedMail(
  imapHost: 'imap.gmail.com',
  smtpHost: 'smtp.gmail.com',
  source: DetectionSource.builtin,
  profileId: 'gmail',
  clientId: 'google',
  note: 'Google does not accept your normal password here. Use "Continue with Google", or create an App Password.',
);
const _icloud = DetectedMail(
  imapHost: 'imap.mail.me.com',
  smtpHost: 'smtp.mail.me.com',
  smtpPort: 587,
  smtpSsl: false,
  source: DetectionSource.builtin,
  profileId: 'icloud',
  clientId: 'icloud',
  note: 'iCloud needs an app-specific password (appleid.apple.com).',
);
const _yahoo = DetectedMail(
  imapHost: 'imap.mail.yahoo.com',
  smtpHost: 'smtp.mail.yahoo.com',
  source: DetectionSource.builtin,
  profileId: 'yahoo',
  clientId: 'yahoo',
  note: 'Yahoo needs an app password (Account security).',
);
const _outlook = DetectedMail(
  imapHost: 'outlook.office365.com',
  smtpHost: 'smtp.office365.com',
  smtpPort: 587,
  smtpSsl: false,
  source: DetectionSource.builtin,
  profileId: 'outlook',
  clientId: 'microsoft',
  oauthOnly: true,
  note: 'Microsoft no longer accepts passwords for mail apps. Use "Continue with Microsoft".',
);
const _proton = DetectedMail(
  imapHost: '127.0.0.1',
  smtpHost: '127.0.0.1',
  source: DetectionSource.builtin,
  profileId: 'proton_bridge',
  clientId: 'proton',
  companionOnly: true,
  note: 'Proton Mail needs its desktop Bridge app.',
);

const _builtin = <String, DetectedMail>{
  'gmail.com': _google,
  'googlemail.com': _google,
  'icloud.com': _icloud,
  'me.com': _icloud,
  'mac.com': _icloud,
  'yahoo.com': _yahoo,
  'ymail.com': _yahoo,
  'rocketmail.com': _yahoo,
  'outlook.com': _outlook,
  'hotmail.com': _outlook,
  'live.com': _outlook,
  'msn.com': _outlook,
  'proton.me': _proton,
  'protonmail.com': _proton,
  'pm.me': _proton,
  'aol.com': DetectedMail(
    imapHost: 'imap.aol.com',
    smtpHost: 'smtp.aol.com',
    source: DetectionSource.builtin,
    clientId: 'aol',
  ),
  'zoho.com': DetectedMail(
    imapHost: 'imap.zoho.com',
    smtpHost: 'smtp.zoho.com',
    source: DetectionSource.builtin,
    clientId: 'zoho',
  ),
  'fastmail.com': DetectedMail(
    imapHost: 'imap.fastmail.com',
    smtpHost: 'smtp.fastmail.com',
    source: DetectionSource.builtin,
    clientId: 'fastmail',
  ),
  'gmx.com': DetectedMail(
    imapHost: 'imap.gmx.com',
    smtpHost: 'mail.gmx.com',
    smtpPort: 587,
    smtpSsl: false,
    source: DetectionSource.builtin,
    clientId: 'gmx',
  ),
  'gmx.net': DetectedMail(
    imapHost: 'imap.gmx.net',
    smtpHost: 'mail.gmx.net',
    smtpPort: 587,
    smtpSsl: false,
    source: DetectionSource.builtin,
    clientId: 'gmx',
  ),
};

DetectedMail? builtinFor(String domain) => _builtin[domain.toLowerCase()];

/// Display names for the account-switcher "clients".
String clientLabel(String clientId) => switch (clientId) {
  'google' => 'Google',
  'microsoft' => 'Microsoft',
  'yahoo' => 'Yahoo',
  'icloud' => 'iCloud',
  'proton' => 'Proton',
  'aol' => 'AOL',
  'zoho' => 'Zoho',
  'fastmail' => 'Fastmail',
  'gmx' => 'GMX',
  _ => 'Other',
};

/// Parses a Mozilla ISP-database clientConfig document (the same data Thunderbird uses).
/// Only IMAP over implicit TLS is accepted (that is what the app's transport speaks).
DetectedMail? parseIspdb(String body) {
  try {
    final doc = XmlDocument.parse(body);
    XmlElement? server(String tag, String type) => doc
        .findAllElements(tag)
        .where((e) => e.getAttribute('type') == type)
        .firstOrNull;
    final imap = server('incomingServer', 'imap');
    final smtp = server('outgoingServer', 'smtp');
    if (imap == null || smtp == null) return null;
    String? t(XmlElement e, String n) => e.getElement(n)?.innerText.trim();
    final ih = t(imap, 'hostname'), sh = t(smtp, 'hostname');
    final ip = int.tryParse(t(imap, 'port') ?? ''),
        sp = int.tryParse(t(smtp, 'port') ?? '');
    if (ih == null ||
        sh == null ||
        ih.isEmpty ||
        sh.isEmpty ||
        ip == null ||
        sp == null)
      return null;
    if ((t(imap, 'socketType') ?? '').toUpperCase() != 'SSL') return null;
    final smtpSsl = (t(smtp, 'socketType') ?? '').toUpperCase() == 'SSL';
    return DetectedMail(
      imapHost: ih,
      imapPort: ip,
      smtpHost: sh,
      smtpPort: sp,
      smtpSsl: smtpSsl,
      source: DetectionSource.ispdb,
    );
  } catch (_) {
    return null;
  }
}

/// 1) built-in table (no network) 2) Mozilla ISP database (only the DOMAIN is sent) 3) a best guess.
Future<DetectedMail?> detectMailSettings(
  String email, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 6),
}) async {
  final d = domainOf(email);
  if (d == null) return null;
  final known = builtinFor(d);
  if (known != null) return known;
  if (client != null) {
    try {
      final r = await client
          .get(Uri.https('autoconfig.thunderbird.net', '/v1.1/$d'))
          .timeout(timeout);
      if (r.statusCode == 200 && r.bodyBytes.length < 64 * 1024) {
        final p = parseIspdb(r.body);
        if (p != null) return p;
      }
    } catch (_) {}
  }
  return DetectedMail(
    imapHost: 'imap.$d',
    smtpHost: 'smtp.$d',
    source: DetectionSource.guess,
    note: 'These server names are a guess - check them under "Advanced" if sign-in fails.',
  );
}
