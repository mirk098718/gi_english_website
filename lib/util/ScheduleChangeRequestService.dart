import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/NotificationService.dart';
import 'package:gi_english_website/util/TeacherScheduleService.dart';

/// 강사가 수강생에게 보내는 수업 시간 변경 요청.
///
/// 요청만으로는 시간이 바뀌지 않는다. 수강생이 수락하거나 메인 관리자가
/// 직접 옮기면 확정된다. 강사는 미리 닫아 둔 시간 대신, 꼭 필요할 때만 쓴다.
class ScheduleChangeRequest {
  static const statusPending = 'pending';
  static const statusAccepted = 'accepted';
  static const statusDeclined = 'declined';
  static const statusCancelled = 'cancelled';
  static const statusApplied = 'applied';

  final String id;
  final String bookingId;
  final String teacherUid;
  final String teacherName;
  final String studentUid;
  final String studentName;
  final String courseId;
  final int weekNumber;
  final DateTime fromDate;
  final String fromTime;
  final DateTime toDate;
  final String toTime;
  final String reason;
  final String status;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  const ScheduleChangeRequest({
    required this.id,
    required this.bookingId,
    required this.teacherUid,
    required this.teacherName,
    required this.studentUid,
    required this.studentName,
    required this.courseId,
    required this.weekNumber,
    required this.fromDate,
    required this.fromTime,
    required this.toDate,
    required this.toTime,
    required this.reason,
    required this.status,
    required this.createdAt,
    this.resolvedAt,
  });

  bool get isPending => status == statusPending;

  static int _asInt(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    return int.tryParse('${raw ?? ''}') ?? 0;
  }

  factory ScheduleChangeRequest.fromMap(String id, Map<String, dynamic> data) {
    DateTime day(dynamic raw) {
      if (raw is Timestamp) {
        return EnrollmentService.dateOnly(raw.toDate());
      }
      return EnrollmentService.dateOnly(DateTime.now());
    }

    DateTime? stamp(dynamic raw) => raw is Timestamp ? raw.toDate() : null;

    return ScheduleChangeRequest(
      id: id,
      bookingId: data['bookingId']?.toString() ?? '',
      teacherUid: data['teacherUid']?.toString() ?? '',
      teacherName: data['teacherName']?.toString() ?? '',
      studentUid: data['studentUid']?.toString() ?? '',
      studentName: data['studentName']?.toString() ?? '',
      courseId: data['courseId']?.toString() ?? '',
      weekNumber: _asInt(data['weekNumber']),
      fromDate: day(data['fromDate']),
      fromTime: data['fromTime']?.toString() ?? '',
      toDate: day(data['toDate']),
      toTime: data['toTime']?.toString() ?? '',
      reason: data['reason']?.toString() ?? '',
      status: data['status']?.toString() ?? statusPending,
      createdAt: stamp(data['createdAt']) ?? DateTime.now(),
      resolvedAt: stamp(data['resolvedAt']),
    );
  }
}

class ScheduleChangeRequestService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String collection = 'schedule_change_requests';
  static const String notificationType = 'schedule_change_request';
  static const int maxReasonLength = 400;

  static Future<List<ScheduleChangeRequest>> listForTeacher(
    String teacherUid, {
    int? year,
    int? month,
  }) async {
    if (teacherUid.isEmpty) return const [];
    try {
      final snap = await _firestore
          .collection(collection)
          .where('teacherUid', isEqualTo: teacherUid)
          .limit(120)
          .get();
      final items = snap.docs
          .map((doc) => ScheduleChangeRequest.fromMap(doc.id, doc.data()))
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (year == null || month == null) return items;
      return items
          .where((item) =>
              item.createdAt.year == year && item.createdAt.month == month)
          .toList();
    } catch (e) {
      print('시간 변경 요청 조회 오류: $e');
      return const [];
    }
  }

  static Future<int> countForTeacherMonth({
    required String teacherUid,
    required int year,
    required int month,
  }) async {
    final items =
        await listForTeacher(teacherUid, year: year, month: month);
    return items.length;
  }

  static Future<Map<String, ScheduleChangeRequest>> pendingByBookingIds(
    Iterable<String> bookingIds,
  ) async {
    final ids = bookingIds.where((id) => id.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return {};
    final map = <String, ScheduleChangeRequest>{};
    try {
      for (var i = 0; i < ids.length; i += 10) {
        final chunk = ids.skip(i).take(10).toList();
        final snap = await _firestore
            .collection(collection)
            .where('bookingId', whereIn: chunk)
            .where('status', isEqualTo: ScheduleChangeRequest.statusPending)
            .get();
        for (final doc in snap.docs) {
          final item = ScheduleChangeRequest.fromMap(doc.id, doc.data());
          map[item.bookingId] = item;
        }
      }
    } catch (e) {
      print('대기 중 시간 변경 요청 조회 오류: $e');
    }
    return map;
  }

  static Future<ScheduleChangeRequest?> getById(String id) async {
    if (id.isEmpty) return null;
    try {
      final doc = await _firestore.collection(collection).doc(id).get();
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return ScheduleChangeRequest.fromMap(doc.id, data);
    } catch (e) {
      print('시간 변경 요청 단건 조회 오류: $e');
      return null;
    }
  }

  /// 강사가 스케줄에서 고른 새 시간과 사유로 요청을 만든다.
  static Future<String?> createTeacherRequest({
    required WeekBooking booking,
    required DateTime toDate,
    required String toTime,
    required String reason,
  }) async {
    final teacherUid = await AuthService.currentStaffUid();
    if (teacherUid.isEmpty) return '로그인이 필요합니다.';
    if (await AuthService.isAdmin()) {
      return '메인 관리자는 요청 대신 시간을 바로 바꿔 주세요.';
    }
    if (!booking.isConfirmed && !booking.isPending) {
      return '확정·대기 중인 수업만 요청할 수 있습니다.';
    }
    final bookingTeacher = booking.teacherId.isNotEmpty
        ? booking.teacherId
        : booking.nativeTeacherUid;
    if (bookingTeacher != teacherUid) {
      return '담당 수업만 요청할 수 있습니다.';
    }
    final trimmed = reason.trim();
    if (trimmed.isEmpty) return '변경 사유를 적어 주세요.';
    if (trimmed.length > maxReasonLength) {
      return '사유는 400자까지 적을 수 있습니다.';
    }
    final day = EnrollmentService.dateOnly(toDate);
    final time = toTime.trim();
    if (!EnrollmentService.bookingTimeSlots.contains(time)) {
      return '선택할 수 없는 시간입니다.';
    }
    if (EnrollmentService.dateOnly(booking.date) == day &&
        booking.time == time) {
      return '같은 시간입니다. 다른 시간을 선택해 주세요.';
    }

    final existing = await pendingByBookingIds([booking.id]);
    if (existing.containsKey(booking.id)) {
      return '이미 대기 중인 시간 변경 요청이 있습니다.';
    }

    try {
      final availability = await TeacherScheduleService.load(teacherUid);
      if (availability.isClosed(day, time)) {
        return '닫아 둔 시간입니다. 다른 시간을 선택해 주세요.';
      }
      if (availability.isOccupied(day, time)) {
        return '이미 예약된 시간입니다. 다른 시간을 선택해 주세요.';
      }

      final profile = await AuthService.currentStaffProfile();
      final teacherName = AuthService.profileDisplayName(
        profile,
        fallback: '강사',
      );
      final fromDay = EnrollmentService.dateOnly(booking.date);
      final ref = _firestore.collection(collection).doc();
      await ref.set({
        'bookingId': booking.id,
        'teacherUid': teacherUid,
        'teacherName': teacherName,
        'studentUid': booking.userId,
        'studentName': booking.memberName,
        'courseId': booking.courseId,
        'weekNumber': booking.weekNumber,
        'fromDate': Timestamp.fromDate(fromDay),
        'fromTime': booking.time,
        'toDate': Timestamp.fromDate(day),
        'toTime': time,
        'reason': trimmed,
        'status': ScheduleChangeRequest.statusPending,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await _firestore.collection('week_bookings').doc(booking.id).set({
        'teacherChangeRequestId': ref.id,
        'teacherChangeProposedDate': Timestamp.fromDate(day),
        'teacherChangeProposedTime': time,
        'teacherChangeReason': trimmed,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final fromLabel =
          '${EnrollmentService.formatBookingDate(fromDay)} ${EnrollmentService.formatBookingTime(booking.time)}';
      final toLabel =
          '${EnrollmentService.formatBookingDate(day)} ${EnrollmentService.formatBookingTime(time)}';
      final body =
          '$teacherName 선생님이 수업 시간 변경을 요청했습니다.\n$fromLabel → $toLabel\n사유: $trimmed';

      await NotificationService.notifyUser(
        userId: booking.userId,
        title: '수업 시간 변경 요청',
        body: body,
        type: notificationType,
        bookingId: booking.id,
        senderId: teacherUid,
        senderName: teacherName,
      );

      final ownerUid = await AuthService.resolveOwnerUid();
      if (ownerUid.isNotEmpty && ownerUid != teacherUid) {
        final student =
            booking.memberName.trim().isEmpty ? '수강생' : booking.memberName.trim();
        await NotificationService.notifyUser(
          userId: ownerUid,
          title: '강사 시간 변경 요청',
          body:
              '$teacherName → $student\n$fromLabel → $toLabel\n사유: $trimmed',
          type: notificationType,
          bookingId: booking.id,
          senderId: teacherUid,
          senderName: teacherName,
        );
      }
      return null;
    } catch (e) {
      print('시간 변경 요청 생성 오류: $e');
      return '시간 변경 요청을 보내지 못했습니다.';
    }
  }

  static Future<String?> decline({
    required String requestId,
    required String byRole,
  }) async {
    final request = await getById(requestId);
    if (request == null) return '요청을 찾을 수 없습니다.';
    if (!request.isPending) return '이미 처리된 요청입니다.';
    final uid = AuthService.currentUser?.uid ??
        await AuthService.currentStaffUid();
    final isOwner = await AuthService.isAdmin();
    final isStudent = uid == request.studentUid;
    if (!isOwner && !isStudent) {
      return '이 요청을 거절할 수 없습니다.';
    }
    try {
      await _firestore.collection(collection).doc(requestId).set({
        'status': ScheduleChangeRequest.statusDeclined,
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': byRole,
      }, SetOptions(merge: true));
      await _clearBookingProposal(request.bookingId, requestId);
      return null;
    } catch (e) {
      print('시간 변경 요청 거절 오류: $e');
      return '요청을 거절하지 못했습니다.';
    }
  }

  /// 수강생이 제안 시간을 수락하면 그 회차만 옮긴다.
  static Future<String?> acceptAsStudent(String requestId) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    final request = await getById(requestId);
    if (request == null) return '요청을 찾을 수 없습니다.';
    if (!request.isPending) return '이미 처리된 요청입니다.';
    if (request.studentUid != user.uid) return '본인 수업만 수락할 수 있습니다.';

    final bookingSnap =
        await _firestore.collection('week_bookings').doc(request.bookingId).get();
    if (!bookingSnap.exists) return '예약을 찾을 수 없습니다.';
    final booking =
        WeekBooking.fromMap(bookingSnap.id, bookingSnap.data() ?? {});
    final error = await EnrollmentService.applyTeacherScheduleChange(
      current: booking,
      toDate: request.toDate,
      toTime: request.toTime,
      requestId: request.id,
    );
    if (error != null) return error;
    try {
      await _firestore.collection(collection).doc(requestId).set({
        'status': ScheduleChangeRequest.statusAccepted,
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': 'student',
      }, SetOptions(merge: true));
    } catch (_) {}
    return null;
  }

  static Future<void> _clearBookingProposal(
    String bookingId,
    String requestId,
  ) async {
    if (bookingId.isEmpty) return;
    try {
      final ref = _firestore.collection('week_bookings').doc(bookingId);
      final snap = await ref.get();
      final current = snap.data()?['teacherChangeRequestId']?.toString() ?? '';
      if (current.isNotEmpty && current != requestId) return;
      await ref.set({
        'teacherChangeRequestId': FieldValue.delete(),
        'teacherChangeProposedDate': FieldValue.delete(),
        'teacherChangeProposedTime': FieldValue.delete(),
        'teacherChangeReason': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      print('시간 변경 제안 필드 정리 오류: $e');
    }
  }

  static Future<void> markApplied(String requestId) async {
    if (requestId.isEmpty) return;
    try {
      await _firestore.collection(collection).doc(requestId).set({
        'status': ScheduleChangeRequest.statusApplied,
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': 'admin',
      }, SetOptions(merge: true));
    } catch (_) {}
  }
}
