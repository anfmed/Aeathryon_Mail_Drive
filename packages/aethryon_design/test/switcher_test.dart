import 'package:aethryon_design/aethryon_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const clients = [
  SwitcherClient(
    id: 'google',
    label: 'Google',
    icon: Icons.mail,
    accounts: [
      SwitcherAccount('g1', 'a@gmail.com'),
      SwitcherAccount('g2', 'b@gmail.com'),
    ],
  ),
  SwitcherClient(
    id: 'yahoo',
    label: 'Yahoo',
    icon: Icons.mail_outline,
    accounts: [SwitcherAccount('y1', 'c@yahoo.com')],
  ),
];

Widget host({
  String? client = 'google',
  String? account = 'g1',
  bool all = false,
  bool showAll = true,
  List<String>? log,
}) {
  final l = log ?? <String>[];
  return MaterialApp(
    home: Scaffold(
      body: ClientAccountSwitcher(
        clients: clients,
        selectedClientId: client,
        selectedAccountId: account,
        showAll: showAll,
        allSelected: all,
        allLabel: 'All inboxes',
        onSelectClient: (c) => l.add('client:$c'),
        onSelectAccount: (c, a) => l.add('account:$c/$a'),
        onSelectAll: () => l.add('all'),
        onAdd: () => l.add('add'),
      ),
    ),
  );
}

void main() {
  testWidgets('shows every client with its account count, plus All and Add', (
    t,
  ) async {
    await t.pumpWidget(host());
    expect(find.text('Google (2)'), findsOneWidget);
    expect(find.text('Yahoo (1)'), findsOneWidget);
    expect(find.text('All inboxes'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
  });

  testWidgets('the account row appears only for a client with 2+ accounts', (
    t,
  ) async {
    await t.pumpWidget(host());
    expect(find.text('a@gmail.com'), findsOneWidget);
    expect(find.text('b@gmail.com'), findsOneWidget);
    await t.pumpWidget(host(client: 'yahoo', account: 'y1'));
    expect(
      find.text('c@yahoo.com'),
      findsNothing,
    ); // a single account needs no second row
  });

  testWidgets('one tap switches client, account, All, and starts Add', (
    t,
  ) async {
    final log = <String>[];
    await t.pumpWidget(host(log: log));
    await t.tap(find.byKey(const Key('client_yahoo')));
    await t.tap(find.byKey(const Key('account_g2')));
    await t.tap(find.byKey(const Key('switch_all')));
    await t.tap(find.byKey(const Key('switch_add')));
    expect(log, ['client:yahoo', 'account:google/g2', 'all', 'add']);
  });

  testWidgets(
    '"All" hides the account row and is hidden when showAll is false',
    (t) async {
      await t.pumpWidget(host(all: true));
      expect(find.text('a@gmail.com'), findsNothing);
      await t.pumpWidget(host(showAll: false));
      expect(find.text('All inboxes'), findsNothing);
    },
  );

  testWidgets('accessibility: every chip is at least 48dp and labelled', (
    t,
  ) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(host());
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    expect(find.bySemanticsLabel('Add an account'), findsOneWidget);
    h.dispose();
  });

  testWidgets(
    'provider catalog: sections, badges, every row tappable, accessible',
    (t) async {
      final h = t.ensureSemantics();
      final taps = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProviderCatalogView(
              sections: [
                CatalogSection(
                  title: 'Sign in',
                  entries: [
                    CatalogEntry(
                      id: 'a',
                      title: 'Alpha',
                      subtitle: 'Continue with Alpha',
                      badge: 'Ready',
                      tone: Tone.good,
                      onTap: () => taps.add('a'),
                    ),
                  ],
                ),
                CatalogSection(
                  title: 'Not possible',
                  caption: 'and why',
                  entries: [
                    CatalogEntry(
                      id: 'b',
                      title: 'Beta',
                      badge: 'Not possible',
                      tone: Tone.bad,
                      onTap: () => taps.add('b'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('and why'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      await t.tap(find.byKey(const Key('cat_a')));
      await t.tap(find.byKey(const Key('cat_b')));
      expect(taps, ['a', 'b']);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      h.dispose();
    },
  );
}
