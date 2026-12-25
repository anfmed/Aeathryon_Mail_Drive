import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'provider_catalog.dart';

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
  final bool unsupported; // the provider offers no IMAP/SMTP at all (Tuta, HEY)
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
    this.unsupported = false,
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

DetectedMail detectedFromEntry(MailProviderEntry e) => DetectedMail(
  imapHost: e.imapHost.isEmpty ? '127.0.0.1' : e.imapHost,
  imapPort: e.imapPort,
  smtpHost: e.smtpHost.isEmpty ? '127.0.0.1' : e.smtpHost,
  smtpPort: e.smtpPort,
  smtpSsl: e.smtpSsl,
  source: DetectionSource.builtin,
  profileId: const {'gmail', 'outlook', 'icloud', 'yahoo'}.contains(e.id)
      ? e.id
      : (e.id == 'proton' ? 'proton_bridge' : null),
  clientId: e.clientId,
  oauthOnly: e.support == MailSupport.oauth,
  companionOnly: e.support == MailSupport.bridge,
  unsupported: e.support == MailSupport.notSupported,
  note: e.note.isEmpty ? null : e.note,
);

DetectedMail? builtinFor(String domain) {
  final e = mailProviderForDomain(domain);
  // Gmail accepts App Passwords too, so it is NOT oauth-only for the password form.
  if (e == null) return null;
  final d = detectedFromEntry(e);
  return e.id == 'gmail'
      ? DetectedMail(
          imapHost: d.imapHost,
          smtpHost: d.smtpHost,
          source: d.source,
          profileId: d.profileId,
          clientId: d.clientId,
          note: d.note,
        )
      : d;
}

/// Display names for the account-switcher "clients" (from the catalog).
String clientLabel(String clientId) =>
    mailCatalog.where((e) => e.clientId == clientId).firstOrNull?.clientName ??
    'Other';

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
