import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';

/// 강사 프로필에 등록한 고정 Google Meet 링크로 화상수업을 연다.
class GoogleMeet {
  static const String field = 'googleMeetUrl';
  static const String host = 'meet.google.com';
  static const String invalidMessage =
      'Google Meet 링크를 https://meet.google.com/abc-defg-hij 형식으로 입력해 주세요.';
  static const String missingMessage =
      'Google Meet 화상수업 링크가 없습니다. 강사 프로필 수정에서 링크를 먼저 등록해 주세요.';
  static const String studentMissingMessage =
      '화상수업 링크가 아직 준비되지 않았습니다. 강사에게 문의해 주세요.';

  static final RegExp _code = RegExp(r'^[a-z]{3}-[a-z]{4}-[a-z]{3}$');
  static final RegExp _embedded = RegExp(
    r'(?:https?://)?meet\.google\.com/(?:lookup/[A-Za-z0-9_-]+|[A-Za-z]{3}-[A-Za-z]{4}-[A-Za-z]{3})(?![A-Za-z0-9_-])',
    caseSensitive: false,
  );

  /// 클릭 직후 바로 열 수 있도록 미리 읽어 둔 강사별 링크.
  static final Map<String, String> _cache = {};

  /// 올바른 링크면 표준 주소로, 비어 있으면 '', 잘못된 값이면 null.
  static String? normalize(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return '';
    final lower = text.toLowerCase();
    if (_code.hasMatch(lower)) return 'https://$host/$lower';

    // Google Meet의 '참여 정보 복사'는 설명 문구와 링크를 함께 복사한다.
    var candidate = text;
    if (text.contains(RegExp(r'\s'))) {
      final match = _embedded.firstMatch(text);
      if (match == null) return null;
      candidate = match.group(0)!;
    }
    final withScheme = candidate.contains('://')
        ? candidate
        : 'https://$candidate';
    final uri = Uri.tryParse(withScheme);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    if (uri.host.toLowerCase() != host || uri.userInfo.isNotEmpty) return null;
    if (uri.hasPort) return null;
    final parts = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    if (parts.length == 1 && _code.hasMatch(parts.first.toLowerCase())) {
      return 'https://$host/${parts.first.toLowerCase()}';
    }
    if (parts.length == 2 &&
        parts.first.toLowerCase() == 'lookup' &&
        RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(parts[1])) {
      return 'https://$host/lookup/${parts[1]}';
    }
    return null;
  }

  /// 입장에 쓸 수 있는 Google Meet 주소. 예전 Jitsi 주소 등은 ''이다.
  static String linkOf(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != host) {
      return '';
    }
    return normalize(raw) ?? '';
  }

  static String fromProfile(Map<String, dynamic>? profile) =>
      linkOf(profile?[field]?.toString() ?? '');

  static void remember(Map<String, dynamic>? profile) {
    final uid = profile?['uid']?.toString() ?? '';
    if (uid.isEmpty) return;
    _cache[uid] = fromProfile(profile);
  }

  static void rememberLink(String uid, String link) {
    if (uid.isEmpty) return;
    _cache[uid] = linkOf(link);
  }

  /// 조회에 실패하면 null.
  static Future<String?> tryLoad(String uid) async {
    if (uid.isEmpty) return '';
    try {
      final doc = await FirebaseFirestore.instance
          .collection('admins')
          .doc(uid)
          .get();
      final link = fromProfile(doc.data());
      _cache[uid] = link;
      return link;
    } catch (e) {
      print('Google Meet 링크 조회 오류: $e');
      return null;
    }
  }

  static Future<String> load(String uid) async {
    return await tryLoad(uid) ?? _cache[uid] ?? '';
  }

  static Future<void> preload(Iterable<String> uids) async {
    final unique = uids.map((uid) => uid.trim()).where((uid) => uid.isNotEmpty);
    await Future.wait(unique.toSet().map(load));
  }

  /// 예약된 수업을 진행할 강사 uid. 강사 본인이 열면 자기 링크를 쓴다.
  static String teacherForBooking(
    WeekBooking booking, {
    String staffUid = '',
    bool isOwner = false,
    String viewingUid = '',
  }) {
    if (!isOwner && staffUid.isNotEmpty) return staffUid;
    final assigned = [
      booking.teacherId,
      booking.nativeTeacherUid,
      booking.rosterTeacherId,
    ].map((uid) => uid.trim()).where((uid) => uid.isNotEmpty).toList();
    if (viewingUid.isNotEmpty && assigned.contains(viewingUid)) {
      return viewingUid;
    }
    if (assigned.isNotEmpty) return assigned.first;
    return viewingUid.isNotEmpty ? viewingUid : staffUid;
  }

  /// 캐시에 링크가 있으면 기다리지 않고 바로 연다.
  /// 링크가 없으면 null을 돌려준다.
  static Future<String?> openForTeacher(String uid) async {
    final cached = _cache[uid] ?? '';
    final link = cached.isNotEmpty ? cached : await load(uid);
    if (link.isEmpty) return null;
    await UrlUtil.open(link);
    return link;
  }

  static Future<String> forTeacher(String uid) async {
    final cached = _cache[uid] ?? '';
    return cached.isNotEmpty ? cached : load(uid);
  }

  static Future<bool> openStudent(String raw) async {
    final link = linkOf(raw);
    if (link.isEmpty) return false;
    await UrlUtil.open(link);
    return true;
  }

  /// 회차를 진행할 강사 uid. 강사 본인이 열면 자기 링크를 쓴다.
  static String teacherForSession(
    OnlineSession? session, {
    required String staffUid,
    required bool isOwner,
    String fallbackUid = '',
  }) {
    if (!isOwner && staffUid.isNotEmpty) return staffUid;
    final assigned = session?.teacherId.trim() ?? '';
    if (assigned.isNotEmpty) return assigned;
    return fallbackUid.isNotEmpty ? fallbackUid : staffUid;
  }

  static Future<String> resolveForSession(
    OnlineSession session, {
    String fallbackUid = '',
  }) async {
    final staffUid = await AuthService.currentStaffUid();
    final owner = await AuthService.isAdmin();
    return load(
      teacherForSession(
        session,
        staffUid: staffUid,
        isOwner: owner,
        fallbackUid: fallbackUid,
      ),
    );
  }
}
