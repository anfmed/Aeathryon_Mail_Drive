/// Transport boundary. Implementations: MemoryMailTransport (this package; demo
/// + tests) and ImapSmtpTransport (package mail_imap, enough_mail, blind-written
/// in Phase 4 - see docs/PHASE_4_REPORT.md).
enum FolderRole { inbox, sent, drafts, trash, archive, junk, other }

/// Role from the folder NAME only (no server-specific API): covers Gmail's "[Gmail]/..." names,
/// Outlook/Exchange names and a few common translations. Unknown names are [FolderRole.other].
FolderRole inferFolderRole(String path) {
  final p = path.trim().toLowerCase();
  if (p == 'inbox') return FolderRole.inbox;
  final leaf = p.split(RegExp(r'[/.\\]')).last.trim();
  const sent = {
    'sent',
    'sent items',
    'sent mail',
    'sent messages',
    'gesendet',
    'gesendete objekte',
    'gesendete elemente',
    'envoyés',
    'enviados',
  };
  const drafts = {'drafts', 'draft', 'entwürfe', 'brouillons', 'borradores'};
  const trash = {
    'trash',
    'deleted items',
    'deleted messages',
    'bin',
    'papierkorb',
    'corbeille',
    'papelera',
    'gelöschte elemente',
  };
  const archive = {'archive', 'archives', 'all mail', 'archiv', 'archivo'};
  const junk = {'junk', 'spam', 'junk e-mail', 'junk email', 'bulk mail'};
  if (sent.contains(leaf)) return FolderRole.sent;
  if (drafts.contains(leaf)) return FolderRole.drafts;
  if (trash.contains(leaf)) return FolderRole.trash;
  if (archive.contains(leaf)) return FolderRole.archive;
  if (junk.contains(leaf)) return FolderRole.junk;
  return FolderRole.other;
}

String folderDisplayName(String path) {
  if (path.toUpperCase() == 'INBOX') return 'Inbox';
  final leaf =
      path.split(RegExp(r'[/.\\]')).where((e) => e.isNotEmpty).lastOrNull ??
      path;
  return leaf;
}

class FolderInfo {
  final String path;
  final int uidValidity;
  final int? highestModSeq;
  const FolderInfo(this.path, this.uidValidity, {this.highestModSeq});
  FolderRole get role => inferFolderRole(path);
  String get name => folderDisplayName(path);
}

class AttachmentInfo {
  final String id;
  final String name;
  final String mimeType;
  final int size;
  const AttachmentInfo({
    required this.id,
    required this.name,
    this.mimeType = 'application/octet-stream',
    this.size = 0,
  });
}

class HeaderInfo {
  final int uid;
  final String? messageId;
  final String? inReplyTo;
  final List<String> references;
  final String subject;
  final DateTime? dateUtc;
  final Set<String> flags;
  const HeaderInfo({
    required this.uid,
    this.messageId,
    this.inReplyTo,
    this.references = const [],
    this.subject = '',
    this.dateUtc,
    this.flags = const {},
  });
}

class MessageBody {
  final String? text;
  final String? html;
  final List<AttachmentInfo> attachments;
  const MessageBody({this.text, this.html, this.attachments = const []});
}

abstract class MailTransport {
  Future<String> capabilityLine();
  Future<List<FolderInfo>> listFolders();
  Future<FolderInfo> select(String path);
  Future<List<HeaderInfo>> fetchHeaders(
    String path, {
    required int fromUid,
    int? limit,
  });
  Future<void> setFlags(
    String path,
    List<int> uids, {
    Set<String> add = const {},
    Set<String> remove = const {},
  });

  /// Full body of one message (never cached to disk by the app: memory only).
  Future<MessageBody> fetchBody(String path, int uid);

  /// UIDs currently on the server (cheap) - used to detect deletions.
  Future<Set<int>> fetchUids(String path);

  /// Flags of all messages, or only those changed since [changedSinceModSeq]
  /// when the server supports CONDSTORE (the transport may return all).
  Future<Map<int, Set<String>>> fetchFlags(
    String path, {
    int? changedSinceModSeq,
  });

  /// Moves messages between folders (archive, trash, ...). Uids in [fromPath] become invalid.
  Future<void> moveMessages(String fromPath, List<int> uids, String toPath);

  /// Deletes messages for good (flag + expunge). Prefer [moveMessages] to Trash.
  Future<void> deleteMessages(String path, List<int> uids);

  /// The bytes of one attachment (fetched on demand; never stored by the app unless the user saves it).
  Future<List<int>> fetchAttachment(String path, int uid, String attachmentId);

  Future<void> sendPlain({
    required String fromName,
    required String fromAddress,
    required List<String> to,
    required String subject,
    required String body,
  });
}
