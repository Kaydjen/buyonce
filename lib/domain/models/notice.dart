import 'product_say.dart';

/// What a notice reports: purchases made (Send) or products someone asks for (Ask).
enum NoticeKind { bought, needed }

/// What the other user receives when someone presses Send or Ask; a stand-in for a push.
class Notice {
  const Notice({
    required this.id,
    required this.groupId,
    required this.toUserId,
    required this.fromUserId,
    required this.productIds,
    required this.sentAt,
    this.kind = NoticeKind.bought,
    this.seen = false,
    this.say,
    this.text,
  });

  final String id;
  final String groupId;
  final String toUserId;
  final String fromUserId;
  final List<String> productIds;
  final DateTime sentAt;
  final NoticeKind kind;
  final bool seen;

  /// What the sender said about the products of a [NoticeKind.needed] notice: ask, buy
  /// or text. Null on a notice of an older server: an ask.
  final SayKind? say;

  /// The sender's own phrase; only with [SayKind.text].
  final String? text;

  Notice copyWith({bool? seen}) => Notice(
    id: id,
    groupId: groupId,
    toUserId: toUserId,
    fromUserId: fromUserId,
    productIds: productIds,
    sentAt: sentAt,
    kind: kind,
    seen: seen ?? this.seen,
    say: say,
    text: text,
  );
}
