import 'dart:convert';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:test/test.dart';

String jwt(Map<String, Object?> payload) =>
    '${base64Url.encode(utf8.encode('{"alg":"none"}')).replaceAll('=', '')}.${base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '')}.sig';

void main() {
  test('reads the e-mail from an id_token (google "email", microsoft "preferred_username")', () {
    expect(
      emailFromIdToken(jwt({'email': 'me@gmail.com', 'sub': '1'})),
      'me@gmail.com',
    );
    expect(
      emailFromIdToken(jwt({'preferred_username': 'me@outlook.com'})),
      'me@outlook.com',
    );
    expect(emailFromIdToken(jwt({'name': 'x'})), isNull);
    expect(emailFromIdToken(jwt({'email': 'not an address'})), isNull);
  });
  test('malformed or missing tokens never throw', () {
    for (final bad in [
      null,
      '',
      'abc',
      'a.b',
      'a.!!!.c',
      'a.${base64Url.encode(utf8.encode('[1]'))}.c',
    ]) {
      expect(emailFromIdToken(bad), isNull, reason: '$bad');
    }
  });
  test('TokenSet keeps the id_token through JSON and never prints it', () {
    final t = TokenSet(
      accessToken: 'A',
      expiresAtUtc: DateTime.utc(2026),
      idToken: 'SECRET.ID.TOKEN',
    );
    expect(TokenSet.fromJson(t.toJson()).idToken, 'SECRET.ID.TOKEN');
    expect(t.toString().contains('SECRET'), isFalse);
  });
  test('OAuthClients: nothing configured by default; flags follow the ids', () {
    expect(const OAuthClients().googleConfigured, isFalse);
    expect(const OAuthClients(googleClientId: 'g').googleConfigured, isTrue);
    expect(
      const OAuthClients(microsoftClientId: 'm').microsoftConfigured,
      isTrue,
    );
  });
}
