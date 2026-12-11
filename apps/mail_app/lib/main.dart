import 'dart:async';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_capability/aethryon_capability.dart';
import 'package:aethryon_design/aethryon_design.dart';
import 'package:aethryon_host_flutter/aethryon_host_flutter.dart';
import 'package:aethryon_net/aethryon_net.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:aethryon_secure_store_flutter/aethryon_secure_store_flutter.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mail_core/mail_core.dart';

import 'accounts.dart';
import 'demo.dart';
import 'services.dart';
import 'sign_in.dart';

void main() {
  StartupTimer.start();
  WidgetsFlutterBinding.ensureInitialized();
  StartupTimer.install();
  final store = FlutterSecureStore();
  final files = FlutterFilePlatform();
  final opener = FlutterUrlOpener();
  final client = http.Client();
  final brand = BrandServices.create(
    store: store,
    opener: opener,
    httpClient: client,
    info: FlutterAppInfo(),
    linksCacheKey: 'aethryon.mail.links',
    // The AUS server is built in; --dart-define=AUS_BASE_URL=... overrides it.
    ausBaseUrl: const String.fromEnvironment(
      'AUS_BASE_URL',
      defaultValue: defaultAusBaseUrl,
    ),
    appId: const String.fromEnvironment(
      'AUS_APP_ID',
      defaultValue: 'com.aethryon.mail_app',
    ),
  );
  unawaited(brand.start()); // background; never blocks the UI
  runApp(
    MailApp(
      services: MailServices(
        secureStore: store,
        files: files,
        opener: opener,
        httpClient: client,
        openDb: () => openProductionDb(store, files),
        brand: brand,
      ),
    ),
  );
}

class MailApp extends StatelessWidget {
  final MailServices services;
  const MailApp({super.key, required this.services});
  static const seed = Color(0xFF00897B);
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Aethryon Mail',
    theme: buildAethryonTheme(seed, Brightness.light),
    darkTheme: buildAethryonTheme(seed, Brightness.dark),
    themeMode: ThemeMode.system,
    home: Shell(services: services),
  );
}

class Shell extends StatefulWidget {
  final MailServices services;
  const Shell({super.key, required this.services});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final MailAccounts _accounts = MailAccounts(widget.services);
  late final JsonSettings _prefs = JsonSettings(
    widget.services.secureStore,
    'aethryon.mail.settings',
  );
  int _i = 0;
  bool _ready = false;
  List<AccountRecord> _recs = [];
  String? _selected;
  bool _all = false;
  bool _showDemo = false;
  int _autoRefreshMinutes = 0;
  Map<String, Object?> _prefsMap = {};
  MailDb _db = const MailDb();
  final Map<String, String> _lastByClient = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final s = await _prefs.load();
    final db = await widget.services
        .openDb(); // sessions are built only AFTER the DB state is known
    final r = await _accounts.list();
    if (!mounted) return;
    setState(() {
      _prefsMap = Map.of(s);
      _autoRefreshMinutes = (s['autoRefreshMinutes'] as int?) ?? 0;
      _showDemo = s['showDemo'] == true;
      _db = db;
      _recs = r;
      _ready = true;
    });
    if (s['welcomeDone'] != true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _welcome());
    }
  }

  /// First launch only: shown once, completion persisted with the other preferences.
  Future<void> _welcome() async {
    if (!mounted) return;
    await showWelcomeDialog(context, widget.services.brand);
    _prefsMap['welcomeDone'] = true;
    await _prefs.save(_prefsMap);
  }

  Future<void> _savePref(String k, Object? v) async {
    _prefsMap[k] = v;
    await _prefs.save(_prefsMap);
  }

  Future<void> _reload() async {
    final r = await _accounts.list();
    if (!mounted) return;
    setState(() => _recs = r);
  }

  List<String> get _ids => [
    for (final r in _recs) r.id,
    if (_showDemo) demoAccount,
  ];
  String? get _active {
    if (_all || _ids.isEmpty) return null;
    return (_selected != null && _ids.contains(_selected))
        ? _selected
        : _ids.first;
  }

  String _clientOf(String id) => id == demoAccount
      ? 'demo'
      : clientIdOf(_recs.firstWhere((r) => r.id == id));
  String _labelOf(String id) => id == demoAccount
      ? 'demo@example.invalid'
      : (_recs.firstWhere((r) => r.id == id).settings['username'] ?? '');

  void _pick(String id) => setState(() {
    _selected = id;
    _all = false;
    _i = 0;
    _lastByClient[_clientOf(id)] = id;
  });

  Future<void> _openSignIn() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (ctx) => SignInScreen(
          accounts: _accounts,
          onDone: (id) => Navigator.of(ctx).pop(id),
        ),
      ),
    );
    if (id != null) await _afterAdd(id);
  }

  Future<void> _afterAdd(String id) async {
    await _reload();
    if (mounted)
      _pick(id); // jump straight into the account that was just added
  }

  Widget _switcher() {
    final groups = groupClients(_recs, showDemo: _showDemo);
    final total = groups.fold<int>(0, (a, g) => a + g.accounts.length);
    final active = _active;
    return ClientAccountSwitcher(
      clients: groups,
      selectedClientId: active == null ? null : _clientOf(active),
      selectedAccountId: active,
      showAll: total >= 2,
      allSelected: _all && total >= 2,
      allLabel: 'All inboxes',
      onSelectClient: (cid) {
        final g = groups.firstWhere((g) => g.id == cid);
        final remembered = _lastByClient[cid];
        _pick(
          g.accounts.any((a) => a.id == remembered)
              ? remembered!
              : g.accounts.first.id,
        );
      },
      onSelectAccount: (cid, aid) => _pick(aid),
      onSelectAll: () => setState(() {
        _all = true;
        _i = 0;
      }),
      onAdd: _openSignIn,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final total = _ids.length;
    final active = _active;
    final Widget inbox;
    if (_all && total >= 2) {
      inbox = AllInboxScreen(
        key: ValueKey('all-$total'),
        header: _switcher(),
        brand: widget.services.brand,
        sources: [
          for (final r in _recs)
            InboxSource(
              r.id,
              r.settings['username'] ?? r.label,
              _accounts.sessionFor(r.id, _recs, _db),
            ),
          if (_showDemo)
            InboxSource(
              demoAccount,
              'demo@example.invalid',
              _accounts.demoSession(),
            ),
        ],
      );
    } else if (active == null) {
      inbox = SignInScreen(
        embedded: true,
        accounts: _accounts,
        onDone: _afterAdd,
      );
    } else {
      inbox = InboxScreen(
        key: ValueKey(active),
        accountId: active,
        accountLabel: _labelOf(active),
        session: _accounts.sessionFor(active, _recs, _db),
        autoRefreshMinutes: _autoRefreshMinutes,
        brand: widget.services.brand,
        header: _switcher(),
      );
    }
    final pages = [
      inbox,
      AccountsScreen(
        records: _recs,
        showDemo: _showDemo,
        selected: active,
        onSelect: _pick,
        onAdd: _openSignIn,
        onRemove: (id) async {
          await _accounts.remove(id, _db);
          await _reload();
        },
      ),
      SettingsScreen(
        autoRefreshMinutes: _autoRefreshMinutes,
        showDemo: _showDemo,
        db: _db,
        brand: widget.services.brand,
        onAutoRefresh: (m) async {
          setState(() => _autoRefreshMinutes = m);
          await _savePref('autoRefreshMinutes', m);
        },
        onShowDemo: (v) async {
          setState(() => _showDemo = v);
          await _savePref('showDemo', v);
        },
      ),
    ];
    const dests = [
      (Icons.inbox_outlined, Icons.inbox, 'Inbox'),
      (Icons.manage_accounts_outlined, Icons.manage_accounts, 'Accounts'),
      (Icons.settings_outlined, Icons.settings, 'Settings'),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final body = IndexedStack(index: _i, children: pages);
        if (c.maxWidth >= 840) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _i,
                  onDestinationSelected: (v) => setState(() => _i = v),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final d in dests)
                      NavigationRailDestination(
                        icon: Icon(d.$1),
                        selectedIcon: Icon(d.$2),
                        label: Text(d.$3),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _i,
            onDestinationSelected: (v) => setState(() => _i = v),
            destinations: [
              for (final d in dests)
                NavigationDestination(
                  icon: Icon(d.$1),
                  selectedIcon: Icon(d.$2),
                  label: d.$3,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _InboxData {
  final List<HeaderInfo> list;
  final bool offline;
  const _InboxData(this.list, this.offline);
}

class InboxScreen extends StatefulWidget {
  final String accountId;
  final String accountLabel;
  final MailSession session;
  final int autoRefreshMinutes;
  final BrandServices brand;
  final Widget header;
  const InboxScreen({
    super.key,
    required this.accountId,
    required this.accountLabel,
    required this.session,
    required this.autoRefreshMinutes,
    required this.brand,
    required this.header,
  });
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  late Future<_InboxData> _future = _load();
  PollScheduler? _poll;
  AppLifecycleListener? _life;

  MailSyncService get _svc =>
      MailSyncService(widget.session.transport, widget.session.store);

  Future<_InboxData> _load() async {
    final store = widget.session.store;
    try {
      await _svc.syncFolder(widget.accountId, 'INBOX');
      return _InboxData(await store.headers(widget.accountId, 'INBOX'), false);
    } catch (e) {
      final cached = await store.headers(widget.accountId, 'INBOX');
      if (cached.isNotEmpty)
        return _InboxData(cached, true); // offline: show what we saved
      rethrow;
    }
  }

  void _setupPoll() {
    _poll?.stop();
    _poll = null;
    final m = widget.autoRefreshMinutes;
    if (m <= 0) return;
    _poll = PollScheduler(
      interval: Duration(minutes: m),
      task: () async {
        await _svc.syncFolder(widget.accountId, 'INBOX');
        final list = await widget.session.store.headers(
          widget.accountId,
          'INBOX',
        );
        if (mounted)
          setState(() => _future = Future.value(_InboxData(list, false)));
      },
    )..start();
  }

  @override
  void initState() {
    super.initState();
    _setupPoll();
    // No background service: polling only while the app is in the foreground.
    _life = AppLifecycleListener(
      onStateChange: (s) {
        if (s == AppLifecycleState.resumed) {
          _poll?.start();
        } else {
          _poll?.stop();
        }
      },
    );
  }

  @override
  void didUpdateWidget(InboxScreen old) {
    super.didUpdateWidget(old);
    if (old.autoRefreshMinutes != widget.autoRefreshMinutes) _setupPoll();
  }

  @override
  void dispose() {
    _poll?.stop();
    _life?.dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aethryon Mail'),
        actions: [
          SupportButton(services: widget.brand),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Check for new mail',
            onPressed: _refresh,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Compose'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ComposeScreen(
              transport: widget.session.transport,
              fromAddress: widget.session.fromAddress,
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          widget.header,
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.l,
              vertical: Space.xs,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.accountLabel,
                key: const Key('account_label'),
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<_InboxData>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Align(
                    alignment: Alignment.topCenter,
                    child: LinearProgressIndicator(),
                  );
                }
                if (snap.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          "Couldn't check for mail.\nCheck your connection and try again.",
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Space.s),
                        FilledButton(
                          onPressed: _refresh,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  );
                }
                final data = snap.data!;
                final list = data.list;
                final threads = threadHeaders(list);
                return Column(
                  children: [
                    if (data.offline)
                      const MaterialBanner(
                        content: Text(
                          'Offline — showing mail saved on this device.',
                        ),
                        actions: [SizedBox.shrink()],
                      ),
                    Expanded(
                      child: list.isEmpty
                          ? const Center(child: Text('Your inbox is empty.'))
                          : ListView.builder(
                              itemCount: list.length,
                              itemBuilder: (context, i) {
                                final h = list[i];
                                final inThread =
                                    threads.values
                                        .where((t) => t == threads[h.uid])
                                        .length >
                                    1;
                                return ListTile(
                                  title: Text(
                                    h.subject,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: h.flags.contains('seen')
                                        ? null
                                        : const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                  ),
                                  subtitle: inThread
                                      ? const Text('Conversation')
                                      : null,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => MessageScreen(
                                        transport: widget.session.transport,
                                        header: h,
                                        offline: data.offline,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class InboxSource {
  final String id;
  final String label;
  final MailSession session;
  const InboxSource(this.id, this.label, this.session);
}

class _Row {
  final InboxSource source;
  final HeaderInfo header;
  _Row(this.source, this.header);
}

class _AllData {
  final List<_Row> rows;
  final int failed;
  _AllData(this.rows, this.failed);
}

/// "All inboxes": every account's inbox merged into one list, newest first.
class AllInboxScreen extends StatefulWidget {
  final List<InboxSource> sources;
  final Widget header;
  final BrandServices brand;
  const AllInboxScreen({
    super.key,
    required this.sources,
    required this.header,
    required this.brand,
  });
  @override
  State<AllInboxScreen> createState() => _AllInboxScreenState();
}

class _AllInboxScreenState extends State<AllInboxScreen> {
  late Future<_AllData> _future = _load();

  Future<_AllData> _load() async {
    var failed = 0;
    final rows = <_Row>[];
    await Future.wait(
      widget.sources.map((s) async {
        try {
          await MailSyncService(
            s.session.transport,
            s.session.store,
          ).syncFolder(s.id, 'INBOX');
        } catch (_) {
          failed++; // that account shows its saved mail; the others are unaffected
        }
        for (final h in await s.session.store.headers(s.id, 'INBOX')) {
          rows.add(_Row(s, h));
        }
      }),
    );
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    rows.sort((a, b) {
      final c = (b.header.dateUtc ?? epoch).compareTo(
        a.header.dateUtc ?? epoch,
      );
      return c != 0 ? c : b.header.uid.compareTo(a.header.uid);
    });
    if (failed == widget.sources.length && rows.isEmpty)
      throw StateError('all accounts failed');
    return _AllData(rows, failed);
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('All inboxes'),
        actions: [
          SupportButton(services: widget.brand),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Check for new mail',
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          widget.header,
          Expanded(
            child: FutureBuilder<_AllData>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Align(
                    alignment: Alignment.topCenter,
                    child: LinearProgressIndicator(),
                  );
                }
                if (snap.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          "Couldn't check for mail.\nCheck your connection and try again.",
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Space.s),
                        FilledButton(
                          onPressed: _refresh,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  );
                }
                final d = snap.data!;
                return Column(
                  children: [
                    if (d.failed > 0)
                      MaterialBanner(
                        content: Text(
                          '${d.failed} account(s) could not be refreshed — showing saved mail for them.',
                        ),
                        actions: const [SizedBox.shrink()],
                      ),
                    Expanded(
                      child: d.rows.isEmpty
                          ? const Center(child: Text('No mail yet.'))
                          : ListView.builder(
                              itemCount: d.rows.length,
                              itemBuilder: (context, i) {
                                final r = d.rows[i];
                                return ListTile(
                                  title: Text(
                                    r.header.subject,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(r.source.label),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => MessageScreen(
                                        transport: r.source.session.transport,
                                        header: r.header,
                                        offline: false,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class MessageScreen extends StatefulWidget {
  final MailTransport transport;
  final HeaderInfo header;
  final bool offline;
  const MessageScreen({
    super.key,
    required this.transport,
    required this.header,
    required this.offline,
  });
  @override
  State<MessageScreen> createState() => _MessageScreenState();
}

class _MessageScreenState extends State<MessageScreen> {
  late Future<String> _future = _load();

  Future<String> _load() async {
    if (widget.offline) throw StateError('offline');
    final b = await widget.transport.fetchBody('INBOX', widget.header.uid);
    final t = b.text;
    // Plain text only: no HTML engine, no scripts, no remote images (tracking pixels never load).
    return (t != null && t.trim().isNotEmpty)
        ? t
        : htmlToPlainText(b.html ?? '');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.header.subject, overflow: TextOverflow.ellipsis),
    ),
    body: FutureBuilder<String>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(),
          );
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.offline
                      ? 'You are offline. The message text is not saved on this device.'
                      : 'Could not load this message.',
                  textAlign: TextAlign.center,
                ),
                if (!widget.offline) ...[
                  const SizedBox(height: Space.s),
                  FilledButton(
                    onPressed: () => setState(() => _future = _load()),
                    child: const Text('Try again'),
                  ),
                ],
              ],
            ),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(Space.l),
          child: SelectableText(snap.data!),
        );
      },
    ),
  );
}

class ComposeScreen extends StatefulWidget {
  final MailTransport transport;
  final String fromAddress;
  const ComposeScreen({
    super.key,
    required this.transport,
    required this.fromAddress,
  });
  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  final _to = TextEditingController();
  final _subject = TextEditingController();
  final _body = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _to.dispose();
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final to = _to.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.contains('@'))
        .toList();
    if (to.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one valid recipient.')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.transport.sendPlain(
        fromName: widget.fromAddress,
        fromAddress: widget.fromAddress,
        to: to,
        subject: _subject.text,
        body: _body.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not send the message. Nothing was sent.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Compose'),
      actions: [
        IconButton(
          icon: const Icon(Icons.send),
          tooltip: 'Send',
          onPressed: _sending ? null : _send,
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(Space.l),
      children: [
        Text(
          'From: ${widget.fromAddress}',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        TextField(
          controller: _to,
          decoration: const InputDecoration(labelText: 'To'),
          keyboardType: TextInputType.emailAddress,
        ),
        TextField(
          controller: _subject,
          decoration: const InputDecoration(labelText: 'Subject'),
        ),
        TextField(
          controller: _body,
          decoration: const InputDecoration(labelText: 'Message'),
          minLines: 6,
          maxLines: null,
        ),
      ],
    ),
  );
}

Tone _tone(CapabilityStatus s) => switch (s) {
  CapabilityStatus.full => Tone.good,
  CapabilityStatus.partial => Tone.warn,
  CapabilityStatus.unverified => Tone.neutral,
  _ => Tone.bad,
};

class SettingsScreen extends StatelessWidget {
  final int autoRefreshMinutes;
  final bool showDemo;
  final MailDb db;
  final ValueChanged<int> onAutoRefresh;
  final ValueChanged<bool> onShowDemo;
  final BrandServices brand;
  const SettingsScreen({
    super.key,
    required this.autoRefreshMinutes,
    required this.showDemo,
    required this.db,
    required this.onAutoRefresh,
    required this.onShowDemo,
    required this.brand,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(Space.m),
        children: [
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AboutScreen(services: brand),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.feedback_outlined),
            title: const Text('Send feedback'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => FeedbackScreen(services: brand),
              ),
            ),
          ),
          ListTile(
            title: const Text('Check for new mail automatically'),
            subtitle: const Text(
              'Only while the app is open. There is no background service (saves battery).',
            ),
            trailing: DropdownButton<int>(
              key: const Key('autorefresh'),
              value: autoRefreshMinutes,
              items: const [
                DropdownMenuItem(value: 0, child: Text('Off')),
                DropdownMenuItem(value: 5, child: Text('Every 5 min')),
                DropdownMenuItem(value: 15, child: Text('Every 15 min')),
                DropdownMenuItem(value: 30, child: Text('Every 30 min')),
              ],
              onChanged: (v) => onAutoRefresh(v ?? 0),
            ),
          ),
          SwitchListTile(
            key: const Key('show_demo'),
            title: const Text('Show demo account'),
            subtitle: const Text(
              'Sample mail for trying the app. Off by default.',
            ),
            value: showDemo,
            onChanged: onShowDemo,
          ),
          ListTile(
            title: const Text('Local storage'),
            subtitle: Text(
              db.store != null
                  ? 'Encrypted mail-header cache is active (message text is never saved).${db.recreated ? ' (The cache was reset.)' : ''}'
                  : 'Offline mail is off: ${db.problem ?? 'starting…'}',
            ),
          ),
          const DiagnosticsCard(appName: 'Aethryon Mail'),
          const Padding(
            padding: EdgeInsets.only(top: Space.l, bottom: Space.s),
            child: Text('Provider status'),
          ),
          for (final p in profiles)
            ListTile(
              title: Text(p.displayName),
              subtitle: Text(p.userNote ?? p.overall.note ?? ''),
              trailing: StatusBadge(
                p.overall.status.name,
                tone: _tone(p.overall.status),
              ),
            ),
        ],
      ),
    );
  }
}
