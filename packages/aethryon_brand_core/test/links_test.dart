import 'dart:convert';

import 'package:aethryon_brand_core/aethryon_brand_core.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class MemStore implements SecureStore {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
  @override
  Future<void> delete(String key) async => m.remove(key);
}

class RecordingOpener implements UrlOpener {
  final opened = <Uri>[];
  bool fail = false;
  @override
  Future<void> open(Uri url) async {
    if (fail) throw StateError('no browser');
    opened.add(url);
  }
}

LinkConfigService svc(
  MemStore s,
  http.Client c, {
  String base = 'https://aus.example',
  DateTime Function()? now,
  Duration ttl = const Duration(hours: 6),
}) => LinkConfigService(
  cache: JsonSettings(s, 'links'),
  client: c,
  baseUrl: base,
  now: now,
  ttl: ttl,
);

Map<String, Object?> doc({
  int v = 2,
  String g = 'https://new.example/contact',
  String sup = 'https://new.example/help',
  Map<String, Object?> extra = const {},
}) => {
  'schema_version': 1,
  'config_version': v,
  'links': {'get_in_touch_url': g, 'support_url': sup},
  'updated_at': '2026-11-24T10:00:00Z',
  ...extra,
};

http.Response ok(Object body, {String etag = '"links-v2"'}) =>
    http.Response(jsonEncode(body), 200, headers: {'etag': etag});

void main() {
  test('defaults are the documented fallbacks; the AUS base url is the owner-provided server', () {
    expect(
      defaultLinks.getInTouchUrl,
      'https://aethryon-labs.sh010.workers.dev/',
    );
    expect(
      defaultLinks.supportUrl,
      'https://aethryon-labs.sh010.workers.dev/support/',
    );
    expect(
      defaultAusBaseUrl,
      'https://aus-update-server.anfat-ahmed.workers.dev',
    );
    expect(isSafeHttpsUrl(defaultAusBaseUrl), isTrue);
    expect(
      svc(MemStore(), MockClient((_) async => http.Response('', 500))).links,
      defaultLinks,
    );
  });

  test('isSafeHttpsUrl: https + public host only', () {
    for (final good in [
      'https://a.example',
      'https://a.example/p?q=1',
      ' https://a.example/x ',
      'https://8.8.8.8/x',
    ]) {
      expect(isSafeHttpsUrl(good), isTrue, reason: good);
    }
    for (final bad in [
      null,
      '',
      'http://a.example',
      'javascript:alert(1)',
      'file:///etc/passwd',
      'intent://x#Intent;end',
      'https://user:pw@a.example',
      'https://',
      'https://a b.example',
      'mailto:a@b.c',
      '//a.example',
      'https://${'a' * 2100}.example',
      'https://localhost/x',
      'https://127.0.0.1/',
      'https://10.0.0.5/',
      'https://192.168.1.2/',
      'https://172.20.0.1/',
      'https://169.254.1.1/',
      'https://intranet/',
      'https://printer.local/',
      'https://svc.internal/',
      'https://[::1]/',
    ]) {
      expect(isSafeHttpsUrl(bad), isFalse, reason: '$bad');
    }
  });

  test(
    'a valid document replaces BOTH urls, stores version+etag, and notifies',
    () async {
      final store = MemStore();
      final s = svc(
        store,
        MockClient((req) async {
          expect(req.url.toString(), 'https://aus.example/v1/links');
          expect(req.headers.containsKey('If-None-Match'), isFalse);
          return ok(doc());
        }),
      );
      await s.init();
      final seen = <AppLinks>[];
      s.changes.listen(seen.add);
      expect(await s.refresh(), isTrue);
      expect(s.links.getInTouchUrl, 'https://new.example/contact');
      expect(s.links.supportUrl, 'https://new.example/help');
      expect(s.configVersion, 2);
      await Future<void>.delayed(Duration.zero);
      expect(seen.single, s.links);
      final saved = jsonDecode(store.m['links']!) as Map<String, dynamic>;
      expect(saved['configVersion'], 2);
      expect(saved['etag'], '"links-v2"');
    },
  );

  test('unknown extra fields are ignored (schema can grow)', () async {
    final s = svc(
      MemStore(),
      MockClient(
        (_) async => ok(
          doc(
            extra: {
              'future_field': {'a': 1},
              'links2': [],
            },
          ),
        ),
      ),
    );
    expect(await s.refresh(), isTrue);
    expect(s.links.supportUrl, 'https://new.example/help');
  });

  test('contract rule 3: wrong schema, bad/lower version, or ANY invalid url rejects the WHOLE document', () async {
    final bad = <Map<String, Object?>>[
      {...doc(), 'schema_version': 2},
      {...doc(), 'schema_version': '1'},
      {...doc(), 'config_version': 0},
      {...doc(), 'config_version': '2'},
      {...doc(), 'config_version': 2.5},
      doc(g: 'javascript:alert(1)'),
      doc(sup: 'http://insecure.example'),
      doc(g: 'https://user:pw@a.example'),
      doc(sup: 'https://localhost/help'),
      {'schema_version': 1, 'config_version': 2},
      {
        'schema_version': 1,
        'config_version': 2,
        'links': {'get_in_touch_url': 'https://ok.example'},
      },
    ];
    for (final d in bad) {
      final s = svc(MemStore(), MockClient((_) async => ok(d)));
      expect(await s.refresh(), isFalse, reason: jsonEncode(d));
      expect(s.links, defaultLinks);
    }
  });

  test(
    'a LOWER config_version is rejected, an equal one is accepted',
    () async {
      var body = doc(v: 5);
      final s = svc(
        MemStore(),
        MockClient((_) async => ok(body)),
        ttl: Duration.zero,
      );
      await s.refresh();
      expect(s.configVersion, 5);
      body = doc(
        v: 4,
        g: 'https://old.example/c',
        sup: 'https://old.example/s',
      );
      expect(await s.refresh(), isFalse);
      expect(s.links.supportUrl, 'https://new.example/help');
      body = doc(
        v: 5,
        g: 'https://same.example/c',
        sup: 'https://same.example/s',
      );
      expect(await s.refresh(), isTrue);
      expect(s.links.supportUrl, 'https://same.example/s');
    },
  );

  test('conditional requests: If-None-Match is sent, 304 keeps the copy and restarts the 6 h clock', () async {
    var t = DateTime.utc(2026);
    final sent = <String?>[];
    final s = svc(
      MemStore(),
      MockClient((req) async {
        sent.add(req.headers['If-None-Match']);
        return sent.length == 1 ? ok(doc()) : http.Response('', 304);
      }),
      now: () => t,
    );
    await s.refresh();
    t = t.add(const Duration(hours: 7));
    expect(await s.refresh(), isFalse);
    expect(sent, [null, '"links-v2"']);
    expect(s.links.supportUrl, 'https://new.example/help');
    t = t.add(const Duration(hours: 1));
    await s.refresh();
    expect(sent.length, 2);
  });

  test('bodies over 8 KiB, malformed JSON, non-200 and exceptions keep the current links', () async {
    final big = jsonEncode({...doc(), 'pad': 'x' * (9 * 1024)});
    for (final c in <http.Client>[
      MockClient((_) async => http.Response(big, 200)),
      MockClient((_) async => http.Response('not json', 200)),
      MockClient((_) async => http.Response('{}', 500)),
      MockClient((_) async => throw StateError('offline')),
      MockClient((_) async => http.Response('[1,2]', 200)),
    ]) {
      final s = svc(MemStore(), c);
      expect(await s.refresh(), isFalse);
      expect(s.links, defaultLinks);
    }
  });

  test(
    'cache survives a restart, works offline, and keeps version/etag',
    () async {
      final store = MemStore();
      await svc(store, MockClient((_) async => ok(doc(v: 3)))).refresh();
      final sent = <String?>[];
      final second = svc(
        store,
        MockClient((req) async {
          sent.add(req.headers['If-None-Match']);
          throw StateError('offline');
        }),
      );
      await second.init();
      expect(second.links.supportUrl, 'https://new.example/help');
      expect(second.configVersion, 3);
      await second.refresh(force: true);
      expect(sent.single, '"links-v2"');
      expect(second.links.supportUrl, 'https://new.example/help');
    },
  );

  test('a corrupted cache falls back to defaults without throwing', () async {
    final store = MemStore()
      ..m['links'] = jsonEncode({
        'getInTouchUrl': 5,
        'supportUrl': 'http://insecure.example',
        'configVersion': 'x',
      });
    final s = svc(store, MockClient((_) async => http.Response('', 500)));
    await s.init();
    expect(s.links, defaultLinks);
    expect(s.configVersion, 0);
  });

  test('requests are throttled by the ttl; force bypasses it', () async {
    var calls = 0;
    var t = DateTime.utc(2026);
    final s = svc(
      MemStore(),
      MockClient((_) async {
        calls++;
        return ok(doc(v: calls));
      }),
      now: () => t,
    );
    await s.refresh();
    await s.refresh();
    expect(calls, 1);
    t = t.add(const Duration(hours: 7));
    await s.refresh();
    expect(calls, 2);
    await s.refresh(force: true);
    expect(calls, 3);
  });

  test(
    'no AUS base url (or an insecure one) means no network at all',
    () async {
      var calls = 0;
      final c = MockClient((_) async {
        calls++;
        return ok(doc());
      });
      expect(await svc(MemStore(), c, base: '').refresh(), isFalse);
      expect(
        await svc(MemStore(), c, base: 'http://aus.example').refresh(),
        isFalse,
      );
      expect(calls, 0);
    },
  );

  test('openLink opens safe urls only and never throws', () async {
    final o = RecordingOpener();
    expect(await openLink(o, 'https://ok.example/x'), isTrue);
    expect(await openLink(o, 'javascript:alert(1)'), isFalse);
    expect(await openLink(o, 'http://insecure.example'), isFalse);
    expect(await openLink(o, 'https://localhost/x'), isFalse);
    expect(o.opened.length, 1);
    o.fail = true;
    expect(await openLink(o, 'https://ok.example/x'), isFalse);
  });

  test('credits keep the organisation and the developer separate', () {
    expect(aethryonCredits.organization, 'Aethryon Labs');
    expect(aethryonCredits.developers, ['Md. Shakil Hossain']);
    expect(const AppVersion('1.2.3', '45').display, '1.2.3 (45)');
  });
}
