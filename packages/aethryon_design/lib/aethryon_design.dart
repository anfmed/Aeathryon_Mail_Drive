import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

export 'src/catalog_view.dart';

class Space {
  static const double xs = 4, s = 8, m = 12, l = 16, xl = 24;
}

/// Same language for both apps; each app passes its own seed colour.
ThemeData buildAethryonTheme(Color seed, Brightness brightness) => ThemeData(
  useMaterial3: true,
  colorSchemeSeed: seed,
  brightness: brightness,
  visualDensity: VisualDensity.adaptivePlatformDensity,
  // restrained motion: no fancy page transitions beyond platform defaults
  listTileTheme: const ListTileThemeData(minVerticalPadding: 6),
);

enum Tone { neutral, good, warn, bad }

/// Status is conveyed by text + icon, never by colour alone (accessibility).
class StatusBadge extends StatelessWidget {
  final String label;
  final Tone tone;
  const StatusBadge(this.label, {super.key, this.tone = Tone.neutral});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (icon, color) = switch (tone) {
      Tone.good => (Icons.check_circle_outline, cs.primary),
      Tone.warn => (Icons.info_outline, cs.tertiary),
      Tone.bad => (Icons.block, cs.error),
      Tone.neutral => (Icons.help_outline, cs.outline),
    };
    return Semantics(
      label: 'Status: $label',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: Space.xs),
            Text(label, style: TextStyle(color: color)),
          ],
        ),
      ),
    );
  }
}

/// Startup/memory diagnostics so the owner can measure P-01/P-02/P-03 on a real device.
/// First-frame time is measured from main() (excludes engine start); use
/// docs/MEASUREMENT_PROTOCOL.md for true cold-start numbers.
class StartupTimer {
  static final Stopwatch _sw = Stopwatch();
  static int? firstFrameMs;
  static void start() => _sw.start();
  static void install() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => firstFrameMs ??= _sw.elapsedMilliseconds,
    );
  }
}

String diagnosticsText(String appName) {
  String mb(int b) => (b / (1024 * 1024)).toStringAsFixed(0);
  var rss = 'n/a';
  try {
    rss =
        'now ${mb(ProcessInfo.currentRss)} MB, peak ${mb(ProcessInfo.maxRss)} MB';
  } catch (_) {}
  return '$appName diagnostics\n'
      'First frame (from main): ${StartupTimer.firstFrameMs ?? 'n/a'} ms\n'
      'Memory (RSS): $rss\n'
      'Platform: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
}

class DiagnosticsCard extends StatefulWidget {
  final String appName;
  const DiagnosticsCard({super.key, required this.appName});
  @override
  State<DiagnosticsCard> createState() => _DiagnosticsCardState();
}

class _DiagnosticsCardState extends State<DiagnosticsCard> {
  @override
  Widget build(BuildContext context) {
    final text = diagnosticsText(widget.appName);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Diagnostics', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Space.s),
            SelectableText(text),
            const SizedBox(height: Space.s),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () => setState(() {}),
                  child: const Text('Refresh'),
                ),
                const SizedBox(width: Space.s),
                OutlinedButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: text)),
                  child: const Text('Copy'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Client -> account switcher (the product's core: many clients, each with many accounts).
// ---------------------------------------------------------------------------------------------

class SwitcherAccount {
  final String id;
  final String label;
  const SwitcherAccount(this.id, this.label);
}

/// A "client" is a provider family (Google, Yahoo, iCloud, Nextcloud, ...) holding any number of accounts.
class SwitcherClient {
  final String id;
  final String label;
  final IconData icon;
  final List<SwitcherAccount> accounts;
  const SwitcherClient({
    required this.id,
    required this.label,
    required this.icon,
    required this.accounts,
  });
}

class PillChip extends StatelessWidget {
  final String label;
  final Widget? leading;
  final bool selected;
  final VoidCallback onTap;
  final String? semanticsLabel;
  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: Space.s),
      child: Semantics(
        button: true,
        selected: selected,
        label: semanticsLabel ?? label,
        child: ExcludeSemantics(
          child: Material(
            color: selected
                ? cs.secondaryContainer
                : cs.surfaceContainerHighest,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: Space.s),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected
                              ? cs.onSecondaryContainer
                              : cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AccountAvatar extends StatelessWidget {
  final String label;
  final double radius;
  const AccountAvatar(this.label, {super.key, this.radius = 12});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = label.trim();
    return CircleAvatar(
      radius: radius,
      backgroundColor: cs.primaryContainer,
      child: Text(
        t.isEmpty ? '?' : t[0].toUpperCase(),
        style: TextStyle(fontSize: radius, color: cs.onPrimaryContainer),
      ),
    );
  }
}

/// Row 1: clients (+ optional "All"), and "Add". Row 2 (only when the selected client has 2+ accounts):
/// that client's accounts. Switching is always one tap.
class ClientAccountSwitcher extends StatelessWidget {
  final List<SwitcherClient> clients;
  final String? selectedClientId;
  final String? selectedAccountId;
  final bool showAll;
  final bool allSelected;
  final String allLabel;
  final ValueChanged<String> onSelectClient;
  final void Function(String clientId, String accountId) onSelectAccount;
  final VoidCallback? onSelectAll;
  final VoidCallback onAdd;
  const ClientAccountSwitcher({
    super.key,
    required this.clients,
    required this.selectedClientId,
    required this.selectedAccountId,
    required this.onSelectClient,
    required this.onSelectAccount,
    required this.onAdd,
    this.showAll = false,
    this.allSelected = false,
    this.allLabel = 'All',
    this.onSelectAll,
  });

  @override
  Widget build(BuildContext context) {
    SwitcherClient? sel;
    for (final c in clients) {
      if (c.id == selectedClientId) sel = c;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: Space.m,
              vertical: Space.xs,
            ),
            children: [
              if (showAll && clients.isNotEmpty)
                PillChip(
                  key: const Key('switch_all'),
                  label: allLabel,
                  leading: const Icon(Icons.all_inbox_outlined, size: 18),
                  selected: allSelected,
                  onTap: onSelectAll ?? () {},
                ),
              for (final c in clients)
                PillChip(
                  key: Key('client_${c.id}'),
                  label: '${c.label} (${c.accounts.length})',
                  leading: Icon(c.icon, size: 18),
                  selected: !allSelected && c.id == selectedClientId,
                  onTap: () => onSelectClient(c.id),
                ),
              PillChip(
                key: const Key('switch_add'),
                label: 'Add',
                semanticsLabel: 'Add an account',
                leading: const Icon(Icons.add, size: 18),
                selected: false,
                onTap: onAdd,
              ),
            ],
          ),
        ),
        if (!allSelected && sel != null && sel.accounts.length > 1)
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: Space.m,
                vertical: Space.xs,
              ),
              children: [
                for (final a in sel.accounts)
                  PillChip(
                    key: Key('account_${a.id}'),
                    label: a.label,
                    leading: AccountAvatar(a.label),
                    selected: a.id == selectedAccountId,
                    onTap: () => onSelectAccount(sel!.id, a.id),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
