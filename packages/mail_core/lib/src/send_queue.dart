import 'dart:math' as math;

import 'transport.dart';

/// A message waiting to be sent. Kept on disk (encrypted DB) so a failed send is never lost.
class OutboxMessage {
  final String fromName;
  final String fromAddress;
  final List<String> to;
  final String subject;
  final String body;
  const OutboxMessage({
    required this.fromName,
    required this.fromAddress,
    required this.to,
    required this.subject,
    required this.body,
  });
  Map<String, Object?> toJson() => {
    'fn': fromName,
    'fa': fromAddress,
    'to': to,
    's': subject,
    'b': body,
  };
  factory OutboxMessage.fromJson(Map<String, Object?> j) => OutboxMessage(
    fromName: j['fn'] as String,
    fromAddress: j['fa'] as String,
    to: (j['to'] as List).cast<String>(),
    subject: j['s'] as String,
    body: j['b'] as String,
  );
}

class QueuedMail {
  final String id;
  final String accountId;
  final OutboxMessage message;
  final int attempts;
  final DateTime nextAttemptUtc;
  const QueuedMail({
    required this.id,
    required this.accountId,
    required this.message,
    this.attempts = 0,
    required this.nextAttemptUtc,
  });
  QueuedMail copyWith({int? attempts, DateTime? nextAttemptUtc}) => QueuedMail(
    id: id,
    accountId: accountId,
    message: message,
    attempts: attempts ?? this.attempts,
    nextAttemptUtc: nextAttemptUtc ?? this.nextAttemptUtc,
  );
}

abstract class OutboxRepository {
  Future<String> add(String accountId, OutboxMessage m, DateTime nowUtc);
  Future<List<QueuedMail>> list(String accountId);
  Future<void> update(QueuedMail q);
  Future<void> remove(String id);
}

class MemoryOutboxRepository implements OutboxRepository {
  final Map<String, QueuedMail> _m = {};
  int _n = 0;
  @override
  Future<String> add(String accountId, OutboxMessage m, DateTime nowUtc) async {
    final id = 'q${++_n}';
    _m[id] = QueuedMail(
      id: id,
      accountId: accountId,
      message: m,
      nextAttemptUtc: nowUtc,
    );
    return id;
  }

  @override
  Future<List<QueuedMail>> list(String accountId) async =>
      _m.values.where((e) => e.accountId == accountId).toList();
  @override
  Future<void> update(QueuedMail q) async => _m[q.id] = q;
  @override
  Future<void> remove(String id) async => _m.remove(id);
}

class SendReport {
  final int sent;
  final int failed;
  final int waiting;
  const SendReport(this.sent, this.failed, this.waiting);
}

/// "Never lose a message": every message is queued FIRST, then sent. A failure keeps it with a growing
/// delay (1,2,4,...,60 min); after [maxAttempts] it waits for the person ("Retry"/"Delete").
class SendQueue {
  static const maxAttempts = 8;
  final OutboxRepository repo;
  final DateTime Function() _now;
  bool _flushing = false; // never two sends of the same item at once
  SendQueue(this.repo, {DateTime Function()? now})
    : _now = now ?? (() => DateTime.now().toUtc());

  Future<String> enqueue(String accountId, OutboxMessage m) =>
      repo.add(accountId, m, _now());
  Future<List<QueuedMail>> pending(String accountId) => repo.list(accountId);
  Future<void> discard(String id) => repo.remove(id);

  static Duration backoff(int attempts) =>
      Duration(minutes: math.min(60, 1 << math.min(attempts, 6)));

  Future<SendReport> flush(
    String accountId,
    MailTransport transport, {
    bool force = false,
  }) async {
    if (_flushing) return const SendReport(0, 0, 0);
    _flushing = true;
    var sent = 0, failed = 0, waiting = 0;
    try {
      for (final q in await repo.list(accountId)) {
        final due =
            !_now().isBefore(q.nextAttemptUtc) && q.attempts < maxAttempts;
        if (!force && !due) {
          waiting++;
          continue;
        }
        try {
          final m = q.message;
          await transport.sendPlain(
            fromName: m.fromName,
            fromAddress: m.fromAddress,
            to: m.to,
            subject: m.subject,
            body: m.body,
          );
          await repo.remove(q.id);
          sent++;
        } catch (_) {
          failed++;
          final n = q.attempts + 1;
          await repo.update(
            q.copyWith(attempts: n, nextAttemptUtc: _now().add(backoff(n))),
          );
        }
      }
    } finally {
      _flushing = false;
    }
    return SendReport(sent, failed, waiting);
  }
}
