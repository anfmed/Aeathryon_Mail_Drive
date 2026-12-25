/// Turns what a person types into a WebDAV address. A bare server name ("cloud.example.com") is treated
/// as Nextcloud and gets its standard DAV path; an address with its own path is kept as typed.
/// Returns null when the result is not an acceptable (https / loopback) URL.
String? normalizeWebDavUrl(String input, String username) {
  var s = input.trim();
  if (s.isEmpty) return null;
  if (!s.contains('://')) s = 'https://$s';
  final u = Uri.tryParse(s);
  if (u == null || u.host.isEmpty) return null;
  var out = s;
  if (u.path.isEmpty || u.path == '/') {
    final user = username.trim();
    final loopback =
        u.host == 'localhost' || u.host == '127.0.0.1' || u.host == '::1';
    if (user.isEmpty) {
      if (!loopback)
        return null; // a Nextcloud address needs the username for its path
    } else {
      out = u
          .replace(path: '/remote.php/dav/files/${Uri.encodeComponent(user)}/')
          .toString();
    }
  }
  if (!out.endsWith('/')) out = '$out/';
  return validateServerUrl(out) == null ? out : null;
}

/// Server-URL safety rule for user-entered endpoints: https only, except
/// loopback hosts (local testing). Returns an error message, or null if OK.
String? validateServerUrl(String input) {
  final s = input.trim();
  if (s.isEmpty) return 'Enter the server address.';
  final u = Uri.tryParse(s);
  if (u == null || !u.hasScheme || u.host.isEmpty)
    return 'This is not a valid web address.';
  final local =
      u.host == 'localhost' ||
      u.host == '127.0.0.1' ||
      u.host == '::1' ||
      u.host == '[::1]';
  if (u.scheme == 'https') return null;
  if (u.scheme == 'http' && local) return null;
  if (u.scheme == 'http')
    return 'Use https:// — passwords must not travel unencrypted.';
  return 'Only https:// addresses are supported.';
}
