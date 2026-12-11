import 'dart:convert';

import 'package:aethryon_auth/aethryon_auth.dart';
import 'package:aethryon_brand/aethryon_brand.dart';
import 'package:aethryon_platform/aethryon_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_app/main.dart';

import 'helpers.dart';

Widget app({
  SecureStore? store,
  RecordingOpener? opener,
  OAuthClients clients = const OAuthClients(),
}) => MailApp(
  services: testServices(store: store, opener: opener, clients: clients),
);

SeededStore demoStore() => SeededStore.mail(showDemo: true);

Future<void> signIn(WidgetTester t, String email, String password) async {
  await t.enterText(find.byKey(const Key('email')), email);
  await t.enterText(find.byKey(const Key('password')), password);
  await t.ensureVisible(find.byKey(const Key('signin')));
  await t.tap(find.byKey(const Key('signin')));
  await t.pumpAndSettle();
}

void main() {
  group('first run & sign-in', () {
    testWidgets('no demo by default: the sign-in screen is the home screen', (
      t,
    ) async {
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      expect(find.text('Add your email'), findsOneWidget);
      expect(find.byKey(const Key('google_btn')), findsOneWidget);
      expect(find.byKey(const Key('email')), findsOneWidget);
      expect(find.byKey(const Key('password')), findsOneWidget);
      expect(find.text('Lunch?'), findsNothing);
    });

    testWidgets(
      'welcome shows once, then the sign-in screen; stays closed after a restart',
      (t) async {
        final store = SeededStore.mail(welcomeDone: false);
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsOneWidget);
        expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
        await t.tap(find.text('Get Started'));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsNothing);
        expect(find.byKey(const Key('google_btn')), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        expect(find.text('Welcome!'), findsNothing);
        expect(
          jsonDecode(store.m['aethryon.mail.settings']!)['welcomeDone'],
          true,
        );
      },
    );

    testWidgets(
      'Continue with Google explains itself when the app owner has not set it up',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('google_btn')));
        await t.pumpAndSettle();
        expect(
          find.text('Google sign-in is not set up in this build'),
          findsOneWidget,
        );
        expect(find.textContaining('App Password'), findsOneWidget);
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
        expect(
          find.text('Google sign-in is not set up in this build'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'the Microsoft button appears only when a Microsoft client id is configured',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        expect(find.byKey(const Key('ms_btn')), findsNothing);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(
          app(clients: const OAuthClients(microsoftClientId: 'ms-id')),
        );
        await t.pumpAndSettle();
        expect(find.byKey(const Key('ms_btn')), findsOneWidget);
      },
    );

    testWidgets(
      'typing the address shows provider advice instantly (no network); servers fill in',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('email')), 'me@gmail.com');
        await t.pump();
        expect(find.byKey(const Key('note')), findsOneWidget);
        expect(find.textContaining('Continue with Google'), findsWidgets);
        expect(
          find.text('App password'),
          findsOneWidget,
        ); // the field is relabelled
      },
    );

    testWidgets(
      'email + password (iCloud): signs in, saves the account, opens its inbox',
      (t) async {
        final store = SeededStore.mail();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await signIn(t, 'me@icloud.com', 'app-pass');
        expect(find.text('Hello me@icloud.com'), findsOneWidget);
        expect(find.byKey(const Key('account_label')), findsOneWidget);
        final v = AccountVault(store, 'aethryon.mail');
        final r = (await v.list()).single;
        expect(r.settings['client'], 'icloud');
        expect(r.settings['imapHost'], 'imap.mail.me.com');
        expect(r.settings.values.any((x) => x.contains('app-pass')), isFalse);
        expect(await v.secret(r.id), 'app-pass');
      },
    );

    testWidgets(
      'a wrong password is rejected BEFORE saving, with a helpful message',
      (t) async {
        final store = SeededStore.mail();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await signIn(t, 'me@gmail.com', 'wrong');
        expect(find.byKey(const Key('error')), findsOneWidget);
        expect(find.textContaining("Couldn't sign in"), findsOneWidget);
        expect(find.textContaining('App Password'), findsWidgets);
        expect(await AccountVault(store, 'aethryon.mail').list(), isEmpty);
      },
    );

    testWidgets(
      'an unknown domain falls back to a guess, signs in and saves it under "Other"',
      (t) async {
        final store = SeededStore.mail();
        await t.pumpWidget(app(store: store));
        await t.pumpAndSettle();
        await signIn(t, 'me@example.org', 'pw');
        expect(find.text('Hello me@example.org'), findsOneWidget);
        final r = (await AccountVault(store, 'aethryon.mail').list()).single;
        expect(
          [
            r.settings['client'],
            r.settings['imapHost'],
            r.settings['smtpHost'],
          ],
          ['other', 'imap.example.org', 'smtp.example.org'],
        );
      },
    );

    testWidgets(
      'Microsoft/Outlook addresses are refused for passwords with a clear pointer; Proton cannot run on a phone',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await signIn(t, 'me@hotmail.com', 'pw');
        expect(find.textContaining('Continue with Microsoft'), findsWidgets);
        await signIn(t, 'me@proton.me', 'pw');
        expect(find.textContaining('Bridge'), findsWidgets);
      },
    );

    testWidgets(
      'the same account cannot be added twice; bad input is caught locally',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_add')));
        await t.pumpAndSettle();
        await signIn(t, 'A@Gmail.com', 'pw');
        expect(find.text('This account is already added.'), findsOneWidget);
        await signIn(t, 'not-an-email', 'pw');
        expect(find.text('Enter a valid email address.'), findsOneWidget);
      },
    );
  });

  group('many clients, many accounts', () {
    testWidgets(
      'clients with counts, one-tap switching between accounts and clients',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        expect(find.text('Google (2)'), findsOneWidget);
        expect(find.text('Yahoo (1)'), findsOneWidget);
        expect(find.text('Hello a@gmail.com'), findsOneWidget);
        await t.tap(find.byKey(const Key('account_g2')));
        await t.pumpAndSettle();
        expect(find.text('Hello b@gmail.com'), findsOneWidget);
        await t.tap(find.byKey(const Key('client_yahoo')));
        await t.pumpAndSettle();
        expect(find.text('Hello c@yahoo.com'), findsOneWidget);
        await t.tap(find.byKey(const Key('client_google')));
        await t.pumpAndSettle();
        expect(
          find.text('Hello b@gmail.com'),
          findsOneWidget,
        ); // remembers the last Google account
      },
    );

    testWidgets(
      'All inboxes merges every account; a message opens with ITS account',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_all')));
        await t.pumpAndSettle();
        for (final who in ['a@gmail.com', 'b@gmail.com', 'c@yahoo.com']) {
          expect(find.text('Hello $who'), findsOneWidget);
        }
        await t.tap(find.text('Hello c@yahoo.com'));
        await t.pumpAndSettle();
        expect(find.text('Body of c@yahoo.com'), findsOneWidget);
      },
    );

    testWidgets(
      'adding another account from the switcher jumps straight into it',
      (t) async {
        await t.pumpWidget(app(store: await multiAccountStore()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('switch_add')));
        await t.pumpAndSettle();
        expect(find.text('Add an email account'), findsOneWidget);
        await signIn(t, 'z@icloud.com', 'pw');
        expect(find.text('Hello z@icloud.com'), findsOneWidget);
        expect(find.text('iCloud (1)'), findsOneWidget);
        expect(find.text('Google (2)'), findsOneWidget);
      },
    );

    testWidgets('Accounts tab groups by client and removing keeps the others', (
      t,
    ) async {
      final store = await multiAccountStore();
      await t.pumpWidget(app(store: store));
      await t.pumpAndSettle();
      await t.tap(find.text('Accounts'));
      await t.pumpAndSettle();
      expect(find.text('Google (2)'), findsWidgets);
      await t.tap(find.byTooltip('Remove c@yahoo.com'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(
        (await AccountVault(store, 'aethryon.mail').list()).map((r) => r.id),
        ['g1', 'g2'],
      );
    });
  });

  group('demo & settings', () {
    testWidgets('the demo account is a Settings opt-in', (t) async {
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      await t.tap(find.text('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('show_demo')));
      await t.pumpAndSettle();
      await t.tap(find.text('Inbox'));
      await t.pumpAndSettle();
      expect(find.text('Lunch?'), findsOneWidget);
    });

    testWidgets('demo inbox syncs and flags the conversation', (t) async {
      await t.pumpWidget(app(store: demoStore()));
      await t.pumpAndSettle();
      expect(find.text('Welcome'), findsOneWidget);
      expect(find.text('Lunch?'), findsOneWidget);
      expect(find.text('Conversation'), findsNWidgets(2));
    });

    testWidgets('message view downloads the body and shows plain text only', (
      t,
    ) async {
      await t.pumpWidget(app(store: demoStore()));
      await t.pumpAndSettle();
      await t.tap(find.text('Welcome'));
      await t.pumpAndSettle();
      expect(find.textContaining('Welcome to Aethryon Mail'), findsWidgets);
      expect(find.textContaining('alert'), findsNothing);
      expect(find.textContaining('tracker.example'), findsNothing);
    });

    testWidgets('compose rejects empty recipient', (t) async {
      await t.pumpWidget(app(store: demoStore()));
      await t.pumpAndSettle();
      await t.tap(find.text('Compose'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(find.text('Add at least one valid recipient.'), findsOneWidget);
    });

    testWidgets(
      'settings: Proton needs a companion; storage problem explained; diagnostics',
      (t) async {
        await t.pumpWidget(app());
        await t.pumpAndSettle();
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        expect(find.textContaining('disabled in tests'), findsOneWidget);
        expect(find.text('Diagnostics'), findsOneWidget);
        await t.scrollUntilVisible(
          find.text('Proton Mail (via Bridge)'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('requiresCompanion'), findsOneWidget);
      },
    );

    testWidgets('saving the auto-refresh interval keeps the welcome flag', (
      t,
    ) async {
      final store = SeededStore.mail();
      await t.pumpWidget(app(store: store));
      await t.pumpAndSettle();
      await t.tap(find.text('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('autorefresh')));
      await t.pumpAndSettle();
      await t.tap(find.text('Every 30 min').last);
      await t.pumpAndSettle();
      final saved = jsonDecode(
        store.m['aethryon.mail.settings']!,
      ) as Map<String, dynamic>;
      expect(saved['autoRefreshMinutes'], 30);
      expect(saved['welcomeDone'], true);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'about: credits, dynamic version; both actions open the configured urls',
      (t) async {
        final o = RecordingOpener();
        await t.pumpWidget(app(opener: o));
        await t.pumpAndSettle();
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        await t.tap(find.text('About'));
        await t.pumpAndSettle();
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
      'Support button sits in the Inbox toolbar, beside (not over) refresh, and opens the same url',
      (t) async {
        final o = RecordingOpener();
        await t.pumpWidget(app(store: demoStore(), opener: o));
        await t.pumpAndSettle();
        final support = t.getRect(find.byKey(const Key('support_button')));
        final refresh = t.getRect(find.byTooltip('Check for new mail'));
        final title = t.getRect(find.text('Aethryon Mail'));
        expect(support.overlaps(refresh), isFalse);
        expect(support.overlaps(title), isFalse);
        expect(support.right <= refresh.left + 1, isTrue);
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
      'accessibility: tap targets and labels (Inbox with the account switcher)',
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
