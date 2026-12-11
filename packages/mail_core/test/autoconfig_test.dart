import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_core/mail_core.dart';
import 'package:test/test.dart';

const ispdb = '''<?xml version="1.0"?>
<clientConfig version="1.1"><emailProvider id="example.org">
 <incomingServer type="imap"><hostname>mail.example.org</hostname><port>993</port><socketType>SSL</socketType><username>%EMAILADDRESS%</username></incomingServer>
 <incomingServer type="pop3"><hostname>pop.example.org</hostname><port>995</port><socketType>SSL</socketType></incomingServer>
 <outgoingServer type="smtp"><hostname>smtp.example.org</hostname><port>587</port><socketType>STARTTLS</socketType></outgoingServer>
</emailProvider></clientConfig>''';

void main() {
  test('domainOf validates and lower-cases', () {
    expect(domainOf(' Me@Gmail.COM '), 'gmail.com');
    for (final bad in [
      '',
      'nobody',
      '@x.com',
      'a@',
      'a@b',
      'a@x.y',
      'a@x..com',
      'a@-x.com',
    ]) {
      expect(domainOf(bad), isNull, reason: bad);
    }
  });

  test('well-known providers are detected without any network call and carry a client id', () async {
    var calls = 0;
    final c = MockClient((_) async {
      calls++;
      return http.Response('', 500);
    });
    final g = (await detectMailSettings('me@gmail.com', client: c))!;
    expect(
      [g.imapHost, g.profileId, g.clientId],
      ['imap.gmail.com', 'gmail', 'google'],
    );
    expect(g.note, contains('Continue with Google'));
    final i = (await detectMailSettings('me@icloud.com', client: c))!;
    expect(
      [i.smtpHost, i.smtpPort, i.smtpSsl, i.clientId],
      ['smtp.mail.me.com', 587, false, 'icloud'],
    );
    expect(
      (await detectMailSettings('me@yahoo.com', client: c))!.clientId,
      'yahoo',
    );
    final o = (await detectMailSettings('me@hotmail.com', client: c))!;
    expect([o.oauthOnly, o.clientId], [true, 'microsoft']);
    expect(
      (await detectMailSettings('me@proton.me', client: c))!.companionOnly,
      isTrue,
    );
    expect(calls, 0);
    expect(
      [
        clientLabel('google'),
        clientLabel('yahoo'),
        clientLabel('icloud'),
        clientLabel('whatever'),
      ],
      ['Google', 'Yahoo', 'iCloud', 'Other'],
    );
  });

  test(
    'unknown domain: Mozilla ISP database is consulted with ONLY the domain',
    () async {
      Uri? seen;
      final c = MockClient((req) async {
        seen = req.url;
        return http.Response(ispdb, 200);
      });
      final d = (await detectMailSettings('me@example.org', client: c))!;
      expect(
        seen.toString(),
        'https://autoconfig.thunderbird.net/v1.1/example.org',
      );
      expect(seen!.query, isEmpty);
      expect(
        [d.imapHost, d.imapPort, d.smtpHost, d.smtpPort, d.smtpSsl, d.source],
        [
          'mail.example.org',
          993,
          'smtp.example.org',
          587,
          false,
          DetectionSource.ispdb,
        ],
      );
    },
  );

  test('falls back to a labelled guess on 404, network errors, junk XML or non-SSL IMAP', () async {
    final starttlsImap = ispdb.replaceFirst(
      '<socketType>SSL</socketType><username>',
      '<socketType>STARTTLS</socketType><username>',
    );
    for (final c in <http.Client>[
      MockClient((_) async => http.Response('', 404)),
      MockClient((_) async => throw StateError('offline')),
      MockClient((_) async => http.Response('<not xml', 200)),
      MockClient((_) async => http.Response(starttlsImap, 200)),
    ]) {
      final d = (await detectMailSettings('me@example.org', client: c))!;
      expect(d.source, DetectionSource.guess);
      expect(
        [d.imapHost, d.smtpHost],
        ['imap.example.org', 'smtp.example.org'],
      );
      expect(d.note, contains('guess'));
    }
    expect(
      (await detectMailSettings('me@example.org'))!.source,
      DetectionSource.guess,
    );
  });

  test(
    'invalid addresses detect nothing and never reach the network',
    () async {
      var calls = 0;
      final c = MockClient((_) async {
        calls++;
        return http.Response(ispdb, 200);
      });
      expect(await detectMailSettings('nobody', client: c), isNull);
      expect(await detectMailSettings('a@b', client: c), isNull);
      expect(calls, 0);
    },
  );

  test('parseIspdb needs both IMAP and SMTP', () {
    expect(parseIspdb(ispdb), isNotNull);
    expect(parseIspdb('<clientConfig></clientConfig>'), isNull);
  });
}
