import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_design/aethryon_design.dart';
import 'package:aethryon_store/aethryon_store.dart' show DriveStore;
import 'package:drive_core/drive_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'demo.dart';
import 'errors.dart';
import 'services.dart';

/// The "client" (provider family) of a stored account kind.
String clientOfKind(String kind) => switch (kind) {
  'gdrive' => 'google',
  'webdav' => 'webdav',
  'dropbox' => 'dropbox',
  'onedrive' => 'microsoft',
  _ => kind,
};

String clientLabelOf(String client) => switch (client) {
  'google' => 'Google Drive',
  'webdav' => 'Nextcloud / WebDAV',
  'dropbox' => 'Dropbox',
  'microsoft' => 'OneDrive',
  'demo' => 'Demo',
  _ => driveProviderById(client)?.name ?? client,
};

IconData clientIcon(String client) => switch (client) {
  'mega' => Icons.lock_outline,
  'google' => Icons.add_to_drive,
  'webdav' => Icons.dns_outlined,
  'demo' => Icons.science_outlined,
  _ => Icons.cloud_outlined,
};

String accountName(AccountRecord r) => r.settings['username'] ?? r.label;

List<SwitcherClient> groupDriveClients(
  List<AccountRecord> records, {
  required bool showDemo,
}) {
  final order = <String>[];
  final map = <String, List<SwitcherAccount>>{};
  void add(String c, String id, String label) {
    if (!map.containsKey(c)) order.add(c);
    (map[c] ??= []).add(SwitcherAccount(id, label));
  }

  for (final r in records) {
    add(r.settings['client'] ?? clientOfKind(r.kind), r.id, r.label);
  }
  if (showDemo) add('demo', demoAccount, 'Demo files');
  return [
    for (final c in order)
      SwitcherClient(
        id: c,
        label: clientLabelOf(c),
        icon: clientIcon(c),
        accounts: map[c]!,
      ),
  ];
}

/// Owns the vault (OS secure store) and builds adapters. The UI never sees providers.
class DriveAccounts {
  final DriveServices services;
  final AccountVault vault;
  final MemoryStorageAdapter demo = buildDemoAdapter();
  final Map<String, StorageAdapter> _cache = {};
  DriveAccounts(this.services)
    : vault = AccountVault(services.secureStore, 'aethryon.drive');

  Future<List<AccountRecord>> list() => vault.list();

  StorageAdapter adapterFor(String id, List<AccountRecord> records) {
    if (id == demoAccount) return demo;
    final r = records.firstWhere((e) => e.id == id);
    final factory = services.adapterFactory;
    if (factory != null) return _cache.putIfAbsent(id, () => factory(r));
    return _cache.putIfAbsent(id, () {
      if (r.kind == 'webdav') {
        return buildWebDav(
          r.settings['url']!,
          r.settings['username']!,
          () => vault.secret(id),
        );
      }
      OAuthTokenSource src(String providerId) => OAuthTokenSource(
        tokens: SecureTokenStore(services.secureStore, 'aethryon.drive'),
        client: services.httpClient,
        tokenEndpoint: oauthProviderById(providerId)!.tokenEndpoint,
        clientId: r.settings['clientId']!,
        clientSecretProvider: () => vault.secret(id),
      );
      switch (r.kind) {
        case 'gdrive':
          return GoogleDriveAdapter(
            accessToken: src('google_drive').accessToken,
            client: services.httpClient,
          );
        case 'dropbox':
          return DropboxAdapter(
            accessToken: src('dropbox').accessToken,
            client: services.httpClient,
          );
        default:
          return OneDriveAdapter(
            accessToken: src('microsoft_onedrive').accessToken,
            client: services.httpClient,
          );
      }
    });
  }

  Future<bool> _exists(String kind, String name) async => (await list()).any(
    (r) => r.kind == kind && accountName(r).toLowerCase() == name.toLowerCase(),
  );

  /// "Continue with Google": browser sign-in with the app owner's client id; the address comes from the
  /// OpenID token, so the person never types it. Returns the new account id.
  Future<String> addGoogle() async {
    final c = services.clients;
    final cfg = oauthProviderById('google_drive')!;
    final secret = c.googleClientSecret.isEmpty ? null : c.googleClientSecret;
    final tokens = await oauthSignIn(
      provider: cfg,
      clientId: c.googleClientId,
      clientSecret: secret,
      openUrl: services.opener.open,
      httpClient: services.httpClient,
    );
    final name =
        emailFromIdToken(tokens.idToken) ??
        'Google Drive ${DateTime.now().millisecondsSinceEpoch % 10000}';
    if (await _exists('gdrive', name)) throw DuplicateAccount();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    await SecureTokenStore(
      services.secureStore,
      'aethryon.drive',
    ).write(id, tokens);
    await vault.save(
      AccountRecord(
        id: id,
        kind: 'gdrive',
        label: name,
        settings: {'username': name, 'clientId': c.googleClientId},
      ),
      secret: secret ?? '',
    );
    return id;
  }

  Future<void> remove(String id, {DriveStore? store}) async {
    _cache.remove(id);
    await SecureTokenStore(services.secureStore, 'aethryon.drive').delete(id);
    store?.removeAccount(id);
    await vault.remove(id);
  }
}

class AccountsScreen extends StatelessWidget {
  final DriveAccounts accounts;
  final List<AccountRecord> records;
  final bool showDemo;
  final String? selected;
  final ValueChanged<String> onSelect;
  final Future<void> Function(String id) onRemove;
  final VoidCallback onAdd;
  const AccountsScreen({
    super.key,
    required this.accounts,
    required this.records,
    required this.showDemo,
    required this.selected,
    required this.onSelect,
    required this.onRemove,
    required this.onAdd,
  });

  Future<void> _confirmRemove(BuildContext context, AccountRecord r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove ${r.label}?'),
        content: const Text(
          'This removes the account, its saved password/sign-in and its offline copy from this device. Your files on the server are not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) await onRemove(r.id);
  }

  @override
  Widget build(BuildContext context) {
    final groups = groupDriveClients(records, showDemo: showDemo);
    final byId = {for (final r in records) r.id: r};
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        icon: const Icon(Icons.add),
        label: const Text('Add account'),
        onPressed: onAdd,
      ),
      body: groups.isEmpty
          ? const Center(child: Text('No accounts yet. Tap "Add account".'))
          : ListView(
              children: [
                for (final g in groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.l,
                      Space.l,
                      Space.l,
                      Space.xs,
                    ),
                    child: Text(
                      '${g.label} (${g.accounts.length})',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  for (final a in g.accounts)
                    ListTile(
                      leading: AccountAvatar(a.label, radius: 16),
                      title: Text(a.label),
                      subtitle: a.id == demoAccount
                          ? const Text('Sample files (in memory)')
                          : null,
                      selected: selected == a.id,
                      onTap: () => onSelect(a.id),
                      trailing: a.id == demoAccount
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.fact_check_outlined),
                                  tooltip: 'Run self-test for ${a.label}',
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (c) => _SelfTestDialog(
                                      accounts: accounts,
                                      record: byId[a.id]!,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  tooltip: 'Remove ${a.label}',
                                  onPressed: () =>
                                      _confirmRemove(context, byId[a.id]!),
                                ),
                              ],
                            ),
                    ),
                ],
              ],
            ),
    );
  }
}

class _SelfTestDialog extends StatefulWidget {
  final DriveAccounts accounts;
  final AccountRecord record;
  const _SelfTestDialog({required this.accounts, required this.record});
  @override
  State<_SelfTestDialog> createState() => _SelfTestDialogState();
}

class _SelfTestDialogState extends State<_SelfTestDialog> {
  String? _result;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    String text;
    try {
      final recs = await widget.accounts.list();
      final a = widget.accounts.adapterFor(widget.record.id, recs);
      final steps = await runAdapterSelfTest(a, widget.record.id);
      text = formatSelfTest(widget.record.kind, steps);
    } catch (e) {
      text = 'Self-test could not start: ${explainError(e)}';
    }
    if (mounted) setState(() => _result = text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Account self-test'),
    content: _result == null
        ? const SizedBox(
            height: 48,
            child: Center(child: CircularProgressIndicator()),
          )
        : SingleChildScrollView(child: SelectableText(_result!)),
    actions: [
      if (_result != null)
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: _result!)),
          child: const Text('Copy'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}

bool get _isMobile =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

Future<void> _info(BuildContext context, String title, String body) =>
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );

(String, Tone) _badge(DriveProviderEntry e) => switch (e.support) {
  DriveSupport.ready => e.verified ? ('Ready', Tone.good) : ('Beta', Tone.warn),
  DriveSupport.webdavPreset => ('Password', Tone.neutral),
  DriveSupport.helperApp => ('Desktop', Tone.warn),
  DriveSupport.experimental => ('Experimental', Tone.warn),
  DriveSupport.planned => ('Planned', Tone.neutral),
  DriveSupport.unavailable => ('Not possible', Tone.bad),
};

/// "Add a storage account" = the reference catalog of every known provider, each with an honest badge.
/// One tap starts sign-in for the ones that work; the others explain why not. Also the first-run home.
class AddAccountScreen extends StatelessWidget {
  final DriveAccounts accounts;
  final bool experimental;
  final bool embedded;
  final ValueChanged<String> onDone;
  const AddAccountScreen({
    super.key,
    required this.accounts,
    required this.experimental,
    required this.onDone,
    this.embedded = false,
  });

  Future<void> _push(
    BuildContext context,
    Widget Function(ValueChanged<String> done) build,
  ) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (ctx) => build((id) => Navigator.of(ctx).pop(id)),
      ),
    );
    if (id != null) onDone(id);
  }

  Future<void> _google(BuildContext context) async {
    if (!accounts.services.clients.googleConfigured) {
      await _info(
        context,
        'Google sign-in is not set up in this build',
        'The app owner has not added a Google app registration yet, so "Continue with Google" cannot start. '
            'You can still connect Nextcloud or any WebDAV server with your address and password.',
      );
      return;
    }
    try {
      onDone(await accounts.addGoogle());
    } catch (e) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(explainError(e))));
    }
  }

  Future<void> _open(BuildContext context, DriveProviderEntry e) async {
    if (e.id == 'google_drive') return _google(context);
    if (e.support == DriveSupport.planned ||
        e.support == DriveSupport.unavailable) {
      return _info(context, e.name, '${e.note}\n\nSource: ${e.verification}');
    }
    if (e.desktopOnly && _isMobile) {
      return _info(
        context,
        e.name,
        'This needs a helper program running on a computer, so it cannot be used on a phone.\n\n${e.note}',
      );
    }
    if (e.login == DriveLogin.byoOauth) {
      return _push(
        context,
        (done) =>
            AddOAuthDriveScreen(accounts: accounts, kind: e.id, onDone: done),
      );
    }
    return _push(
      context,
      (done) => AddWebDavScreen(accounts: accounts, entry: e, onDone: done),
    );
  }

  CatalogEntry _entry(BuildContext context, DriveProviderEntry e) {
    final (badge, tone) = _badge(e);
    return CatalogEntry(
      id: e.id,
      title: e.name,
      subtitle: e.note.isNotEmpty
          ? e.note
          : (e.id == 'google_drive' ? 'Continue with Google' : e.urlHint),
      badge: badge,
      tone: tone,
      onTap: () => _open(context, e),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    List<CatalogEntry> pick(bool Function(DriveProviderEntry) f) => [
      for (final e in driveCatalog.where(f)) _entry(context, e),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(embedded ? 'Welcome' : 'Add a storage account'),
      ),
      body: ProviderCatalogView(
        header: embedded
            ? Column(
                children: [
                  const BrandLogo(size: 88),
                  const SizedBox(height: Space.l),
                  Text(
                    'Connect your cloud storage',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    'Add as many accounts as you like — from any of these — and switch between them in one tap.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ],
              )
            : null,
        sections: [
          CatalogSection(
            title: 'Sign in with an account',
            entries: pick((e) => e.id == 'google_drive'),
          ),
          CatalogSection(
            title: 'Your own server — address and password',
            entries: pick(
              (e) => const {
                'nextcloud',
                'owncloud',
                'seafile',
                'webdav',
              }.contains(e.id),
            ),
          ),
          CatalogSection(
            title: 'Popular services (address is built in)',
            caption: 'Just your username and password. Addresses come from provider documentation.',
            entries: pick((e) => e.support == DriveSupport.webdavPreset),
          ),
          CatalogSection(
            title: 'Needs a helper program on a computer',
            entries: pick((e) => e.support == DriveSupport.helperApp),
          ),
          if (experimental)
            CatalogSection(
              title: 'Experimental',
              entries: pick((e) => e.support == DriveSupport.experimental),
            ),
          CatalogSection(
            title: 'Planned',
            entries: pick((e) => e.support == DriveSupport.planned),
          ),
          CatalogSection(
            title: 'Not possible — and why',
            caption:
                'These services offer no public access for apps like this.',
            entries: pick((e) => e.support == DriveSupport.unavailable),
          ),
        ],
      ),
    );
  }
}

/// Server address + username + password for any WebDAV provider (a preset fills the address in).
/// Helper-program providers (MEGA via MEGAcmd, rclone) need no login: only the local address they print.
class AddWebDavScreen extends StatefulWidget {
  final DriveAccounts accounts;
  final DriveProviderEntry entry;
  final ValueChanged<String> onDone;
  const AddWebDavScreen({
    super.key,
    required this.accounts,
    required this.entry,
    required this.onDone,
  });
  @override
  State<AddWebDavScreen> createState() => _AddWebDavScreenState();
}

class _AddWebDavScreenState extends State<AddWebDavScreen> {
  late final TextEditingController _url = TextEditingController(
    text: widget.entry.webdavUrl ?? '',
  );
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _showPw = false;
  bool _busy = false;
  String? _error;

  bool get _noLogin => widget.entry.login == DriveLogin.webdavNoLogin;

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final e = widget.entry;
    final typed = _url.text.trim();
    final user = _noLogin ? '' : _user.text.trim();
    if (typed.isEmpty)
      return setState(() => _error = 'Enter the server address.');
    if (!_noLogin && user.isEmpty)
      return setState(() => _error = 'Enter your username.');
    if (!_noLogin && _password.text.isEmpty)
      return setState(
        () => _error = 'Enter your password (an app password is best).',
      );
    var url = (e.webdavUrl != null && typed == e.webdavUrl)
        ? e.presetUrl(user)
        : normalizeWebDavUrl(typed, user);
    if (url != null && !url.endsWith('/')) url = '$url/';
    if (url == null || validateServerUrl(url) != null)
      return setState(() => _error = 'Enter a valid https:// server address.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = widget.accounts.services;
      final host = Uri.parse(url).authority;
      final name = _noLogin ? '${e.name} ($host)' : '$user @ $host';
      if ((await widget.accounts.list()).any(
        (r) =>
            r.kind == 'webdav' &&
            r.settings['url'] == url &&
            (r.settings['username'] ?? '') == user,
      )) {
        return setState(() => _error = 'This account is already added.');
      }
      try {
        await s.verifyWebDav(url, user, _noLogin ? '' : _password.text);
      } catch (err) {
        return setState(() => _error = explainError(err));
      }
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      await widget.accounts.vault.save(
        AccountRecord(
          id: id,
          kind: 'webdav',
          label: name,
          settings: {'url': url, 'username': user, 'client': e.id},
        ),
        secret: _noLogin ? '' : _password.text, // OS secure store only
      );
      widget.onDone(id);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final e = widget.entry;
    return Scaffold(
      appBar: AppBar(title: Text(e.name)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.l),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (e.note.isNotEmpty)
                  Text(e.note, style: TextStyle(color: cs.onSurfaceVariant)),
                if (e.guide.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.only(top: Space.m),
                    child: Padding(
                      padding: const EdgeInsets.all(Space.m),
                      child: SelectableText(e.guide, key: const Key('guide')),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: Space.s, bottom: Space.m),
                  child: Text(
                    e.verified ? 'Address checked against documentation.' : 'Not yet verified — a wrong address simply fails to connect.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextField(
                  key: const Key('url'),
                  controller: _url,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: 'Server address',
                    hintText: e.urlHint.isEmpty
                        ? 'cloud.example.com'
                        : e.urlHint,
                    prefixIcon: const Icon(Icons.dns_outlined),
                  ),
                ),
                if (!_noLogin) ...[
                  TextField(
                    key: const Key('user'),
                    controller: _user,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  TextField(
                    key: const Key('password'),
                    controller: _password,
                    obscureText: !_showPw,
                    decoration: InputDecoration(
                      labelText: 'Password or app password',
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
                ],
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
                      : Text(_noLogin ? 'Connect' : 'Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dropbox / OneDrive (experimental): the person brings their own app registration (client id).
class AddOAuthDriveScreen extends StatefulWidget {
  final DriveAccounts accounts;
  final String kind; // 'dropbox' | 'onedrive'
  final ValueChanged<String> onDone;
  const AddOAuthDriveScreen({
    super.key,
    required this.accounts,
    required this.kind,
    required this.onDone,
  });
  @override
  State<AddOAuthDriveScreen> createState() => _AddOAuthDriveScreenState();
}

class _AddOAuthDriveScreenState extends State<AddOAuthDriveScreen> {
  final _label = TextEditingController();
  final _clientId = TextEditingController();
  final _clientSecret = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _label.dispose();
    _clientId.dispose();
    _clientSecret.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_label.text.trim().isEmpty)
      return setState(() => _error = 'Give this account a name.');
    if (_clientId.text.trim().isEmpty)
      return setState(() => _error = "Enter your app's client ID.");
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = widget.accounts.services;
      final cfg = oauthProviderById(
        widget.kind == 'dropbox' ? 'dropbox' : 'microsoft_onedrive',
      )!;
      final secret = _clientSecret.text.trim().isEmpty
          ? null
          : _clientSecret.text.trim();
      final tokens = await oauthSignIn(
        provider: cfg,
        clientId: _clientId.text.trim(),
        clientSecret: secret,
        openUrl: s.opener.open,
        httpClient: s.httpClient,
      );
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      await SecureTokenStore(s.secureStore, 'aethryon.drive').write(id, tokens);
      await widget.accounts.vault.save(
        AccountRecord(
          id: id,
          kind: widget.kind,
          label: _label.text.trim(),
          settings: {'clientId': _clientId.text.trim()},
        ),
        secret: secret ?? '',
      );
      widget.onDone(id);
    } catch (e) {
      if (mounted) setState(() => _error = explainError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.kind == 'dropbox'
            ? 'Dropbox (experimental)'
            : 'OneDrive (experimental)',
      ),
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'You create your own app registration with the provider and paste its client ID here. Sign-in happens in your browser.',
          ),
          const SizedBox(height: Space.m),
          TextField(
            key: const Key('label'),
            controller: _label,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            key: const Key('clientId'),
            controller: _clientId,
            decoration: const InputDecoration(labelText: 'Client ID'),
          ),
          TextField(
            key: const Key('clientSecret'),
            controller: _clientSecret,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Client secret (only if the provider gave you one)',
            ),
          ),
          const SizedBox(height: Space.m),
          if (_error != null)
            Text(
              _error!,
              key: const Key('error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: Space.m),
          FilledButton(
            onPressed: _busy ? null : _signIn,
            child: Text(
              _busy ? 'Waiting for the browser…' : 'Sign in with browser',
            ),
          ),
        ],
      ),
    ),
  );
}

/// "All drives": one card per account with its storage usage; tap to open that account.
class AllDrivesScreen extends StatelessWidget {
  final DriveAccounts accounts;
  final List<AccountRecord> records;
  final bool showDemo;
  final Widget header;
  final ValueChanged<String> onOpen;
  final BrandServices brand;
  const AllDrivesScreen({
    super.key,
    required this.accounts,
    required this.records,
    required this.showDemo,
    required this.header,
    required this.onOpen,
    required this.brand,
  });

  Future<QuotaInfo?> _quota(String id) async {
    try {
      return await accounts.adapterFor(id, records).quota(id);
    } catch (_) {
      return null; // quota is optional: an account without it still opens
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = groupDriveClients(records, showDemo: showDemo);
    return Scaffold(
      appBar: AppBar(
        title: const Text('All drives'),
        actions: [SupportButton(services: brand)],
      ),
      body: Column(
        children: [
          header,
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(Space.m),
              children: [
                for (final g in groups)
                  for (final a in g.accounts)
                    Card(
                      child: ListTile(
                        key: Key('drive_${a.id}'),
                        leading: AccountAvatar(a.label, radius: 18),
                        title: Text(a.label),
                        subtitle: FutureBuilder<QuotaInfo?>(
                          future: a.id == demoAccount
                              ? Future.value(null)
                              : _quota(a.id),
                          builder: (context, s) {
                            final q = s.data;
                            final used = q?.usedBytes, total = q?.totalBytes;
                            final text =
                                s.connectionState != ConnectionState.done
                                ? '${g.label} • checking storage…'
                                : used == null
                                ? '${g.label} • storage information not available'
                                : total == null
                                ? '${g.label} • ${formatBytes(used)} used'
                                : '${g.label} • ${formatBytes(used)} of ${formatBytes(total)}';
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(text),
                                if (used != null && total != null && total > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: Space.xs,
                                    ),
                                    child: LinearProgressIndicator(
                                      value: (used / total)
                                          .clamp(0, 1)
                                          .toDouble(),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => onOpen(a.id),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
