import 'package:mail_core/mail_core.dart';
import 'package:test/test.dart';

class _Fake implements MailTransport {
  final bool failSend;
  final sent = <String>[];
  _Fake({this.failSend = false});
  @override
  Future<void> sendPlain({
    required String fromName,
    required String fromAddress,
    required List<String> to,
    required String subject,
    required String body,
  }) async {
    if (failSend) throw StateError('smtp down');
    sent.add(subject);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test(
    'catalog: ids and domains are unique; every usable entry names its servers',
    () {
      expect(mailCatalog.map((e) => e.id).toSet().length, mailCatalog.length);
      final domains = [for (final e in mailCatalog) ...e.domains];
      expect(domains.toSet().length, domains.length);
      for (final e in mailCatalog.where((e) => e.usable && e.id != 'other')) {
        expect(e.imapHost, isNotEmpty, reason: e.id);
        expect(e.smtpHost, isNotEmpty, reason: e.id);
      }
      expect(mailCatalog.every((e) => e.verification.isNotEmpty), isTrue);
    },
  );

  test('catalog is honest: no-IMAP providers are marked unsupported, Proton needs a bridge, Gmail/Outlook need OAuth', () {
    expect(mailProviderById('tuta')!.support, MailSupport.notSupported);
    expect(mailProviderById('hey')!.support, MailSupport.notSupported);
    expect(mailProviderById('proton')!.support, MailSupport.bridge);
    expect(mailProviderById('gmail')!.oauthProvider, 'google_mail');
    expect(mailProviderById('outlook')!.oauthProvider, 'microsoft_mail');
    expect(mailProviderById('outlook')!.smtpHost, 'smtp-mail.outlook.com');
    expect(mailProviderById('mailbox_org')!.verified, isTrue);
    expect(
      mailProviderById('yandex')!.verified,
      isFalse,
    ); // flagged as unverified, not presented as fact
  });

  test('detection comes from the catalog; unsupported providers are flagged; Gmail still allows an App Password', () async {
    expect((await detectMailSettings('me@tuta.com'))!.unsupported, isTrue);
    expect(
      (await detectMailSettings('me@mailbox.org'))!.imapHost,
      'imap.mailbox.org',
    );
    expect((await detectMailSettings('me@posteo.de'))!.smtpHost, 'posteo.de');
    expect((await detectMailSettings('me@web.de'))!.smtpPort, 587);
    final g = (await detectMailSettings('me@gmail.com'))!;
    expect(g.oauthOnly, isFalse);
    expect(g.clientId, 'google');
    expect((await detectMailSettings('me@hotmail.com'))!.oauthOnly, isTrue);
    expect(clientLabel('mailbox_org'), 'mailbox.org');
  });

  test('folder roles are inferred from names (Gmail, Exchange, localised)', () {
    expect(inferFolderRole('INBOX'), FolderRole.inbox);
    expect(inferFolderRole('[Gmail]/Sent Mail'), FolderRole.sent);
    expect(inferFolderRole('Sent Items'), FolderRole.sent);
    expect(inferFolderRole('INBOX.Drafts'), FolderRole.drafts);
    expect(inferFolderRole('[Gmail]/Trash'), FolderRole.trash);
    expect(inferFolderRole('Deleted Items'), FolderRole.trash);
    expect(inferFolderRole('Archive'), FolderRole.archive);
    expect(inferFolderRole('[Gmail]/All Mail'), FolderRole.archive);
    expect(inferFolderRole('Junk E-mail'), FolderRole.junk);
    expect(inferFolderRole('Receipts'), FolderRole.other);
    expect(folderDisplayName('[Gmail]/Sent Mail'), 'Sent Mail');
    expect(folderDisplayName('INBOX'), 'Inbox');
  });

  test('memory transport: move keeps content in the new folder; delete removes; attachments are fetched on demand', () async {
    final t = MemoryMailTransport()
      ..addFolder(
        'INBOX',
        uidValidity: 1,
        messages: [
          HeaderInfo(uid: 1, subject: 'a'),
          HeaderInfo(uid: 2, subject: 'b'),
        ],
      )
      ..addFolder('Archive', uidValidity: 1, messages: [])
      ..setBody('INBOX', 1, text: 'hi')
      ..addAttachment('INBOX', 1, name: 'x.txt', bytes: [1, 2, 3]);
    final body = await t.fetchBody('INBOX', 1);
    expect(body.attachments.single.name, 'x.txt');
    expect(body.attachments.single.size, 3);
    expect(await t.fetchAttachment('INBOX', 1, body.attachments.single.id), [
      1,
      2,
      3,
    ]);
    await expectLater(t.fetchAttachment('INBOX', 1, '99'), throwsStateError);
    await t.moveMessages('INBOX', [1], 'Archive');
    expect(await t.fetchUids('INBOX'), {2});
    expect((await t.fetchUids('Archive')).length, 1);
    await t.deleteMessages('INBOX', [2]);
    expect(await t.fetchUids('INBOX'), isEmpty);
    await expectLater(t.moveMessages('INBOX', [1], 'Nope'), throwsStateError);
  });

  group('SendQueue (messages are never lost)', () {
    OutboxMessage m(String s) => OutboxMessage(
      fromName: 'Me',
      fromAddress: 'me@x.y',
      to: const ['a@b.c'],
      subject: s,
      body: 'hi',
    );

    test('queued then sent; the queue empties', () async {
      final repo = MemoryOutboxRepository();
      final q = SendQueue(repo);
      await q.enqueue('acc', m('one'));
      final t = _Fake();
      final r = await q.flush('acc', t);
      expect([r.sent, r.failed], [1, 0]);
      expect(t.sent, ['one']);
      expect(await q.pending('acc'), isEmpty);
    });

    test('a failure keeps the message and backs off (1,2,4.. min); it is retried when due or forced', () async {
      var now = DateTime.utc(2026, 1, 1);
      final repo = MemoryOutboxRepository();
      final q = SendQueue(repo, now: () => now);
      await q.enqueue('acc', m('one'));
      final bad = _Fake(failSend: true);
      var r = await q.flush('acc', bad);
      expect(r.failed, 1);
      final item = (await q.pending('acc')).single;
      expect(item.attempts, 1);
      expect(item.nextAttemptUtc, now.add(const Duration(minutes: 2)));
      r = await q.flush('acc', _Fake()); // not due yet
      expect([r.sent, r.waiting], [0, 1]);
      now = now.add(const Duration(minutes: 3));
      final good = _Fake();
      r = await q.flush('acc', good);
      expect(r.sent, 1);
      expect(await q.pending('acc'), isEmpty);
    });

    test('after maxAttempts it waits for the person; force retries; accounts are isolated; discard removes', () async {
      var now = DateTime.utc(2026, 1, 1);
      final q = SendQueue(MemoryOutboxRepository(), now: () => now);
      final id = await q.enqueue('a', m('x'));
      await q.enqueue('b', m('y'));
      for (var i = 0; i < SendQueue.maxAttempts; i++) {
        await q.flush('a', _Fake(failSend: true), force: true);
      }
      now = now.add(const Duration(days: 1));
      final good = _Fake();
      expect(
        (await q.flush('a', good)).sent,
        0,
      ); // exhausted: no automatic retry
      expect((await q.flush('a', good, force: true)).sent, 1);
      expect((await q.pending('b')).length, 1);
      await q.discard((await q.pending('b')).single.id);
      expect(await q.pending('b'), isEmpty);
      expect(id, isNotEmpty);
    });

    test(
      'OutboxMessage JSON round-trips (it is what gets stored encrypted)',
      () {
        final j = m('héllo বাংলা').toJson();
        final back = OutboxMessage.fromJson(j);
        expect(
          [back.subject, back.to, back.body],
          [
            'héllo বাংলা',
            ['a@b.c'],
            'hi',
          ],
        );
      },
    );
  });
}
