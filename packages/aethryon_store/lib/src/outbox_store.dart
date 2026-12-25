import 'dart:convert';
import 'dart:typed_data';

import 'package:mail_core/mail_core.dart';
import 'package:sqlite3/sqlite3.dart';

/// Outbox in the encrypted mail database. The `rfc822` column holds the message as UTF-8 JSON
/// (a real RFC 822 composer is not part of the app yet) - it is NEVER sent anywhere except by SendQueue.
class SqliteOutbox implements OutboxRepository {
  final Database db;
  int _seq = 0;
  SqliteOutbox(this.db);

  @override
  Future<String> add(String accountId, OutboxMessage m, DateTime nowUtc) async {
    final id = 'q${nowUtc.microsecondsSinceEpoch}_${_seq++}';
    db.execute(
      "INSERT INTO outbox(id,account_id,state,attempts,next_attempt_utc,rfc822) VALUES(?,?, 'pending', 0, ?, ?)",
      [
        id,
        accountId,
        nowUtc.millisecondsSinceEpoch ~/ 1000,
        Uint8List.fromList(utf8.encode(jsonEncode(m.toJson()))),
      ],
    );
    return id;
  }

  @override
  Future<List<QueuedMail>> list(String accountId) async {
    final rows = db.select(
      'SELECT id,attempts,next_attempt_utc,rfc822 FROM outbox WHERE account_id=? ORDER BY next_attempt_utc, id',
      [accountId],
    );
    final out = <QueuedMail>[];
    for (final r in rows) {
      try {
        final m = OutboxMessage.fromJson(
          Map<String, Object?>.from(
            jsonDecode(utf8.decode(r['rfc822'] as List<int>)) as Map,
          ),
        );
        out.add(
          QueuedMail(
            id: r['id'] as String,
            accountId: accountId,
            message: m,
            attempts: r['attempts'] as int,
            nextAttemptUtc: DateTime.fromMillisecondsSinceEpoch(
              ((r['next_attempt_utc'] as int?) ?? 0) * 1000,
              isUtc: true,
            ),
          ),
        );
      } catch (_) {
        // an unreadable row is skipped, never crashes the list
      }
    }
    return out;
  }

  @override
  Future<void> update(QueuedMail q) async => db.execute(
    "UPDATE outbox SET attempts=?, next_attempt_utc=?, state='failedRetryable' WHERE id=?",
    [q.attempts, q.nextAttemptUtc.millisecondsSinceEpoch ~/ 1000, q.id],
  );

  @override
  Future<void> remove(String id) async =>
      db.execute('DELETE FROM outbox WHERE id=?', [id]);
}
