import 'dart:convert';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:drive_app/main.dart';
import 'package:drive_app/services.dart';
import 'package:flutter/foundation.dart';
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

Finder _list() => find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

/// The catalog is a long lazy list: scroll the row into view first.
Future<void> tapCat(WidgetTester t, String id) async {
  final f = find.byKey(Key('cat_$id'));
  await t.scrollUntilVisible(f, 300, scrollable: _list());
  await t.tap(f);
  await t.pumpAndSettle();
}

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
  group('first run & the provider catalog', () {
    testWidgets(
      'no demo by default: the catalog of providers is the home screen, with honest badges',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        expect(find.text('Connect your cloud storage'), findsOneWidget);
        expect(find.byKey(const Key('cat_google_drive')), findsOneWidget);
        expect(find.text('Documents'), findsNothing);
        await t.scrollUntilVisible(
          find.byKey(const Key('cat_icloud_drive')),
          300,
          scrollable: _list(),
        );
        expect(find.text('Not possible'), findsWidgets);
        expect(find.text('Not possible — and why'), findsOneWidget);
        await t.scrollUntilVisible(
          find.byKey(const Key('cat_mega')),
          -300,
          scrollable: _list(),
        );
        expect(
          find.text('Desktop'),
          findsWidgets,
        ); // MEGA / rclone need a helper program
      },
    );

    testWidgets(
      'welcome shows once, then the catalog; stays closed after a restart',
      (t) async {
        final store = SeededStore.drive(welcomeDone: false);
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsOneWidget);
        await t.tap(find.text('Get Started'));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsNothing);
        expect(find.byKey(const Key('cat_google_drive')), findsOneWidget);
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
        await t.tap(find.byKey(const Key('cat_google_drive')));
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
      'planned and impossible providers explain why — and where the fact comes from',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await tapCat(t, 'box');
        expect(find.textContaining('Needs its own adapter'), findsOneWidget);
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
        await tapCat(t, 'icloud_drive');
        expect(find.textContaining('no public access'), findsOneWidget);
        expect(find.textContaining('Source: UNVERIFIED'), findsOneWidget);
      },
    );

    testWidgets(
      'Nextcloud: a bare server name + username + password signs in, saves and opens the drive',
      (t) async {
        final store = SeededStore.drive();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await tapCat(t, 'nextcloud');
        await webdavSignIn(t, 'cloud.example.com', 'me', 'app-pass');
        expect(find.text('me @ cloud.example.com notes.txt'), findsOneWidget);
        final v = AccountVault(store, 'aethryon.drive');
        final r = (await v.list()).single;
        expect(
          r.settings['url'],
          'https://cloud.example.com/remote.php/dav/files/me/',
        );
        expect(r.settings['client'], 'nextcloud');
        expect(r.settings.values.any((x) => x.contains('app-pass')), isFalse);
        expect(await v.secret(r.id), 'app-pass');
        expect(find.text('Nextcloud (1)'), findsOneWidget);
      },
    );

    testWidgets(
      'a preset (Koofr) has its documented address built in; the account appears under its own client',
      (t) async {
        final store = SeededStore.drive();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await tapCat(t, 'koofr');
        expect(
          find.text('https://app.koofr.net/dav/Koofr'),
          findsOneWidget,
        ); // prefilled address
        await t.enterText(find.byKey(const Key('user')), 'me@x.test');
        await t.enterText(find.byKey(const Key('password')), 'app-pass');
        await t.ensureVisible(find.byKey(const Key('signin')));
        await t.tap(find.byKey(const Key('signin')));
        await t.pumpAndSettle();
        final r = (await AccountVault(store, 'aethryon.drive').list()).single;
        expect(
          [r.settings['url'], r.settings['client']],
          ['https://app.koofr.net/dav/Koofr/', 'koofr'],
        );
        expect(find.text('Koofr (1)'), findsOneWidget);
      },
    );

    testWidgets(
      'MEGA (via MEGAcmd): not on a phone; on a computer a guide + the local address, no password asked',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await tapCat(t, 'mega');
        expect(
          find.textContaining('cannot be used on a phone'),
          findsOneWidget,
        ); // default test platform = Android
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final store = SeededStore.drive();
          await t.pumpWidget(app(store: store));
          await t.pumpAndSettle();
          await tapCat(t, 'mega');
          expect(find.textContaining('mega-webdav'), findsOneWidget);
          expect(find.byKey(const Key('password')), findsNothing);
          await t.enterText(
            find.byKey(const Key('url')),
            'http://127.0.0.1:4443/FR5QHCyJ/My-Folder',
          );
          await t.ensureVisible(find.byKey(const Key('signin')));
          await t.tap(find.byKey(const Key('signin')));
          await t.pumpAndSettle();
          final r = (await AccountVault(store, 'aethryon.drive').list()).single;
          expect(
            [r.settings['url'], r.settings['client'], r.settings['username']],
            ['http://127.0.0.1:4443/FR5QHCyJ/My-Folder/', 'mega', ''],
          );
          expect(find.text('MEGA (1)'), findsOneWidget);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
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
        await tapCat(t, 'nextcloud');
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
        await t.scrollUntilVisible(
          find.byKey(const Key('cat_box')),
          300,
          scrollable: _list(),
        );
        expect(find.byKey(const Key('cat_dropbox')), findsNothing);
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('experimental')));
        await t.pumpAndSettle();
        await t.tap(find.text('Files'));
        await t.pumpAndSettle();
        await tapCat(t, 'dropbox');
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
      'All drives: one card per account (storage shown when the provider gives it); a card opens that drive',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_all')));
        await t.pumpAndSettle();
        for (final id in ['gd1', 'gd2', 'w1']) {
          expect(find.byKey(Key('drive_$id')), findsOneWidget);
        }
        expect(
          find.textContaining('storage information not available'),
          findsWidgets,
        );
        await t.tap(find.byKey(const Key('drive_gd2')));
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
        await tapCat(t, 'nextcloud');
        await webdavSignIn(t, 'other.example.org', 'sam', 'pw');
        expect(find.text('sam @ other.example.org notes.txt'), findsOneWidget);
        expect(find.text('Nextcloud (1)'), findsOneWidget);
        expect(find.text('Nextcloud / WebDAV (1)'), findsOneWidget);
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

    testWidgets(
      'removing accounts while "All drives" is selected falls back to the normal screen',
      (t) async {
        final store = await multiAccountStore();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_all')));
        await t.pumpAndSettle();
        await t.tap(find.text('Accounts'));
        await t.pumpAndSettle();
        for (final who in ['b@gmail.com', 'me @ cloud.example.com']) {
          await t.tap(find.byTooltip('Remove $who'));
          await t.pumpAndSettle();
          await t.tap(find.text('Remove'));
          await t.pumpAndSettle();
        }
        await t.tap(find.text('Files'));
        await t.pumpAndSettle();
        expect(
          find.text('a@gmail.com notes.txt'),
          findsOneWidget,
        ); // not the onboarding catalog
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
          scrollable: _list(),
        );
        expect(find.text('unverified'), findsWidgets);
        expect(find.text('full'), findsNothing);
      },
    );

    testWidgets('transfers and search show honest empty/unavailable states', (
      t,
    ) async {
      await t.pumpWidget(app());
      await t.pumpAndSettle();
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

    testWidgets('accessibility: the provider catalog (first run)', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });
}
