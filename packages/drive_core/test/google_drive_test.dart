import 'dart:convert';

import 'package:aethryon_net/aethryon_net.dart';
import 'package:drive_core/drive_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const fast = RetryPolicy(
  baseDelay: Duration(milliseconds: 1),
  maxDelay: Duration(milliseconds: 2),
);
GoogleDriveAdapter gd(MockClient c) => GoogleDriveAdapter(
  accessToken: (_) async => 'TOK',
  client: c,
  retryPolicy: fast,
);
http.Response j(Object o, [int code = 200]) =>
    http.Response(jsonEncode(o), code);

void main() {
  test('list: root maps to "root", filter excludes trash, string sizes and folders parse, nextPageToken is the cursor', () async {
    late http.Request req;
    final a = gd(
      MockClient((r) async {
        req = r;
        return j({
          'nextPageToken': 'PT',
          'files': [
            {
              'id': 'f1',
              'name': 'Docs',
              'mimeType': 'application/vnd.google-apps.folder',
              'parents': ['root'],
            },
            {
              'id': 'f2',
              'name': 'a.txt',
              'mimeType': 'text/plain',
              'size': '1234',
              'modifiedTime': '2026-01-02T03:04:05Z',
              'md5Checksum': 'abc',
              'parents': ['root'],
            },
          ],
        });
      }),
    );
    final p = await a.listChildren('acc', '/');
    expect(req.url.host, 'www.googleapis.com');
    expect(req.url.path, '/drive/v3/files');
    expect(req.url.queryParameters['q'], "'root' in parents and trashed=false");
    expect(req.headers['Authorization'], 'Bearer TOK');
    expect(p.items[0].isFolder, isTrue);
    expect(p.items[1].size, 1234);
    expect(p.items[1].modifiedUtc, DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(p.nextCursor, 'PT');
    await a.listChildren('acc', 'abc123', cursor: 'PT');
    expect(req.url.queryParameters['pageToken'], 'PT');
    expect(
      req.url.queryParameters['q'],
      "'abc123' in parents and trashed=false",
    );
  });

  test('ids that could break out of the query filter are refused before any request', () async {
    var calls = 0;
    final a = gd(
      MockClient((_) async {
        calls++;
        return j({});
      }),
    );
    for (final bad in ["x' or '1'='1", 'a b', '', '../x', "a'"]) {
      await expectLater(
        a.listChildren('acc', bad),
        throwsArgumentError,
        reason: bad,
      );
    }
    expect(calls, 0);
  });

  test(
    'download: media for files (with Range), PDF export for Google-native docs',
    () async {
      final urls = <String>[];
      var mime = 'text/plain';
      final a = gd(
        MockClient((r) async {
          urls.add('${r.url.path}?${r.url.query}');
          if (r.url.queryParameters.containsKey('fields'))
            return j({'mimeType': mime});
          return http.Response.bytes([
            1,
            2,
            3,
          ], r.headers.containsKey('Range') ? 206 : 200);
        }),
      );
      final got = await a
          .download('acc', 'f9', start: 5, endInclusive: 7)
          .expand((e) => e)
          .toList();
      expect(got, [1, 2, 3]);
      expect(urls.last, contains('alt=media'));
      mime = 'application/vnd.google-apps.document';
      await a.download('acc', 'f9').expand((e) => e).toList();
      expect(urls.last, contains('/export'));
      expect(urls.last, contains('mimeType=application%2Fpdf'));
    },
  );

  test(
    'multipart upload sends metadata (name+parent) and the exact bytes',
    () async {
      late http.Request req;
      final a = gd(
        MockClient((r) async {
          req = r;
          return j({
            'id': 'n1',
            'name': 'a.bin',
            'mimeType': 'application/octet-stream',
            'size': '3',
          });
        }),
      );
      final n = await a.upload('acc', '/', 'a.bin', Stream.value([7, 8, 9]), 3);
      expect(n.id, 'n1');
      expect(req.url.queryParameters['uploadType'], 'multipart');
      expect(
        req.headers['Content-Type'],
        startsWith('multipart/related; boundary='),
      );
      final body = latin1.decode(req.bodyBytes);
      expect(body, contains('"name":"a.bin"'));
      expect(body, contains('"parents":["root"]'));
      expect(
        body,
        contains(
          'Content-Type: application/octet-stream\r\n\r\n\x07\x08\x09\r\n--',
        ),
      );
    },
  );

  test('mkdir, trash (recoverable), delete and move use the right verbs and parameters', () async {
    final calls = <String>[];
    final bodies = <String>[];
    final a = gd(
      MockClient((r) async {
        calls.add('${r.method} ${r.url.path}');
        bodies.add(r.body);
        return j({'id': 'x', 'name': 'n', 'mimeType': 'text/plain'});
      }),
    );
    await a.mkdir('acc', '/', 'New');
    expect(jsonDecode(bodies.last), {
      'name': 'New',
      'mimeType': 'application/vnd.google-apps.folder',
      'parents': ['root'],
    });
    await a.trash('acc', 'f1');
    expect(calls.last, 'PATCH /drive/v3/files/f1');
    expect(jsonDecode(bodies.last), {'trashed': true});
    await a.permanentDelete('acc', 'f1');
    expect(calls.last, 'DELETE /drive/v3/files/f1');
    late Uri moved;
    final b = gd(
      MockClient((r) async {
        if (r.method == 'GET')
          return j({
            'parents': ['oldP'],
          });
        moved = r.url;
        return j({'id': 'x', 'name': 'n', 'mimeType': 'text/plain'});
      }),
    );
    await b.move('acc', 'f1', 'newP', 'renamed');
    expect(moved.queryParameters['addParents'], 'newP');
    expect(moved.queryParameters['removeParents'], 'oldP');
  });

  test(
    'quota parses string numbers; unlimited accounts have no limit',
    () async {
      final a = gd(
        MockClient(
          (_) async => j({
            'storageQuota': {'usage': '500', 'limit': '2000'},
          }),
        ),
      );
      final q = await a.quota('acc');
      expect([q.usedBytes, q.totalBytes], [500, 2000]);
      final b = gd(
        MockClient(
          (_) async => j({
            'storageQuota': {'usage': '5'},
          }),
        ),
      );
      expect((await b.quota('acc')).totalBytes, isNull);
    },
  );

  test('resumable upload: 256 KiB chunks, 308 = continue, final 200 returns the file; no bearer on the session URL', () async {
    final puts = <http.Request>[];
    final a = gd(
      MockClient((r) async {
        if (r.url.path.startsWith('/upload') && r.method == 'POST') {
          expect(r.headers['X-Upload-Content-Length'], '600000');
          return http.Response(
            '',
            200,
            headers: {
              'location': 'https://www.googleapis.com/upload/drive/v3/files?upload_id=U1',
            },
          );
        }
        final cr = r.headers['Content-Range']!;
        if (cr.startsWith('bytes */'))
          return http.Response(
            '',
            308,
          ); // status query of a fresh session: nothing received yet
        puts.add(r);
        return cr.contains('524288-599999')
            ? j({
                'id': 'big',
                'name': 'big.bin',
                'mimeType': 'application/octet-stream',
                'size': '600000',
              })
            : http.Response(
                '',
                308,
                headers: {'range': 'bytes=0-${cr.split('-')[1].split('/')[0]}'},
              );
      }),
    );
    final node = await TransferRunner().upload(
      uploader: a,
      source: MemorySource(List.filled(600000, 1)),
      accountId: 'acc',
      parentId: '/',
      name: 'big.bin',
      preferredChunk: 262144,
    );
    expect(node.id, 'big');
    expect(puts.map((r) => r.headers['Content-Range']), [
      'bytes 0-262143/600000',
      'bytes 262144-524287/600000',
      'bytes 524288-599999/600000',
    ]);
    expect(puts.every((r) => !r.headers.containsKey('Authorization')), isTrue);
  });

  test('resumable: confirmed offset comes from the Range header; an empty file needs no chunks', () async {
    final a = gd(
      MockClient((r) async {
        if (r.method == 'POST' && r.url.path.startsWith('/upload')) {
          return r.url.queryParameters['uploadType'] == 'multipart'
              ? j({
                  'id': 'e',
                  'name': 'e',
                  'mimeType': 'text/plain',
                  'size': '0',
                })
              : http.Response(
                  '',
                  200,
                  headers: {
                    'location': 'https://www.googleapis.com/upload/drive/v3/files?upload_id=U2',
                  },
                );
        }
        return http.Response('', 308, headers: {'range': 'bytes=0-524287'});
      }),
    );
    final s = await a.begin('acc', '/', 'x', 1000000);
    expect(await s.confirmedOffset(), 524288);
    final empty = await TransferRunner().upload(
      uploader: a,
      source: MemorySource([]),
      accountId: 'acc',
      parentId: '/',
      name: 'e',
    );
    expect(empty.id, 'e');
  });

  test('capabilities are partial (never full) and trash is enabled', () {
    final a = gd(MockClient((_) async => j({})));
    expect(a.capability(DriveFeature.trash).enabledInUi, isTrue);
    expect(a.capability(DriveFeature.share).enabledInUi, isFalse);
    for (final f in [
      DriveFeature.browse,
      DriveFeature.upload,
      DriveFeature.resumableUpload,
    ]) {
      expect(a.capability(f).status.name, 'partial');
    }
  });

  test('normalizeWebDavUrl: bare server = Nextcloud; explicit path kept; http refused', () {
    expect(
      normalizeWebDavUrl('cloud.example.com', 'me'),
      'https://cloud.example.com/remote.php/dav/files/me/',
    );
    expect(
      normalizeWebDavUrl(' https://cloud.example.com/ ', 'a b'),
      'https://cloud.example.com/remote.php/dav/files/a%20b/',
    );
    expect(
      normalizeWebDavUrl('https://dav.example.com/webdav', 'me'),
      'https://dav.example.com/webdav/',
    );
    expect(normalizeWebDavUrl('http://cloud.example.com', 'me'), isNull);
    expect(
      normalizeWebDavUrl('http://localhost:8081', 'me'),
      'http://localhost:8081/remote.php/dav/files/me/',
    );
    expect(normalizeWebDavUrl('', 'me'), isNull);
    expect(normalizeWebDavUrl('cloud.example.com', ''), isNull);
  });
}
