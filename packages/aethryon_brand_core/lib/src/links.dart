import 'dart:async';
import 'dart:convert';

import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:http/http.dart' as http;

class AppLinks {
  final String getInTouchUrl;
  final String supportUrl;
  const AppLinks({required this.getInTouchUrl, required this.supportUrl});
  @override
  bool operator ==(Object o) =>
      o is AppLinks &&
      o.getInTouchUrl == getInTouchUrl &&
      o.supportUrl == supportUrl;
  @override
  int get hashCode => Object.hash(getInTouchUrl, supportUrl);
}

/// Last-resort defaults compiled into the app (rule 1 of docs/central-links.md).
const defaultLinks = AppLinks(
  getInTouchUrl: 'https://aethryon-labs.sh010.workers.dev/',
  supportUrl: 'https://aethryon-labs.sh010.workers.dev/support/',
);

/// The AUS server that publishes the central links and receives feedback.
const defaultAusBaseUrl = 'https://aus-update-server.anfat-ahmed.workers.dev';

/// A host the public internet can reach: not localhost, not an IP in a private/loopback/link-local
/// range, not a single-label or .local/.internal name.
bool isPublicHost(String host) {
  final h = host.toLowerCase();
  if (h.isEmpty ||
      h == 'localhost' ||
      h.endsWith('.local') ||
      h.endsWith('.internal') ||
      h.endsWith('.localhost'))
    return false;
  if (!h.contains('.') && !h.contains(':')) return false;
  final v4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
      .firstMatch(h);
  if (v4 != null) {
    final a = int.parse(v4[1]!), b = int.parse(v4[2]!);
    if (a == 10 || a == 127 || a == 0 || a >= 224) return false;
    if (a == 172 && b >= 16 && b <= 31) return false;
    if (a == 192 && b == 168) return false;
    if (a == 169 && b == 254) return false;
    if (a == 100 && b >= 64 && b <= 127) return false;
  }
  if (h.contains(':')) return false; // IPv6 literals are not accepted
  return true;
}

/// https only; public host; no embedded credentials; no whitespace; bounded length.
bool isSafeHttpsUrl(String? s) {
  if (s == null) return false;
  final t = s.trim();
  if (t.isEmpty || t.length > 2048 || RegExp(r'\s').hasMatch(t)) return false;
  final u = Uri.tryParse(t);
  return u != null &&
      u.scheme == 'https' &&
      u.host.isNotEmpty &&
      u.userInfo.isEmpty &&
      isPublicHost(u.host);
}

class LinkDocument {
  final int configVersion;
  final AppLinks links;
  const LinkDocument(this.configVersion, this.links);
}

/// Parses {"schema_version":1,"config_version":N,"links":{"get_in_touch_url":..,"support_url":..},..}.
/// ALL-OR-NOTHING (contract rule 3): schema_version must be 1, config_version an integer >= 1 and
/// >= [storedVersion], and BOTH urls valid. Unknown extra fields are ignored. Returns null otherwise.
LinkDocument? parseLinkDocument(Object? json, {int storedVersion = 0}) {
  if (json is! Map) return null;
  if (json['schema_version'] != 1) return null;
  final v = json['config_version'];
  if (v is! int || v < 1 || v < storedVersion) return null;
  final l = json['links'];
  if (l is! Map) return null;
  final g = l['get_in_touch_url'];
  final s = l['support_url'];
  if (g is! String || s is! String || !isSafeHttpsUrl(g) || !isSafeHttpsUrl(s))
    return null;
  return LinkDocument(
    v,
    AppLinks(getInTouchUrl: g.trim(), supportUrl: s.trim()),
  );
}

/// Single source of truth for Get In Touch / Support (docs/central-links.md, "Client requirements").
class LinkConfigService {
  static const maxBodyBytes = 8 * 1024;
  final JsonSettings _cache;
  final http.Client _client;
  final String baseUrl;
  final DateTime Function() _now;
  final Duration ttl;
  final Duration timeout;
  final StreamController<AppLinks> _changes =
      StreamController<AppLinks>.broadcast();
  AppLinks _links = defaultLinks;
  int _version = 0;
  String? _etag;
  DateTime? _fetchedAt;

  LinkConfigService({
    required JsonSettings cache,
    required http.Client client,
    this.baseUrl = '',
    DateTime Function()? now,
    this.ttl = const Duration(hours: 6),
    this.timeout = const Duration(seconds: 10),
  }) : _cache = cache,
       _client = client,
       _now = now ?? (() => DateTime.now().toUtc());

  /// Read at the moment the user taps a button (never cached by the UI).
  AppLinks get links => _links;
  int get configVersion => _version;
  Stream<AppLinks> get changes => _changes.stream;

  /// Loads the last valid cached document (works offline). A corrupted cache is "no cache".
  Future<void> init() async {
    final m = await _cache.load();
    final g = m['getInTouchUrl'];
    final s = m['supportUrl'];
    final v = m['configVersion'];
    if (g is String && s is String && isSafeHttpsUrl(g) && isSafeHttpsUrl(s)) {
      _links = AppLinks(getInTouchUrl: g.trim(), supportUrl: s.trim());
      _version = v is int && v >= 1 ? v : 0;
      final e = m['etag'];
      _etag = e is String ? e : null;
    }
    final f = m['fetchedAt'];
    if (f is String) _fetchedAt = DateTime.tryParse(f);
  }

  Future<void> _save() => _cache.save({
    'getInTouchUrl': _links.getInTouchUrl,
    'supportUrl': _links.supportUrl,
    'configVersion': _version,
    'etag': _etag,
    'fetchedAt': _fetchedAt?.toIso8601String(),
  });

  /// At most every [ttl]; conditional (If-None-Match); returns true when the links changed. Never throws.
  Future<bool> refresh({bool force = false}) async {
    if (baseUrl.isEmpty || !isSafeHttpsUrl(baseUrl)) return false;
    final last = _fetchedAt;
    if (!force && last != null && _now().difference(last) < ttl) return false;
    try {
      final b = baseUrl.trim();
      final uri = Uri.parse(b.endsWith('/') ? '${b}v1/links' : '$b/v1/links');
      final resp = await _client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              if (_etag != null) 'If-None-Match': _etag!,
            },
          )
          .timeout(timeout);
      if (resp.statusCode == 304) {
        _fetchedAt = _now();
        await _save();
        return false;
      }
      if (resp.statusCode != 200 || resp.bodyBytes.length > maxBodyBytes)
        return false;
      final doc = parseLinkDocument(
        jsonDecode(utf8.decode(resp.bodyBytes)),
        storedVersion: _version,
      );
      if (doc == null) return false; // keep the previous copy and continue
      final changed = doc.links != _links;
      _links = doc.links;
      _version = doc.configVersion;
      _etag = resp.headers['etag'];
      _fetchedAt = _now();
      await _save();
      if (changed && !_changes.isClosed) _changes.add(_links);
      return changed;
    } catch (_) {
      return false;
    }
  }

  Future<void> dispose() => _changes.close();
}

/// Opens [url] in the user's browser only if it is a safe https URL. Never throws.
Future<bool> openLink(UrlOpener opener, String url) async {
  if (!isSafeHttpsUrl(url)) return false;
  try {
    await opener.open(Uri.parse(url.trim()));
    return true;
  } catch (_) {
    return false;
  }
}
