import 'dart:convert';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:drive_app/main.dart';
import 'package:drive_app/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Widget app({
  SecureStore? store,
  Future<DriveDb> Function()? openDb,
  RecordingOpener? opener,
  OAuthClients clients = const OAuthClients(),
}) => DriveApp(
  services: testServices(
    store: store,
    openDb: openDb,
    opener: opener,
    clients: clients,
  ),
);

SeededStore demoStore() => SeededStore.drive(showDemo: true);

Future<void> webdavSignIn(
  WidgetTester t,
  String url,
  String user,
  String pw,
) async {
  await t.enterText(find.byKey(const Key('url')), url);
  await t.enterText(find.byKey(const Key('user')), user);
  await t.enterText(find.byKey(const Key('password')), pw);
  await t.ensureVisible(find.byKey(const Key('signin')));
  await t.tap(find.byKey(const Key('signin')));
  await t.pumpAndSettle();
}

void main() {
  group('first run & adding accounts', () {
    testWidgets(
      'no demo by default: "Connect your cloud storage" is the home screen',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        expect(find.text('Connect your cloud storage'), findsOneWidget);
        expect(find.byKey(const Key('add_google')), findsOneWidget);
        expect(find.byKey(const Key('add_webdav')), findsOneWidget);
        expect(
          find.text('Coming soon'),
          findsOneWidget,
        ); // MEGA is shown honestly as not available yet
        expect(find.text('Documents'), findsNothing);
      },
    );

    testWidgets(
      'welcome shows once, then the add-account home; stays closed after a restart',
      (t) async {
        final store = SeededStore.drive(welcomeDone: false);
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsOneWidget);
        expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
        await t.tap(find.text('Get Started'));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsNothing);
        expect(find.byKey(const Key('add_google')), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsNothing);
        expect(
          jsonDecode(store.m['aethryon.drive.settings']!)['welcomeDone'],
          true,
        );
      },
    );

    testWidgets(
      'Continue with Google explains itself when the app owner has not set it up',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('add_google')));
        await t.pumpAndSettle();
        expect(
          find.text('Google sign-in is not set up in this build'),
          findsOneWidget,
        );
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
        expect(
          find.text('Google sign-in is not set up in this build'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Nextcloud: a bare server name + username + password signs in, saves and opens the drive',
      (t) async {
        final store = SeededStore.drive();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('add_webdav')));
        await t.pumpAndSettle();
        await webdavSignIn(t, 'cloud.example.com', 'me', 'app-pass');
        expect(find.text('me @ cloud.example.com notes.txt'), findsOneWidget);
        final v = AccountVault(store, 'aethryon.drive');
        final r = (await v.list()).single;
        expect(
          r.settings['url'],
          'https://cloud.example.com/remote.php/dav/files/me/',
        );
        expect(r.settings.values.any((x) => x.contains('app-pass')), isFalse);
        expect(await v.secret(r.id), 'app-pass');
      },
    );

    testWidgets(
      'bad input is caught locally; a wrong password is refused before saving; duplicates are refused',
      (t) async {
        final store = await multiAccountStore();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_add')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('add_webdav')));
        await t.pumpAndSettle();
        await webdavSignIn(t, '', '', '');
        expect(find.text('Enter the server address.'), findsOneWidget);
        await webdavSignIn(t, 'http://cloud.example.org', 'me', 'pw');
        expect(
          find.text('Enter a valid https:// server address.'),
          findsOneWidget,
        );
        await webdavSignIn(t, 'other.example.org', 'me', 'wrong');
        expect(find.textContaining('refused the login'), findsOneWidget);
        expect((await AccountVault(store, 'aethryon.drive').list()).length, 3);
        await webdavSignIn(t, 'cloud.example.com', 'me', 'pw');
        expect(find.text('This account is already added.'), findsOneWidget);
      },
    );

    testWidgets(
      'experimental providers appear only after switching them on in Settings',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        expect(find.byKey(const Key('add_dropbox')), findsNothing);
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('experimental')));
        await t.pumpAndSettle();
        await t.tap(find.text('Files'));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('add_dropbox')), findsOneWidget);
        expect(find.byKey(const Key('add_onedrive')), findsOneWidget);
        await t.tap(find.byKey(const Key('add_dropbox')));
        await t.pumpAndSettle();
        await t.tap(find.text('Sign in with browser'));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('error')), findsOneWidget);
      },
    );
  });

  group('many clients, many accounts', () {
    testWidgets(
      'clients with counts; one-tap switching between accounts and clients (remembers the last one)',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        expect(find.text('Google Drive (2)'), findsOneWidget);
        expect(find.text('Nextcloud / WebDAV (1)'), findsOneWidget);
        expect(find.text('a@gmail.com notes.txt'), findsOneWidget);
        await t.tap(find.byKey(const Key('account_gd2')));
        await t.pumpAndSettle();
        expect(find.text('b@gmail.com notes.txt'), findsOneWidget);
        await t.tap(find.byKey(const Key('client_webdav')));
        await t.pumpAndSettle();
        expect(find.text('me @ cloud.example.com notes.txt'), findsOneWidget);
        await t.tap(find.byKey(const Key('client_google')));
        await t.pumpAndSettle();
        expect(find.text('b@gmail.com notes.txt'), findsOneWidget);
      },
    );

    testWidgets(
      'adding from the switcher jumps straight into the new account',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_add')));
        await t.pumpAndSettle();
        expect(find.text('Add a storage account'), findsOneWidget);
        await t.tap(find.byKey(const Key('add_webdav')));
        await t.pumpAndSettle();
        await webdavSignIn(t, 'other.example.org', 'sam', 'pw');
        expect(find.text('sam @ other.example.org notes.txt'), findsOneWidget);
        expect(find.text('Nextcloud / WebDAV (2)'), findsOneWidget);
      },
    );

    testWidgets(
      'Accounts tab groups by client; removing one keeps the others',
      (t) async {
        final store = await multiAccountStore();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await t.tap(find.text('Accounts'));
        await t.pumpAndSettle();
        expect(find.text('Google Drive (2)'), findsWidgets);
        await t.tap(find.byTooltip('Remove b@gmail.com'));
        await t.pumpAndSettle();
        await t.tap(find.text('Remove'));
        await t.pumpAndSettle();
        expect(
          (await AccountVault(store, 'aethryon.drive').list()).map((r) => r.id),
          ['gd1', 'w1'],
        );
        expect(find.byTooltip('Run self-test for a@gmail.com'), findsOneWidget);
      },
    );
  });

  group('demo, settings, branding', () {
    testWidgets('the demo account is a Settings opt-in', (t) async {
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      await t.tap(find.text('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('show_demo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Files'));
      await t.pumpAndSettle();
      expect(find.text('Documents'), findsOneWidget);
    });

    testWidgets(
      'lists folders first, opens a folder, offers up-navigation (demo)',
      (t) async {
        await t.pumpWidget(app(store: demoStore()));
        await t.pumpAndSettle();
        expect(find.text('Documents'), findsOneWidget);
        expect(find.text('readme.md'), findsOneWidget);
        await t.tap(find.text('Documents'));
        await t.pumpAndSettle();
        expect(find.text('notes.txt'), findsOneWidget);
        expect(find.byTooltip('Up one folder'), findsOneWidget);
      },
    );

    testWidgets('trash asks for confirmation and offers undo (demo)', (
      t,
    ) async {
      await t.pumpWidget(app(store: demoStore()));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Move readme.md to trash'));
      await t.pumpAndSettle();
      expect(find.text('Move to trash'), findsOneWidget);
      await t.tap(find.text('Move to trash'));
      await t.pumpAndSettle();
      expect(find.text('readme.md'), findsNothing);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(find.text('readme.md'), findsOneWidget);
    });

    testWidgets(
      'settings: provider status never shows unverified as supported; storage problem is explained',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        expect(find.textContaining('disabled in tests'), findsOneWidget);
        expect(find.text('Diagnostics'), findsOneWidget);
        await t.scrollUntilVisible(
          find.text('webdav'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('unverified'), findsWidgets);
        expect(find.text('full'), findsNothing);
      },
    );

    testWidgets('transfers and search show honest empty/unavailable states', (
      t,
    ) async {
      await t.pumpWidget(app());
      await t.tap(find.text('Transfers'));
      await t.pumpAndSettle();
      expect(find.text('No transfers yet.'), findsOneWidget);
      await t.tap(find.text('Search'));
      await t.pumpAndSettle();
      expect(find.textContaining('encrypted local database'), findsOneWidget);
    });

    testWidgets('welcome completion does not erase other saved preferences', (
      t,
    ) async {
      final store = SeededStore({
        'aethryon.drive.settings': jsonEncode({'experimental': true}),
      });
      await t.pumpWidget(app(store: store));
      await t.pumpAndSettle();
      await t.tap(find.text('Get Started'));
      await t.pumpAndSettle();
      final saved = jsonDecode(
        store.m['aethryon.drive.settings']!,
      ) as Map<String, dynamic>;
      expect([saved['welcomeDone'], saved['experimental']], [true, true]);
    });

    testWidgets(
      'about: credits and dynamic version; both actions open the configured urls',
      (t) async {
        final o = RecordingOpener();
        await t.pumpWidget(app(opener: o));
        await t.pumpAndSettle();
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        await t.tap(find.text('About'));
        await t.pumpAndSettle();
        expect(find.text('DEVELOPED BY'), findsOneWidget);
        expect(find.text('Md. Shakil Hossain'), findsOneWidget);
        expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
        await t.tap(find.byKey(const Key('about_get_in_touch')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('about_support')));
        await t.pumpAndSettle();
        expect(o.opened.map((u) => u.toString()), [
          defaultLinks.getInTouchUrl,
          defaultLinks.supportUrl,
        ]);
      },
    );

    testWidgets(
      'the Support button (Files toolbar) opens the same support url and does not overlap the title',
      (t) async {
        final o = RecordingOpener();
        await t.pumpWidget(app(store: demoStore(), opener: o));
        await t.pumpAndSettle();
        final support = t.getRect(find.byKey(const Key('support_button')));
        final title = t.getRect(find.text('Aethryon Drive'));
        expect(support.overlaps(title), isFalse);
        await t.tap(find.byKey(const Key('support_button')));
        await t.pumpAndSettle();
        expect(o.opened.single.toString(), defaultLinks.supportUrl);
      },
    );

    testWidgets('settings offers Send feedback', (t) async {
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      await t.tap(find.text('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send feedback'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('message')), findsOneWidget);
    });

    testWidgets(
      'accessibility: tap targets and labels (Files with the account switcher)',
      (t) async {
        final handle = t.ensureSemantics();
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      },
    );
  });
}
