import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gi_english_website/util/AuthService.dart';

class AppNotification {
  final String id;
  final String userId;
  final String title;
  final String body;
  final String type;
  final String bookingId;
  final String senderId;
  final String senderName;
  final bool read;
  final DateTime createdAt;

  AppNotification({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.type,
    this.bookingId = '',
    this.senderId = '',
    this.senderName = '',
    this.read = false,
    required this.createdAt,
  });

  factory AppNotification.fromMap(String id, Map<String, dynamic> data) {
    return AppNotification(
      id: id,
      userId: data['userId']?.toString() ?? '',
      title: data['title']?.toString() ?? '',
      body: data['body']?.toString() ?? '',
      type: data['type']?.toString() ?? '',
      bookingId: data['bookingId']?.toString() ?? '',
      senderId: data['senderId']?.toString() ?? '',
      senderName: data['senderName']?.toString() ?? '',
      read: data['read'] == true,
      createdAt: data['createdAt'] is Timestamp
          ? (data['createdAt'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  bool get isDirectMessage =>
      type == 'direct_message' || type == 'talk_message';

  AppNotification copyWith({bool? read}) {
    return AppNotification(
      id: id,
      userId: userId,
      title: title,
      body: body,
      type: type,
      bookingId: bookingId,
      senderId: senderId,
      senderName: senderName,
      read: read ?? this.read,
      createdAt: createdAt,
    );
  }
}

class NotificationService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String directMessageType = 'direct_message';
  static const int maxBodyLength = 400;

  /// 알림·쪽지 보관 기간. 지나면 본인 조회 시 자동 삭제한다.
  static const int retentionDays = 14;

  static DateTime get retentionCutoff =>
      DateTime.now().subtract(const Duration(days: retentionDays));

  static bool isExpired(AppNotification item) =>
      item.createdAt.isBefore(retentionCutoff);

  static Stream<List<AppNotification>> watchMine({
    String? userId,
    int limit = 40,
  }) {
    final uid = userId ?? AuthService.currentUser?.uid ?? '';
    if (uid.isEmpty) return Stream.value(const []);
    return _firestore
        .collection('notifications')
        .where('userId', isEqualTo: uid)
        .limit(limit)
        .snapshots()
        .asyncMap((snapshot) async {
      await _deleteExpiredDocs(snapshot.docs);
      final cutoff = retentionCutoff;
      final list = snapshot.docs
          .map((doc) => AppNotification.fromMap(doc.id, doc.data()))
          .where((item) => !item.createdAt.isBefore(cutoff))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  static Future<List<AppNotification>> listMine({int limit = 20}) async {
    final user = AuthService.currentUser;
    if (user == null) return [];
    try {
      final snapshot = await _firestore
          .collection('notifications')
          .where('userId', isEqualTo: user.uid)
          .limit(limit)
          .get();
      await _deleteExpiredDocs(snapshot.docs);
      final cutoff = retentionCutoff;
      final list = snapshot.docs
          .map((doc) => AppNotification.fromMap(doc.id, doc.data()))
          .where((item) => !item.createdAt.isBefore(cutoff))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (e) {
      print('알림 조회 오류: $e');
      return [];
    }
  }

  /// 본인 알림 중 보관 기간이 지난 문서를 지운다.
  static Future<void> purgeExpired({String? userId}) async {
    final uid = userId ?? AuthService.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    try {
      final snapshot = await _firestore
          .collection('notifications')
          .where('userId', isEqualTo: uid)
          .limit(80)
          .get();
      await _deleteExpiredDocs(snapshot.docs);
    } catch (e) {
      print('오래된 알림 정리 오류: $e');
    }
  }

  static Future<void> _deleteExpiredDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    final cutoff = retentionCutoff;
    final expired = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (final doc in docs) {
      final created = doc.data()['createdAt'];
      final at = created is Timestamp ? created.toDate() : null;
      if (at != null && at.isBefore(cutoff)) {
        expired.add(doc);
      }
    }
    if (expired.isEmpty) return;
    for (var i = 0; i < expired.length; i += 400) {
      final chunk = expired.skip(i).take(400);
      final batch = _firestore.batch();
      for (final doc in chunk) {
        batch.delete(doc.reference);
      }
      try {
        await batch.commit();
      } catch (e) {
        print('오래된 알림 배치 삭제 오류: $e');
      }
    }
  }

  static Future<bool> notifyUser({
    required String userId,
    required String title,
    required String body,
    required String type,
    String bookingId = '',
    String senderId = '',
    String senderName = '',
  }) async {
    if (userId.isEmpty) return false;
    try {
      await _firestore.collection('notifications').add({
        'userId': userId,
        'title': title,
        'body': body,
        'type': type,
        'bookingId': bookingId,
        if (senderId.isNotEmpty) 'senderId': senderId,
        if (senderName.isNotEmpty) 'senderName': senderName,
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (e) {
      print('알림 생성 오류: $e');
      return false;
    }
  }

  /// 수강생↔담당 강사 쪽지. 알림 종에만 쌓인다.
  static Future<String?> sendDirectMessage({
    required String toUserId,
    required String body,
    String? senderDisplayName,
  }) async {
    final senderId = AuthService.currentUser?.uid ??
        await AuthService.currentStaffUid();
    if (senderId.isEmpty || toUserId.isEmpty || toUserId == senderId) {
      return '메시지를 보낼 수 없습니다.';
    }
    final trimmed = body.trim();
    if (trimmed.isEmpty) return '내용을 입력해 주세요.';
    if (trimmed.length > maxBodyLength) {
      return '메시지는 400자까지 보낼 수 있습니다.';
    }
    String name = (senderDisplayName ?? '').trim();
    if (name.isEmpty) {
      final member = await AuthService.currentMemberDoc();
      if (member != null) {
        name = AuthService.profileDisplayName(member, fallback: '');
      }
      if (name.isEmpty) {
        final staff = await AuthService.currentStaffProfile();
        name = AuthService.profileDisplayName(staff, fallback: '');
      }
      if (name.isEmpty) name = '글림';
    }
    final ok = await notifyUser(
      userId: toUserId,
      title: '$name님의 메시지',
      body: trimmed,
      type: directMessageType,
      senderId: senderId,
      senderName: name,
    );
    return ok ? null : '메시지를 보내지 못했습니다. 잠시 후 다시 시도해 주세요.';
  }

  static Future<void> markRead(String id) async {
    if (id.isEmpty) return;
    try {
      await _firestore.collection('notifications').doc(id).set(
        {'read': true, 'readAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
    } catch (e) {
      print('알림 읽음 처리 오류: $e');
    }
  }

  static Future<bool> delete(String id) async {
    if (id.isEmpty || id.startsWith('local_')) return false;
    try {
      await _firestore.collection('notifications').doc(id).delete();
      return true;
    } catch (e) {
      print('알림 삭제 오류: $e');
      return false;
    }
  }
}
