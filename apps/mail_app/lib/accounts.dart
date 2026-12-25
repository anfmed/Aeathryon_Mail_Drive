import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_design/aethryon_design.dart';
import 'package:flutter/material.dart';
import 'package:mail_core/mail_core.dart';
import 'package:mail_imap/mail_imap.dart';

import 'package:aethryon_store/aethryon_store.dart' show SqliteOutbox;

import 'demo.dart';
import 'services.dart';

class MailSession {
  final MailTransport transport;
  final MailStore store;
  final String fromAddress;
  final bool persistent;
  final SendQueue queue;
  MailSession(
    this.transport,
    this.store,
    this.fromAddress, {
    this.persistent = false,
    SendQueue? queue,
  }) : queue = queue ?? SendQueue(MemoryOutboxRepository());
}

/// The "client" (provider family) an account belongs to: google, yahoo, icloud, microsoft, other...
String clientIdOf(AccountRecord r) {
  final c = r.settings['client'];
  if (c != null && c.isNotEmpty) return c;
  final d = domainOf(r.settings['username'] ?? '');
  return (d == null ? null : builtinFor(d)?.clientId) ?? 'other';
}

String clientLabelOf(String id) => id == 'demo' ? 'Demo' : clientLabel(id);

/// Groups accounts by client, keeping first-seen order. The demo account is only included on request.
List<SwitcherClient> groupClients(
  List<AccountRecord> records, {
  required bool showDemo,
}) {
  final order = <String>[];
  final map = <String, List<SwitcherAccount>>{};
  void add(String client, String id, String label) {
    if (!map.containsKey(client)) order.add(client);
    (map[client] ??= []).add(SwitcherAccount(id, label));
  }

  for (final r in records) {
    add(clientIdOf(r), r.id, r.settings['username'] ?? r.label);
  }
  if (showDemo) add('demo', demoAccount, 'demo@example.invalid');
  return [
    for (final c in order)
      SwitcherClient(
        id: c,
        label: clientLabelOf(c),
        icon: c == 'demo' ? Icons.science_outlined : Icons.alternate_email,
        accounts: map[c]!,
      ),
  ];
}

class MailAccounts {
  final MailServices services;
  final AccountVault vault;
  final Map<String, MailSession> _sessions = {};
  MailAccounts(this.services)
    : vault = AccountVault(services.secureStore, 'aethryon.mail');

  Future<List<AccountRecord>> list() => vault.list();

  MailSession demoSession() => _sessions.putIfAbsent(
    demoAccount,
    () => MailSession(
      buildDemoTransport(),
      MemoryMailStore(),
      'demo@example.invalid',
    ),
  );

  MailSession sessionFor(String id, List<AccountRecord> records, MailDb db) {
    if (id == demoAccount) return demoSession();
    final r = records.firstWhere((e) => e.id == id);
    return _sessions.putIfAbsent(id, () {
      final s = r.settings;
      final config = ImapSmtpConfig(
        imapHost: s['imapHost']!,
        imapPort: int.parse(s['imapPort']!),
        smtpHost: s['smtpHost']!,
        smtpPort: int.parse(s['smtpPort']!),
        smtpSecure: s['smtpSecure'] == 'true',
        username: s['username']!,
      );
      final MailTransport transport;
      if (s['auth'] == 'oauth') {
        final cfg = oauthProviderById(s['oauthProvider']!)!;
        final src = OAuthTokenSource(
          tokens: SecureTokenStore(services.secureStore, 'aethryon.mail'),
          client: services.httpClient,
          tokenEndpoint: cfg.tokenEndpoint,
          clientId: s['clientId']!,
          clientSecretProvider: () => vault.secret(id),
        );
        transport = services.transportFactory(
          config,
          () => src.accessToken(id),
          useOAuth: true,
        );
      } else {
        transport = services.transportFactory(
          config,
          () async => (await vault.secret(id)) ?? '',
          useOAuth: false,
        );
      }
      final persisted = db.store;
      if (persisted != null) {
        persisted.registerAccount(
          id,
          s['profile'] ?? 'generic_imap',
          s['username']!,
        );
        return MailSession(
          transport,
          persisted,
          s['username']!,
          persistent: true,
          queue: SendQueue(SqliteOutbox(persisted.db)),
        );
      }
      return MailSession(transport, MemoryMailStore(), s['username']!);
    });
  }

  Future<void> remove(String id, MailDb db) async {
    _sessions.remove(id);
    await SecureTokenStore(services.secureStore, 'aethryon.mail').delete(id);
    db.store?.removeAccount(id);
    await vault.remove(id);
  }
}

String explainMailError(Object e) {
  if (e is OAuthError) {
    if (e.code == 'reauth_required')
      return 'Please sign in again for this account.';
    if (e.code == 'access_denied') return 'Sign-in was cancelled.';
    return 'Sign-in failed (${e.code}).';
  }
  return 'Could not reach the mail server.';
}

/// Accounts grouped by client; removing needs confirmation; the demo account only if enabled in Settings.
class AccountsScreen extends StatelessWidget {
  final List<AccountRecord> records;
  final bool showDemo;
  final String? selected;
  final ValueChanged<String> onSelect;
  final Future<void> Function(String id) onRemove;
  final VoidCallback onAdd;
  const AccountsScreen({
    super.key,
    required this.records,
    required this.showDemo,
    required this.selected,
    required this.onSelect,
    required this.onRemove,
    required this.onAdd,
  });

  Future<void> _confirmRemove(BuildContext context, AccountRecord r) async {
    final name = r.settings['username'] ?? r.label;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove $name?'),
        content: const Text(
          'This removes the account, its saved password/sign-in and its saved mail headers from this device. Your mailbox is not touched.',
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
    final groups = groupClients(records, showDemo: showDemo);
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
                          ? const Text('Sample mail (in memory)')
                          : null,
                      selected: selected == a.id,
                      onTap: () => onSelect(a.id),
                      trailing: a.id == demoAccount
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Remove ${a.label}',
                              onPressed: () =>
                                  _confirmRemove(context, byId[a.id]!),
                            ),
                    ),
                ],
              ],
            ),
    );
  }
}
