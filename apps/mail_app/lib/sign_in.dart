import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_design/aethryon_design.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mail_core/mail_core.dart';
import 'package:mail_imap/mail_imap.dart';

import 'accounts.dart';

bool get _isMobile =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// One screen for every provider: "Continue with Google/Microsoft", or e-mail + password with
/// automatic server detection (built-in table, then Mozilla's ISP database, then a guess).
class SignInScreen extends StatefulWidget {
  final MailAccounts accounts;
  final bool
  embedded; // first-run: shown as the home screen instead of a pushed page
  final ValueChanged<String> onDone;
  const SignInScreen({
    super.key,
    required this.accounts,
    required this.onDone,
    this.embedded = false,
  });
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _imapHost = TextEditingController();
  final _imapPort = TextEditingController(text: '993');
  final _smtpHost = TextEditingController();
  final _smtpPort = TextEditingController(text: '465');
  bool _showPw = false;
  bool _busy = false;
  String? _error;
  DetectedMail? _hint;

  @override
  void dispose() {
    for (final c in [
      _email,
      _password,
      _imapHost,
      _imapPort,
      _smtpHost,
      _smtpPort,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onEmail(String v) {
    final d = domainOf(v);
    final b = d == null ? null : builtinFor(d); // instant, no network
    setState(() {
      _hint = b;
      _error = null;
      if (b != null) {
        _imapHost.text = b.imapHost;
        _imapPort.text = '${b.imapPort}';
        _smtpHost.text = b.smtpHost;
        _smtpPort.text = '${b.smtpPort}';
      }
    });
  }

  Future<bool> _duplicate(String email) async =>
      (await widget.accounts.list()).any(
        (r) =>
            (r.settings['username'] ?? '').toLowerCase() == email.toLowerCase(),
      );

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (domainOf(email) == null)
      return setState(() => _error = 'Enter a valid email address.');
    if (_password.text.isEmpty)
      return setState(() => _error = 'Enter your password.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await _duplicate(email))
        return setState(() => _error = 'This account is already added.');
      final manual =
          _imapHost.text.trim().isNotEmpty && _smtpHost.text.trim().isNotEmpty;
      final d = manual
          ? _hint
          : await detectMailSettings(
              email,
              client: widget.accounts.services.httpClient,
            );
      if (d != null && d.oauthOnly) return setState(() => _error = d.note);
      if (d != null && d.companionOnly) {
        return setState(
          () => _error = _isMobile
              ? 'Proton Mail needs its desktop Bridge app and cannot be used on a phone.'
              : 'Connecting through Proton Mail Bridge is not available yet.',
        );
      }
      final imapHost = manual ? _imapHost.text.trim() : d!.imapHost;
      final smtpHost = manual ? _smtpHost.text.trim() : d!.smtpHost;
      final imapPort = int.tryParse(_imapPort.text) ?? d?.imapPort ?? 993;
      final smtpPort = int.tryParse(_smtpPort.text) ?? d?.smtpPort ?? 465;
      if (!manual) {
        _imapHost.text = imapHost;
        _smtpHost.text = smtpHost;
        _imapPort.text = '$imapPort';
        _smtpPort.text = '$smtpPort';
      }
      final cfg = ImapSmtpConfig(
        imapHost: imapHost,
        imapPort: imapPort,
        smtpHost: smtpHost,
        smtpPort: smtpPort,
        smtpSecure: smtpPort == 465,
        username: email,
      );
      try {
        await widget.accounts.services.verifyLogin(cfg, _password.text);
      } catch (_) {
        return setState(
          () => _error =
              "Couldn't sign in. Check your email and password${d?.note != null ? '. ${d!.note}' : ''} "
              'If your provider is unusual, open "Advanced" and check the server names.',
        );
      }
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      await widget.accounts.vault.save(
        AccountRecord(
          id: id,
          kind: 'imap',
          label: email,
          settings: {
            'profile': d?.profileId ?? 'generic_imap',
            'client': d?.clientId ?? 'other',
            'username': email,
            'imapHost': imapHost,
            'imapPort': '$imapPort',
            'smtpHost': smtpHost,
            'smtpPort': '$smtpPort',
            'smtpSecure': '${smtpPort == 465}',
            'auth': 'password',
          },
        ),
        secret: _password.text, // OS secure store only
      );
      widget.onDone(id);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _explain(String title, String body) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
      ],
    ),
  );

  Future<void> _oauth({required bool google}) async {
    final s = widget.accounts.services;
    final clientId = google
        ? s.clients.googleClientId
        : s.clients.microsoftClientId;
    if (clientId.isEmpty) {
      return _explain(
        google
            ? 'Google sign-in is not set up in this build'
            : 'Microsoft sign-in is not set up in this build',
        google
            ? 'You can still add a Gmail account with an App Password: turn on 2-Step Verification, create an App Password at myaccount.google.com/apppasswords, then type your Gmail address and that App Password below.'
            : 'Microsoft sign-in needs an app registration by the app owner.',
      );
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cfg = oauthProviderById(google ? 'google_mail' : 'microsoft_mail')!;
      final secret = google && s.clients.googleClientSecret.isNotEmpty
          ? s.clients.googleClientSecret
          : null;
      final tokens = await oauthSignIn(
        provider: cfg,
        clientId: clientId,
        clientSecret: secret,
        openUrl: s.opener.open,
        httpClient: s.httpClient,
      );
      final typed = domainOf(_email.text) != null ? _email.text.trim() : null;
      final email = emailFromIdToken(tokens.idToken) ?? typed;
      if (email == null) {
        return setState(
          () => _error = 'Signed in, but the provider did not share your email address. Type it above and try again.',
        );
      }
      if (await _duplicate(email))
        return setState(() => _error = 'This account is already added.');
      final d = builtinFor(google ? 'gmail.com' : 'outlook.com')!;
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      await SecureTokenStore(s.secureStore, 'aethryon.mail').write(id, tokens);
      await widget.accounts.vault.save(
        AccountRecord(
          id: id,
          kind: 'imap',
          label: email,
          settings: {
            'profile': d.profileId!,
            'client': d.clientId,
            'username': email,
            'imapHost': d.imapHost,
            'imapPort': '${d.imapPort}',
            'smtpHost': d.smtpHost,
            'smtpPort': '${d.smtpPort}',
            'smtpSecure': '${d.smtpPort == 465}',
            'auth': 'oauth',
            'oauthProvider': cfg.id,
            'clientId': clientId,
          },
        ),
        secret: secret ?? '',
      );
      widget.onDone(id);
    } catch (e) {
      if (mounted) setState(() => _error = explainMailError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = widget.accounts.services;
    final pwLabel =
        (_hint?.profileId == 'icloud' ||
            _hint?.profileId == 'yahoo' ||
            _hint?.profileId == 'gmail')
        ? 'App password'
        : 'Password';
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.embedded ? 'Welcome' : 'Add an email account'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.l),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.embedded) ...[
                  const Center(child: BrandLogo(size: 88)),
                  const SizedBox(height: Space.l),
                ],
                Text(
                  widget.embedded ? 'Add your email' : 'Sign in',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.xs),
                Text(
                  'Add as many accounts as you like and switch between them in one tap.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: Space.xl),
                FilledButton.icon(
                  key: const Key('google_btn'),
                  icon: const Icon(Icons.login),
                  label: const Text('Continue with Google'),
                  onPressed: _busy ? null : () => _oauth(google: true),
                ),
                if (s.clients.microsoftConfigured) ...[
                  const SizedBox(height: Space.s),
                  OutlinedButton.icon(
                    key: const Key('ms_btn'),
                    icon: const Icon(Icons.login),
                    label: const Text('Continue with Microsoft'),
                    onPressed: _busy ? null : () => _oauth(google: false),
                  ),
                ],
                const SizedBox(height: Space.l),
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.m),
                      child: Text(
                        'or',
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: Space.m),
                TextField(
                  key: const Key('email'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email address',
                    prefixIcon: Icon(Icons.alternate_email),
                  ),
                  onChanged: _onEmail,
                ),
                if (_hint?.note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s),
                    child: Text(
                      _hint!.note!,
                      key: const Key('note'),
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                const SizedBox(height: Space.s),
                TextField(
                  key: const Key('password'),
                  controller: _password,
                  obscureText: !_showPw,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: pwLabel,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _showPw ? Icons.visibility_off : Icons.visibility,
                      ),
                      tooltip: _showPw ? 'Hide password' : 'Show password',
                      onPressed: () => setState(() => _showPw = !_showPw),
                    ),
                  ),
                  onSubmitted: (_) => _busy ? null : _submit(),
                ),
                ExpansionTile(
                  key: const Key('advanced'),
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Advanced (server settings)'),
                  children: [
                    TextField(
                      key: const Key('imapHost'),
                      controller: _imapHost,
                      decoration: const InputDecoration(
                        labelText: 'IMAP server',
                      ),
                    ),
                    TextField(
                      key: const Key('imapPort'),
                      controller: _imapPort,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'IMAP port (SSL)',
                      ),
                    ),
                    TextField(
                      key: const Key('smtpHost'),
                      controller: _smtpHost,
                      decoration: const InputDecoration(
                        labelText: 'SMTP server',
                      ),
                    ),
                    TextField(
                      key: const Key('smtpPort'),
                      controller: _smtpPort,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'SMTP port (465 = SSL)',
                      ),
                    ),
                  ],
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s),
                    child: Text(
                      _error!,
                      key: const Key('error'),
                      style: TextStyle(color: cs.error),
                    ),
                  ),
                const SizedBox(height: Space.m),
                FilledButton(
                  key: const Key('signin'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
