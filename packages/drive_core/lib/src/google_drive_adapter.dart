import 'dart:convert';
import 'dart:typed_data';

import 'package:aethryon_capability/aethryon_capability.dart';
import 'package:aethryon_net/aethryon_net.dart';
import 'package:http/http.dart' as http;

import 'adapter.dart';
import 'capabilities_manifest.dart';
import 'chunk_planner.dart';
import 'http_util.dart';
import 'models.dart';
import 'resumable.dart';

const _folderMime = 'application/vnd.google-apps.folder';

/// Google Drive REST v3. BLIND-WRITTEN from general knowledge of the public API (no official page was
/// read in this project): use Accounts > self-test on a real account to verify it. Capabilities are
/// `partial` (never `full`) until that passes.
class GoogleDriveAdapter implements StorageAdapter, ResumableUploader {
  final Future<String> Function(String accountId) accessToken;
  final http.Client _client;
  final RetryPolicy retryPolicy;
  final CapabilityRegistry _registry = buildDriveRegistry();
  static const _host = 'www.googleapis.com';
  static const singleUploadLimit = 5 * 1024 * 1024;
  static const _fields =
      'id,name,mimeType,size,modifiedTime,md5Checksum,parents';

  GoogleDriveAdapter({
    required this.accessToken,
    http.Client? client,
    this.retryPolicy = const RetryPolicy(),
  }) : _client = client ?? http.Client();

  @override
  String get providerId => 'google_drive';
  @override
  Capability capability(String feature) =>
      _registry.lookup(providerId, feature);

  /// Drive ids are [A-Za-z0-9_-]; anything else could break out of the `q` filter, so it is refused.
  String _id(String id) {
    final v = id == '/' ? 'root' : id;
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(v))
      throw ArgumentError('invalid Drive id');
    return v;
  }

  Future<http.Response> _call(
    String acc,
    String method,
    Uri uri, {
    Object? json,
    List<int>? bytes,
    Map<String, String>? headers,
  }) async {
    final token = await accessToken(acc);
    return sendBuffered(_client, retryPolicy, () {
      final q = http.Request(method, uri)
        ..headers['Authorization'] = 'Bearer $token';
      headers?.forEach((k, v) => q.headers[k] = v);
      if (json != null) {
        q.headers['Content-Type'] = 'application/json';
        q.body = jsonEncode(json);
      } else if (bytes != null) {
        q.bodyBytes = bytes;
      }
      return q;
    });
  }

  Map<String, dynamic> _obj(http.Response r) => r.body.isEmpty
      ? <String, dynamic>{}
      : jsonDecode(r.body) as Map<String, dynamic>;

  RemoteNode _node(String acc, Map<String, dynamic> f) => RemoteNode(
    accountId: acc,
    id: f['id'] as String,
    parentId: ((f['parents'] as List?)?.cast<String>().firstOrNull),
    name: f['name'] as String,
    isFolder: f['mimeType'] == _folderMime,
    size: int.tryParse('${f['size'] ?? ''}'),
    modifiedUtc: DateTime.tryParse((f['modifiedTime'] ?? '') as String)
        ?.toUtc(),
    etag: f['md5Checksum'] as String?,
  );

  @override
  Future<Page<RemoteNode>> listChildren(
    String accountId,
    String parentId, {
    String? cursor,
  }) async {
    final uri = Uri.https(_host, '/drive/v3/files', {
      'q': "'${_id(parentId)}' in parents and trashed=false",
      'fields': 'nextPageToken,files($_fields)',
      'pageSize': '200',
      'orderBy': 'folder,name',
      if (cursor != null) 'pageToken': cursor,
    });
    final j = _obj(await _call(accountId, 'GET', uri));
    final files = ((j['files'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    return Page([
      for (final f in files) _node(accountId, f),
    ], nextCursor: j['nextPageToken'] as String?);
  }

  @override
  Future<RemoteNode> metadata(String accountId, String id) async => _node(
    accountId,
    _obj(
      await _call(
        accountId,
        'GET',
        Uri.https(_host, '/drive/v3/files/${_id(id)}', {'fields': _fields}),
      ),
    ),
  );

  @override
  Stream<List<int>> download(
    String accountId,
    String id, {
    int? start,
    int? endInclusive,
  }) async* {
    final fid = _id(id);
    final meta = _obj(
      await _call(
        accountId,
        'GET',
        Uri.https(_host, '/drive/v3/files/$fid', {'fields': 'mimeType'}),
      ),
    );
    final mime = (meta['mimeType'] as String?) ?? '';
    final native =
        mime.startsWith('application/vnd.google-apps.') &&
        mime != _folderMime; // Docs/Sheets: export as PDF
    final uri = native
        ? Uri.https(_host, '/drive/v3/files/$fid/export', {
            'mimeType': 'application/pdf',
          })
        : Uri.https(_host, '/drive/v3/files/$fid', {'alt': 'media'});
    final token = await accessToken(accountId);
    final req = http.Request('GET', uri)
      ..headers['Authorization'] = 'Bearer $token';
    if (start != null && !native)
      req.headers['Range'] = 'bytes=$start-${endInclusive ?? ''}';
    final resp = await sendStreaming(_client, req);
    yield* resp.stream;
  }

  @override
  Future<RemoteNode> upload(
    String accountId,
    String parentId,
    String name,
    Stream<List<int>> data,
    int length,
  ) async {
    if (length > singleUploadLimit)
      throw ArgumentError(
        'file too large for single upload; use the resumable path',
      );
    final content = <int>[];
    await for (final c in data) {
      content.addAll(c);
    }
    final boundary = 'aethryon${DateTime.now().microsecondsSinceEpoch}';
    final meta = jsonEncode({
      'name': name,
      'parents': [_id(parentId)],
    });
    final b = BytesBuilder()
      ..add(
        utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'
          '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n',
        ),
      )
      ..add(content)
      ..add(utf8.encode('\r\n--$boundary--'));
    final r = await _call(
      accountId,
      'POST',
      Uri.https(_host, '/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': _fields,
      }),
      bytes: b.toBytes(),
      headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
    );
    return _node(accountId, _obj(r));
  }

  @override
  Future<void> mkdir(String accountId, String parentId, String name) async {
    await _call(
      accountId,
      'POST',
      Uri.https(_host, '/drive/v3/files', {'fields': _fields}),
      json: {
        'name': name,
        'mimeType': _folderMime,
        'parents': [_id(parentId)],
      },
    );
  }

  @override
  Future<void> move(
    String accountId,
    String id,
    String newParentId,
    String newName,
  ) async {
    final fid = _id(id);
    final cur = _obj(
      await _call(
        accountId,
        'GET',
        Uri.https(_host, '/drive/v3/files/$fid', {'fields': 'parents'}),
      ),
    );
    final old = ((cur['parents'] as List?) ?? const []).cast<String>().join(
      ',',
    );
    await _call(
      accountId,
      'PATCH',
      Uri.https(_host, '/drive/v3/files/$fid', {
        'addParents': _id(newParentId),
        if (old.isNotEmpty) 'removeParents': old,
        'fields': _fields,
      }),
      json: {'name': newName},
    );
  }

  /// Recoverable (Drive trash), unlike [permanentDelete].
  @override
  Future<void> trash(String accountId, String id) async {
    await _call(
      accountId,
      'PATCH',
      Uri.https(_host, '/drive/v3/files/${_id(id)}', {'fields': 'id'}),
      json: {'trashed': true},
    );
  }

  @override
  Future<void> permanentDelete(String accountId, String id) async {
    await _call(
      accountId,
      'DELETE',
      Uri.https(_host, '/drive/v3/files/${_id(id)}'),
    );
  }

  @override
  Future<QuotaInfo> quota(String accountId) async {
    final j = _obj(
      await _call(
        accountId,
        'GET',
        Uri.https(_host, '/drive/v3/about', {'fields': 'storageQuota'}),
      ),
    );
    final q = (j['storageQuota'] as Map?)?.cast<String, dynamic>() ?? const {};
    return QuotaInfo(
      usedBytes: int.tryParse('${q['usage'] ?? ''}'),
      totalBytes: int.tryParse('${q['limit'] ?? ''}'),
    );
  }

  // ---- resumable upload ----
  @override
  ChunkConstraint get constraint => const ChunkConstraint(
    multipleOf: 262144,
    minChunk: 262144,
    maxChunk: 32 * 1024 * 1024,
  );

  @override
  Future<ResumableSession> begin(
    String accountId,
    String parentId,
    String name,
    int totalBytes,
  ) async {
    if (totalBytes == 0) {
      return _DoneSession(
        await upload(accountId, parentId, name, const Stream.empty(), 0),
      );
    }
    final r = await _call(
      accountId,
      'POST',
      Uri.https(_host, '/upload/drive/v3/files', {
        'uploadType': 'resumable',
        'fields': _fields,
      }),
      json: {
        'name': name,
        'parents': [_id(parentId)],
      },
      headers: {'X-Upload-Content-Length': '$totalBytes'},
    );
    final loc = r.headers['location'];
    if (loc == null || !loc.startsWith('https://'))
      throw StateError('no upload session');
    return _GoogleSession(this, accountId, loc, totalBytes);
  }
}

class _DoneSession implements ResumableSession {
  final RemoteNode _node;
  _DoneSession(this._node);
  @override
  String get ref => 'done';
  @override
  Future<int> confirmedOffset() async => 0;
  @override
  Future<void> putChunk(
    ChunkRange range,
    List<int> bytes, {
    required int total,
  }) async {}
  @override
  Future<RemoteNode> finish() async => _node;
}

class _GoogleSession implements ResumableSession {
  final GoogleDriveAdapter _o;
  final String _acc;
  final String _url;
  final int _total;
  Map<String, dynamic>? _final;
  _GoogleSession(this._o, this._acc, this._url, this._total);

  @override
  String get ref => _url;

  http.Request _put(Map<String, String> headers, List<int> body) =>
      http.Request('PUT', Uri.parse(_url))
        ..followRedirects =
            false // 308 "resume incomplete" is NOT a redirect
        ..headers.addAll(
          headers,
        ) // the session URL is pre-authorised: no bearer token
        ..bodyBytes = body;

  @override
  Future<int> confirmedOffset() async {
    final r = await sendBuffered(
      _o._client,
      _o.retryPolicy,
      () => _put({'Content-Range': 'bytes */$_total'}, const []),
    );
    if (r.statusCode == 200 || r.statusCode == 201) {
      _final = _o._obj(r);
      return _total;
    }
    final range = r.headers['range']; // "bytes=0-N"
    final m = range == null ? null : RegExp(r'bytes=0-(\d+)').firstMatch(range);
    return m == null ? 0 : int.parse(m[1]!) + 1;
  }

  @override
  Future<void> putChunk(
    ChunkRange range,
    List<int> bytes, {
    required int total,
  }) async {
    final r = await sendBuffered(
      _o._client,
      _o.retryPolicy,
      () => _put({
        'Content-Range': 'bytes ${range.start}-${range.endInclusive}/$total',
      }, bytes),
    );
    if (r.statusCode == 200 || r.statusCode == 201) _final = _o._obj(r);
  }

  @override
  Future<RemoteNode> finish() async {
    final f = _final;
    if (f == null)
      throw StateError(
        'upload not complete: server did not return the final file',
      );
    return _o._node(_acc, f);
  }
}
