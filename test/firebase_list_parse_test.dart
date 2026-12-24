import 'package:buyonce/domain/models/amount.dart';
import 'package:buyonce/data/services/firebase_list_service.dart';
import 'package:buyonce/domain/models/notice.dart';
import 'package:buyonce/domain/models/product.dart';
import 'package:buyonce/domain/models/product_say.dart';
import 'package:buyonce/domain/models/trip_mark.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 1, 10);

  test(
    'a product document makes a Product, a pending server time counts as now',
    () {
      final p = productFromData('g', 'p1', {
        'name': 'Milk',
        'position': 2,
        'planned': true,
        'plannedBy': 'alice',
        'plannedAt': Timestamp.fromDate(t0),
        'usage': 3,
      });
      expect(p.name, 'Milk');
      expect(p.position, 2.0);
      expect(p.planned, isTrue);
      expect(p.plannedBy, 'alice');
      expect(p.plannedAt!.isAtSameMomentAs(t0), isTrue);
      expect(p.usage, 3);

      final pending = productFromData('g', 'p2', {
        'name': 'Tea',
        'position': 0.5,
        'planned': true,
        'plannedBy': 'alice',
        'plannedAt': null,
      });
      expect(pending.plannedAt, isNotNull);
      expect(pending.usage, 0);

      final plain = productFromData('g', 'p3', {
        'name': 'Salt',
        'position': 1,
        'planned': false,
      });
      expect(plain.plannedAt, isNull);
    },
  );

  test('a trip document: marks are a map, the mark user is the trip user', () {
    final trip = tripFromData('g', 't1', {
      'userId': 'bob',
      'startedAt': Timestamp.fromDate(t0),
      'open': true,
      'marks': {
        'b': Timestamp.fromDate(t0.add(const Duration(minutes: 5))),
        'a': Timestamp.fromDate(t0),
      },
    });
    expect(trip.isOpen, isTrue);
    expect([for (final m in trip.marks) m.productId], ['a', 'b']);
    expect(trip.marks.every((m) => m.userId == 'bob'), isTrue);

    final sent = tripFromData('g', 't2', {
      'userId': 'bob',
      'startedAt': Timestamp.fromDate(t0),
      'sentAt': Timestamp.fromDate(t0),
      'open': false,
      'marks': <String, Object?>{},
    });
    expect(sent.isOpen, isFalse);
  });

  test('marks are written as productId -> time', () {
    final data = marksToData([
      TripMark(productId: 'a', userId: 'bob', markedAt: t0),
    ]);
    expect(data.keys, ['a']);
    expect((data['a']! as Timestamp).toDate().isAtSameMomentAs(t0), isTrue);
  });

  test(
    'a mark with an amount is a map and reads back; the bare time still reads',
    () {
      final data = marksToData([
        TripMark(
          productId: 'a',
          userId: 'bob',
          markedAt: t0,
          amount: const Amount(count: 2, millilitres: 1500),
        ),
        TripMark(productId: 'b', userId: 'bob', markedAt: t0),
      ]);
      final map = data['a']! as Map;
      expect(map['count'], 2);
      expect(map['ml'], 1500);
      expect(data['b'], isA<Timestamp>());
      final trip = tripFromData('g', 't', {
        'userId': 'bob',
        'startedAt': Timestamp.fromDate(t0),
        'marks': data,
      });
      final a = trip.marks.firstWhere((m) => m.productId == 'a');
      expect(a.amount, const Amount(count: 2, millilitres: 1500));
      expect(a.markedAt.isAtSameMomentAs(t0), isTrue);
      expect(
        trip.marks.firstWhere((m) => m.productId == 'b').amount,
        Amount.none,
      );
    },
  );

  test(
    'a product need is read, planned or not, and written with the change',
    () {
      final p = productFromData('g', 'p', {
        'name': 'Milk',
        'position': 1,
        'planned': true,
        'plannedBy': 'bob',
        'plannedAt': Timestamp.fromDate(t0),
        'need': {'count': 2, 'ml': 1500},
      });
      expect(p.need, const Amount(count: 2, millilitres: 1500));
      expect(
        productFromData('g', 'q', {
          'name': 'x',
          'position': 1,
          'need': {'count': 2},
        }).need,
        const Amount(count: 2),
      );
      final change = productChange(p, wasPlanned: true, me: 'bob');
      // Field by field; what is not set is deleted, so no old measure can stay.
      expect(change['need.count'], 2);
      expect(change['need.ml'], 1500);
      expect(change['need.g'], isA<FieldValue>());
      expect(change.containsKey('need'), isFalse);
      // Unchanged: not written. Cleared: deleted.
      expect(
        productChange(p, wasPlanned: true, wasNeed: p.need, me: 'bob').keys,
        isNot(contains('need')),
      );
      final cleared = productChange(
        p.copyWith(need: Amount.none),
        wasPlanned: true,
        wasNeed: p.need,
        me: 'bob',
      );
      expect(cleared['need'], isA<FieldValue>());
    },
  );

  test('plan and notice documents', () {
    final plan = planFromData('g', 'pl', {
      'productIds': ['a', 'b'],
      'createdAt': Timestamp.fromDate(t0),
      'pinned': true,
    });
    expect(plan.productIds, ['a', 'b']);
    expect(plan.pinned, isTrue);

    final notice = noticeFromData('g', 'n', {
      'toUserId': 'bob',
      'fromUserId': 'alice',
      'productIds': ['a'],
      'sentAt': Timestamp.fromDate(t0),
      'kind': 'needed',
      'seen': false,
    });
    expect(notice.kind, NoticeKind.needed);
    expect(notice.seen, isFalse);
    expect(
      noticeFromData('g', 'n2', {'kind': 'bought'}).kind,
      NoticeKind.bought,
    );
  });

  test('a reply and "not bought" are read and written', () {
    final p = productFromData('g', 'p', {
      'name': 'Milk',
      'position': 1,
      'planned': true,
      'plannedBy': 'alice',
      'plannedAt': Timestamp.fromDate(t0),
      'reply': {'by': 'bob', 'kind': 'missed', 'at': Timestamp.fromDate(t0)},
    });
    expect([p.reply!.by, p.reply!.kind], ['bob', SayKind.missed]);
    expect(p.say, isNull);
    expect(sayToData(p.reply!)['kind'], 'missed');

    final written = productChange(p, wasPlanned: true, me: 'bob');
    expect((written['reply']! as Map)['kind'], 'missed');
    expect(written.keys, isNot(contains('say')));
    // Unchanged, or in another member's name: not written. Cleared: deleted.
    expect(
      productChange(p, wasPlanned: true, wasReply: p.reply, me: 'bob').keys,
      isNot(contains('reply')),
    );
    expect(
      productChange(p, wasPlanned: true, me: 'alice').keys,
      isNot(contains('reply')),
    );
    expect(
      productChange(
        p.copyWith(clearReply: true),
        wasPlanned: true,
        wasReply: p.reply,
        me: 'alice',
      )['reply'],
      isA<FieldValue>(),
    );
  });

  test(
    'an update writes planning fields only when the planned state changes',
    () {
      const base = Product(
        id: 'p',
        groupId: 'g',
        name: 'Milk',
        position: 1,
        usage: 5,
      );
      final stays = productChange(
        base.copyWith(planned: true, plannedBy: 'a'),
        wasPlanned: true,
        me: 'a',
      );
      expect(stays.keys, ['name', 'position', 'planned']);

      final planned = productChange(
        base.copyWith(planned: true),
        wasPlanned: false,
        me: 'alice',
      );
      expect(planned['plannedBy'], 'alice');
      expect(planned.containsKey('plannedAt'), isTrue);

      final cleared = productChange(base, wasPlanned: true, me: 'a');
      expect(cleared.containsKey('plannedBy'), isTrue);
      expect(cleared['planned'], isFalse);

      final untouched = productChange(base, wasPlanned: false, me: 'a');
      expect(untouched.keys, ['name', 'position', 'planned']);
      expect(untouched.containsKey('usage'), isFalse);
    },
  );
}
