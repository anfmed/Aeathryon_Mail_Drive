/// OAuth client ids of the app owner, injected at build time (--dart-define). They identify the APP
/// (not a user) and are not secret for installed apps. Empty = "Continue with ..." explains it is not set up.
class OAuthClients {
  final String googleClientId;
  final String googleClientSecret; // Google "Desktop app" clients still require it; it is not confidential
  final String microsoftClientId;
  const OAuthClients({
    this.googleClientId = '',
    this.googleClientSecret = '',
    this.microsoftClientId = '',
  });

  static const fromBuild = OAuthClients(
    googleClientId: String.fromEnvironment('GOOGLE_CLIENT_ID'),
    googleClientSecret: String.fromEnvironment('GOOGLE_CLIENT_SECRET'),
    microsoftClientId: String.fromEnvironment('MS_CLIENT_ID'),
  );

  bool get googleConfigured => googleClientId.isNotEmpty;
  bool get microsoftConfigured => microsoftClientId.isNotEmpty;
}
