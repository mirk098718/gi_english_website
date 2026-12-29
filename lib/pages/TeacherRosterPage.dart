import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/class/OnlineNativeTeacher.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/LessonFeedbackService.dart';
import 'package:gi_english_website/util/LessonRatingService.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/PhoneUtil.dart';
import 'package:gi_english_website/util/GoogleMeet.dart';
import 'package:gi_english_website/pages/AdminTeacherScheduleTab.dart';
import 'package:gi_english_website/widget/AdminContentWidth.dart';
import 'package:gi_english_website/widget/TeacherMonthLessonSummary.dart';
import 'package:gi_english_website/widget/LessonRatingPromptHost.dart';
import 'package:gi_english_website/widget/DirectMessageDialog.dart';
import 'package:gi_english_website/widget/NotificationBellButton.dart';
import 'package:gi_english_website/widget/PackageHistorySection.dart';
import 'package:gi_english_website/widget/SiteLogoButton.dart';
import 'package:gi_english_website/widget/ProfileAvatar.dart';
import 'package:gi_english_website/widget/ProfileEditDialog.dart';
import 'package:gi_english_website/util/LessonMaterialService.dart';
import 'package:gi_english_website/util/TeacherStudentNoteService.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';
import 'package:gi_english_website/widget/AcademyLmsLinks.dart';
import 'package:gi_english_website/widget/LessonMaterialPanel.dart';
import 'package:gi_english_website/widget/TeacherStudentNoteField.dart';

/// 강사 프로필 · 담당 회원 · 화상수업 입장/종료 · 피드백.
/// 강사 관리에서 열면 스케줄과 한달 이력 탭이 함께 보인다.
class TeacherRosterPage extends StatelessWidget {
  final Map<String, dynamic>? teacher;
  final bool embedded;

  const TeacherRosterPage({
    Key? key,
    this.teacher,
    this.embedded = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final body = TeacherRosterView(teacher: teacher);
    if (embedded) return body;
    final uid = teacher?['uid']?.toString() ?? '';
    final name = AuthService.profileDisplayName(teacher, fallback: tr(context, '강사'));
    Widget themed(Widget child) {
      return Theme(data: Palette.adminTheme(Theme.of(context)), child: child);
    }

    if (uid.isEmpty) {
      return themed(Scaffold(
        backgroundColor: Palette.white,
        appBar: AppBar(
          leading: SiteLogo.staffLeading(context),
          leadingWidth: SiteLogo.staffLeadingWidth(context),
          title: Text(tr(context, "강사 프로필 · 담당 회원"),
              style: TextStyle(fontFamily: "NotoSansKR")),
          backgroundColor: Palette.navy,
          foregroundColor: Palette.white,
          actions: const [
            NotificationBellButton(light: true),
            SizedBox(width: 8),
          ],
        ),
        body: AdminContentWidth(child: body),
      ));
    }
    return themed(DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Palette.white,
        appBar: AppBar(
          leading: SiteLogo.staffLeading(context),
          leadingWidth: SiteLogo.staffLeadingWidth(context),
          title: Text(name, style: TextStyle(fontFamily: "NotoSansKR")),
          backgroundColor: Palette.navy,
          foregroundColor: Palette.white,
          actions: const [
            NotificationBellButton(light: true),
            SizedBox(width: 8),
          ],
          bottom: TabBar(
            isScrollable: true,
            indicatorColor: Palette.white,
            labelColor: Palette.white,
            unselectedLabelColor: Palette.white.withValues(alpha: 0.7),
            labelStyle: TextStyle(
                fontFamily: "NotoSansKR", fontWeight: FontWeight.bold),
            tabs:  [
              Tab(text: tr(context, '프로필·회원')),
              Tab(text: tr(context, '스케줄·예약')),
              Tab(text: tr(context, '한달 이력')),
            ],
          ),
        ),
        body: AdminContentWidth(
          child: TabBarView(
            children: [
              body,
              AdminTeacherScheduleTab(teacherUid: uid),
              TeacherMonthHistoryPanel(teacherUid: uid, teacherName: name),
            ],
          ),
        ),
      ),
    ));
  }
}

class TeacherRosterView extends StatefulWidget {
  final Map<String, dynamic>? teacher;

  const TeacherRosterView({Key? key, this.teacher}) : super(key: key);

  @override
  State<TeacherRosterView> createState() => _TeacherRosterViewState();
}

class _TeacherRosterViewState extends State<TeacherRosterView> {
  Map<String, dynamic>? _teacher;
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _guestMembers = [];
  List<WeekBooking> _bookings = [];
  List<LessonFeedback> _feedbacks = [];
  List<LessonRating> _ratings = [];
  List<OnlineSession> _sessions = [];
  List<EnrollmentRecord> _enrollments = [];
  Map<String, String> _studentNotes = {};
  List<LessonMaterial> _materials = [];
  bool _loading = true;
  String _staffUid = '';
  bool _isOwner = false;
  String _writerName = '';
  bool _busy = false;

  String get _teacherUid => _teacher?['uid']?.toString() ?? '';

  bool get _canWrite =>
      _isOwner || (_staffUid.isNotEmpty && _staffUid == _teacherUid);

  /// 강사 관리에서 특정 강사를 연 화면. 로그인 주체의 수강생이 아니다.
  bool get _viewingAssignedTeacher =>
      widget.teacher != null && (widget.teacher!['uid']?.toString() ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final isOwner = await AuthService.isAdmin();
    final staffUid = await AuthService.currentStaffUid();
    final writerName = await AuthService.getAdminName();
    Map<String, dynamic>? teacher = widget.teacher;
    if (teacher == null || (teacher['uid']?.toString() ?? '').isEmpty) {
      teacher = await AuthService.currentStaffProfile();
    }
    final teacherUid = teacher?['uid']?.toString() ?? '';
    if (teacherUid.isNotEmpty) {
      final meetLink = await GoogleMeet.tryLoad(teacherUid);
      if (meetLink != null) {
        teacher = Map<String, dynamic>.from(teacher!)
          ..[GoogleMeet.field] = meetLink;
      } else {
        GoogleMeet.remember(teacher);
      }
      await AuthService.syncCardPaidStudents(teacherUid);
    }
    final members = teacherUid.isEmpty
        ? <Map<String, dynamic>>[]
        : await AuthService.listMembers(teacherId: teacherUid);
    await EnrollmentService.publishFixedSessionPlans(teacherUid);
    final bookings = await EnrollmentService.weekBookingsForTeacher(teacherUid);
    if (teacherUid.isNotEmpty) {
      await EnrollmentService.backfillSessionsForTeacher(teacherUid);
    }
    final sessions = teacherUid.isEmpty
        ? <OnlineSession>[]
        : await EnrollmentService.sessionsForTeacher(teacherUid);
    final byId = <String, Map<String, dynamic>>{};
    for (final member in members) {
      final id = member['uid']?.toString() ?? '';
      if (id.isNotEmpty) byId[id] = member;
    }
    final myIds = byId.keys.toSet();
    final guestById = <String, Map<String, dynamic>>{};
    for (final booking in bookings) {
      if (booking.userId.isEmpty || myIds.contains(booking.userId)) continue;
      guestById.putIfAbsent(booking.userId, () {
        return {
          'uid': booking.userId,
          'name': booking.memberName,
          'email': booking.email,
          'assignedTeacherName': booking.assignedTeacherName,
        };
      });
    }
    final bookingIds = bookings.map((b) => b.id);
    final feedbacks = LessonFeedbackService.mergeById([
      ...await LessonFeedbackService.listForTeacher(teacherUid),
      ...await LessonFeedbackService.listForBookingIds(bookingIds),
    ]);
    final ratings = LessonRatingService.mergeById([
      ...await LessonRatingService.listForTeacher(teacherUid),
      ...await LessonRatingService.listForBookingIds(bookingIds),
    ]);
    final enrollments = await EnrollmentService.listEnrollments(
      teacherUid: teacherUid,
    );
    final notes = await TeacherStudentNoteService.notesForTeacher(teacherUid);
    final materials = await LessonMaterialService.listForTeacher(teacherUid);
    if (!mounted) return;
    setState(() {
      _teacher = teacher;
      _members = byId.values.toList()
        ..sort((a, b) => AuthService.profileDisplayName(a)
            .compareTo(AuthService.profileDisplayName(b)));
      _guestMembers = guestById.values.toList()
        ..sort((a, b) => AuthService.profileDisplayName(a)
            .compareTo(AuthService.profileDisplayName(b)));
      _bookings = bookings;
      _feedbacks = feedbacks;
      _ratings = ratings;
      _sessions = sessions;
      _enrollments = enrollments;
      _studentNotes = notes;
      _materials = materials;
      _staffUid = staffUid;
      _isOwner = isOwner;
      _writerName = writerName;
      _loading = false;
    });
  }

  String _monthAverageLabel() {
    final stats = LessonRatingService.monthStats(
      bookings: _bookings,
      teacherUid: _teacherUid,
      ratings: _ratings,
      fees: EnrollmentService.feeScheduleOf(_teacher),
    );
    if (stats.ratedCount <= 0) return '';
    return tf(context, ' · 이번달 평균 {p0} ({p1}건)', {'p0': stats.averageStarsLabel, 'p1': stats.ratedCount});
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr(context, message), style: TextStyle(fontFamily: "NotoSansKR")),
        backgroundColor: error ? Palette.danger : Palette.success,
      ),
    );
  }

  List<WeekBooking> _bookingsFor(String memberId) {
    return _bookings.where((b) => b.userId == memberId).toList();
  }

  /// 시간 변경·재설정으로 취소된 건은 빼고, 실제 수업 건수만 센다.
  bool _countsAsLesson(WeekBooking booking) {
    return !booking.isCancelled && booking.status != 'rejected';
  }

  int get _activeLessonCount =>
      _bookings.where(_countsAsLesson).length;

  OnlineSession? _sessionFor(WeekBooking booking) {
    final expected = booking.sessionId.trim().isNotEmpty
        ? booking.sessionId.trim()
        : EnrollmentService.sessionDocIdForBooking(booking.id);
    for (final session in _sessions) {
      if (session.id == expected || session.bookingId == booking.id) {
        return session;
      }
    }
    return null;
  }

  String _sessionIdFor(WeekBooking booking) {
    final session = _sessionFor(booking);
    if (session != null) return session.id;
    if (booking.sessionId.trim().isNotEmpty) return booking.sessionId.trim();
    return EnrollmentService.sessionDocIdForBooking(booking.id);
  }

  Future<void> _openFeedback(WeekBooking booking,
      {bool afterClass = false}) async {
    final existing =
        LessonFeedbackService.forBooking(_feedbacks, booking.id);
    final saved = await LessonFeedbackService.showEditor(
      context: context,
      booking: booking,
      existing: existing,
      canWrite: _canWrite,
      teacherId: _teacherUid,
      teacherName: (_teacher?['name']?.toString() ?? '').trim().isNotEmpty
          ? _teacher!['name'].toString()
          : _writerName,
    );
    if (saved) {
      _toast(afterClass
          ? tr(context, "피드백을 저장했습니다. 수강생은 종료된 수업에 별점을 남길 수 있습니다.")
          : tr(context, "피드백을 저장했습니다. 수업을 종료하면 수강생 별점 평가가 열립니다."));
      await _load();
    } else if (afterClass && mounted) {
      _toast(tr(context, "수업은 종료되었습니다. 별점 평가는 이미 요청되었고, 피드백은 나중에 작성할 수 있습니다."));
      await _load();
    }
  }

  Future<void> _enterAsHost(WeekBooking booking) async {
    if (_busy) return;
    if (!booking.isConfirmed) {
      _toast(tr(context, '확정된 예약만 화상수업으로 입장할 수 있습니다.'), error: true);
      return;
    }
    setState(() => _busy = true);
    final openUrl = await GoogleMeet.openForTeacher(_teacherUid);
    if (!mounted) return;
    if (openUrl == null) {
      setState(() => _busy = false);
      _toast(GoogleMeet.missingMessage, error: true);
      return;
    }
    final error = await EnrollmentService.setSessionLive(
      sessionId: _sessionIdFor(booking),
      isLive: true,
      hostName: _writerName,
      courseId: booking.courseId,
      bookingId: booking.id,
      userId: booking.userId,
      teacherId: booking.teacherId.isNotEmpty
          ? booking.teacherId
          : booking.nativeTeacherUid,
      meetingUrl: openUrl,
      memberName: booking.memberName,
      weekNumber: booking.weekNumber,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, '호스트로 입장했습니다. 수강생도 입장할 수 있습니다.'));
    await _load();
  }

  Future<void> _endClass(WeekBooking booking) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(context, "수업 종료"), style: TextStyle(fontFamily: "Jalnan")),
        content: Text(
          tr(context, "이 회차 화상수업을 종료할까요?\n종료하면 수강생에게 바로 별점 평가가 요청됩니다. 피드백은 이어서 작성해도 되고, 나중에 남겨도 됩니다. 별점 평가가 끝나야 수업이 종료 처리되고 정산에 포함됩니다."),
          style: TextStyle(fontFamily: "NotoSansKR", height: 1.5),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr(context, "취소"))),
          ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr(context, "수업 종료"))),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    final error = await EnrollmentService.setSessionLive(
      sessionId: _sessionIdFor(booking),
      isLive: false,
      hostName: _writerName,
      courseId: booking.courseId,
      bookingId: booking.id,
      userId: booking.userId,
      teacherId: _teacherUid.isNotEmpty
          ? _teacherUid
          : (booking.teacherId.isNotEmpty
              ? booking.teacherId
              : booking.nativeTeacherUid),
      memberName: booking.memberName,
      weekNumber: booking.weekNumber,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, '수업을 종료했습니다. 피드백은 선택 사항입니다.'));
    await _openFeedback(booking, afterClass: true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(child: CircularProgressIndicator());
    }
    if (_teacherUid.isEmpty) {
      return Center(
        child: Text(tr(context, "강사 정보를 찾을 수 없습니다."),
            style: TextStyle(fontFamily: "NotoSansKR")),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.all(20),
        children: [
          _profileCard(),
          SizedBox(height: 24),
          Text(
            tr(context, _viewingAssignedTeacher ? "담당 수강생" : "내 수강생"),
            style: TextStyle(fontFamily: "Jalnan", fontSize: 16),
          ),
          SizedBox(height: 8),
          Text(
            tr(context, "담당 회원의 화상수업 입장·종료와 회차별 피드백을 여기서 진행합니다. 수업을 종료하면 수강생에게 바로 별점 평가가 요청됩니다. 피드백은 선택이며, 별점이 끝나면 종료로 표시됩니다."),
            style: TextStyle(
                fontFamily: "NotoSansKR", fontSize: 13, color: Palette.grey600),
          ),
          SizedBox(height: 16),
          if (_members.isEmpty)
            Text(tr(context, "아직 배정된 회원이 없습니다."),
                style: TextStyle(
                    fontFamily: "NotoSansKR", color: Palette.grey500))
          else ...[
            ..._activeMembers().map(_memberCard),
            PackageHistoryFolder(
              records: _historyEnrollments(),
              memberLabelOf: (record) => record.memberName.trim().isNotEmpty
                  ? record.memberName
                  : record.email,
            ),
          ],
          SizedBox(height: 28),
          Text(tr(context, "타 수강생"), style: TextStyle(fontFamily: "Jalnan", fontSize: 16)),
          SizedBox(height: 8),
          Text(
            tr(
              context,
              _viewingAssignedTeacher
                  ? "다른 강사 담당이지만 이 강사 시간에 예약한 수강생입니다. 컨펌하면 수업 횟수에 포함됩니다."
                  : "다른 강사 담당이지만 내 스케줄로 예약한 수강생입니다. 컨펌하면 수업 횟수에 포함됩니다.",
            ),
            style: TextStyle(
                fontFamily: "NotoSansKR", fontSize: 13, color: Palette.grey600),
          ),
          SizedBox(height: 16),
          if (_guestMembers.isEmpty)
            Text(tr(context, "아직 타 수강생 수업이 없습니다."),
                style: TextStyle(
                    fontFamily: "NotoSansKR", color: Palette.grey500))
          else
            ..._guestMembers.map((member) => _memberCard(member, guest: true)),
          SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _profileCard() {
    final teacher = _teacher ?? {};
    final legalName = teacher['name']?.toString() ?? '';
    final nickname = teacher['nickname']?.toString().trim() ?? '';
    final name = AuthService.profileDisplayName(teacher, fallback: legalName);
    final email = teacher['email']?.toString() ?? '';
    final nationality = teacher['nationality']?.toString() ?? '';
    final intro = teacher['intro']?.toString() ?? '';
    final photoUrl = teacher['photoUrl']?.toString() ?? '';
    final phone = teacher['phone']?.toString() ?? '';
    final isOwnerTeacher = AuthService.docIsOwner(teacher);
    return Container(
      width: double.maxFinite,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.grey50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.grey200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _photo(photoUrl, 88),
              ),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isOwnerTeacher ? tf(context, '{p0} (메인 관리자 · 강사)', {'p0': name}): name,
                      style: TextStyle(fontFamily: "Jalnan", fontSize: 18),
                    ),
                    if (nickname.isNotEmpty &&
                        legalName.isNotEmpty &&
                        nickname != legalName) ...[
                      SizedBox(height: 4),
                      Text(tf(context, '이름 {p0}', {'p0': legalName}),
                          style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontSize: 13,
                              color: Palette.grey600)),
                    ],
                    if (email.isNotEmpty) ...[
                      SizedBox(height: 6),
                      Text(email,
                          style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontSize: 13,
                              color: Palette.grey600)),
                    ],
                    if (PhoneUtil.isValid(phone)) ...[
                      SizedBox(height: 6),
                      Text(PhoneUtil.display(phone),
                          style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontSize: 13,
                              color: Palette.grey600)),
                    ],
                    if (_canWrite && AuthService.bankLabel(teacher).isNotEmpty) ...[
                      SizedBox(height: 6),
                      Text(
                        AuthService.bankLabel(teacher),
                        style: TextStyle(
                            fontFamily: "NotoSansKR",
                            fontSize: 13,
                            color: Palette.grey600),
                      ),
                    ],
                    if (nationality.isNotEmpty) ...[
                      SizedBox(height: 8),
                      Container(
                        padding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Palette.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Palette.grey200),
                        ),
                        child: Text(nationality,
                            style: TextStyle(
                                fontFamily: "NotoSansKR",
                                fontSize: 12,
                                fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 12),
          Text(
            intro.trim().isEmpty ? tr(context, "소개가 아직 없습니다.") : intro,
            style: TextStyle(
              fontFamily: "NotoSansKR",
              fontSize: 14,
              height: 1.5,
              color: Palette.grey700,
            ),
          ),
          SizedBox(height: 10),
          Text(
            tf(
              context,
              _viewingAssignedTeacher
                  ? '담당 수강생 {p0}명 · 타 수강생 {p1}명 · 화상수업 {p2}건{p3}'
                  : '내 수강생 {p0}명 · 타 수강생 {p1}명 · 화상수업 {p2}건{p3}',
              {
                'p0': _members.length,
                'p1': _guestMembers.length,
                'p2': _activeLessonCount,
                'p3': _monthAverageLabel(),
              },
            ),
            style: TextStyle(
                fontFamily: "NotoSansKR",
                fontSize: 12,
                color: Palette.grey500),
          ),
          if (_canWrite) ...[
            SizedBox(height: 8),
            Text(
              GoogleMeet.fromProfile(_teacher).isEmpty
                  ? tr(context, "Google Meet 화상수업 링크: 미등록")
                  : "Google Meet: ${GoogleMeet.fromProfile(_teacher)}",
              style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 12,
                  color: GoogleMeet.fromProfile(_teacher).isEmpty
                      ? Palette.danger
                      : Palette.grey500),
            ),
            SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _editDisplayProfile,
                icon: Icon(Icons.edit_outlined, size: 18),
                label: Text(tr(context, "프로필 수정"),
                    style: TextStyle(fontFamily: "NotoSansKR")),
              ),
            ),
          ],
          if (isOwnerTeacher && _canWrite) ...[
            SizedBox(height: 16),
            Text(tr(context, "수업 받기"),
                style: TextStyle(fontFamily: "Jalnan", fontSize: 14)),
            SizedBox(height: 6),
            Text(
              tr(context, "결제 때 고르는 강사와, 다른 강사 수강생의 코티칭을 따로 켤 수 있습니다."),
              style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 12,
                  color: Palette.grey600),
            ),
            SizedBox(height: 10),
            _offerTile(TeacherBookingOffer.both),
            _offerTile(TeacherBookingOffer.coteach),
            _offerTile(TeacherBookingOffer.off),
          ],
        ],
      ),
    );
  }

  String get _bookingOffer =>
      TeacherBookingOffer.resolve(_teacher, isOwner: true);

  Widget _offerTile(String offer) {
    final selected = _bookingOffer == offer;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? Palette.secondaryDark.withValues(alpha: 0.08)
            : Palette.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: _busy ? null : () => _setBookingOffer(offer),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.maxFinite,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? Palette.secondaryDark : Palette.grey200,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 20,
                  color: selected ? Palette.secondaryDark : Palette.grey400,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        TeacherBookingOffer.label(offer),
                        style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        TeacherBookingOffer.description(offer),
                        style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontSize: 12,
                          color: Palette.grey600,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editDisplayProfile() async {
    final teacher = _teacher ?? {};
    final uid = _teacherUid;
    if (uid.isEmpty) return;
    final previousMeetLink = GoogleMeet.fromProfile(teacher);
    var meetLink = previousMeetLink;
    final saved = await ProfileEditDialog.show(
      context,
      title: tr(context, '프로필 수정'),
      googleMeetUrl: meetLink,
      onGoogleMeetChanged: (value) => meetLink = value,
      email: teacher['email']?.toString() ?? '',
      nickname: teacher['nickname']?.toString() ?? '',
      photoUrl: AuthService.profilePhotoUrl(teacher),
      helperText:
          tr(context, '로그인은 이메일 그대로 두고, 수업 목록에는 닉네임과 사진이 보입니다. 수강생이 고르는 강사 이름(영문 이름 등)은 관리자 수정에서 바꿉니다.'),
      onSave: ({
        required String nickname,
        Uint8List? photoBytes,
      }) {
        return AuthService.updateStaffDisplayProfile(
          teacherUid: uid,
          nickname: nickname,
          photoBytes: photoBytes,
          photoFileName: photoBytes == null ? null : 'photo.jpg',
          googleMeetUrl: meetLink.isEmpty && previousMeetLink.isEmpty
              ? null
              : meetLink,
        );
      },
    );
    if (!mounted || !saved) return;
    await _load();
    if (!mounted) return;
    _toast(tr(context, '프로필을 저장했습니다.'));
  }

  Future<void> _setBookingOffer(String offer) async {
    if (_bookingOffer == offer || _teacherUid.isEmpty) return;
    setState(() => _busy = true);
    final error = await AuthService.updateBookingOffer(
      teacherUid: _teacherUid,
      offer: offer,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error == null) {
        final next = Map<String, dynamic>.from(_teacher ?? {});
        next['bookingOffer'] = offer;
        _teacher = next;
      }
    });
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, '수업 받기 설정을 저장했습니다.'));
  }

  Widget _photo(String url, double size) {
    return ProfileAvatar(
      photoUrl: url,
      size: size,
      backgroundColor: Palette.grey200,
      foregroundColor: Palette.grey400,
    );
  }

  EnrollmentRecord? _enrollmentFor(WeekBooking booking) {
    for (final record in _enrollments) {
      if (record.userId == booking.userId &&
          record.courseId == booking.courseId) {
        return record;
      }
    }
    return null;
  }

  String _weekIdFor(WeekBooking booking) {
    final raw = booking.weekId.trim();
    if (raw.isNotEmpty) return raw;
    if (booking.courseId.isNotEmpty && booking.weekNumber > 0) {
      return EnrollmentService.defaultWeekId(
        booking.courseId,
        booking.weekNumber,
      );
    }
    return 'booking_${booking.id}';
  }

  List<LessonMaterial> _materialsForBooking({
    required WeekBooking booking,
    required EnrollmentRecord? enrollment,
  }) {
    if (enrollment == null) {
      return _materials.where((item) => item.bookingId == booking.id).toList();
    }
    final weekId = _weekIdFor(booking);
    return _materials.where((item) {
      if (item.enrollmentId != enrollment.id) return false;
      if (item.bookingId == booking.id) return true;
      if (item.weekId == weekId) return true;
      if (booking.weekNumber > 0 && item.weekNumber == booking.weekNumber) {
        return true;
      }
      return false;
    }).toList();
  }

  static const Color _juniorBorder = Color(0xFFEA7A1A);
  static const Color _glimmerBorder = Palette.darkTeal;

  List<EnrollmentRecord> _memberActiveEnrollments(String memberId) {
    return _enrollments
        .where((item) =>
            item.userId == memberId &&
            item.isActive &&
            !EnrollmentService.isPackageFinished(item))
        .toList();
  }

  bool _memberOnlyHistory(String memberId) {
    final active = _memberActiveEnrollments(memberId);
    if (active.isNotEmpty) return false;
    final finished = _enrollments.where((item) =>
        item.userId == memberId && EnrollmentService.isPackageFinished(item));
    return finished.isNotEmpty;
  }

  List<Map<String, dynamic>> _activeMembers() {
    return _members
        .where((member) {
          final id = member['uid']?.toString() ?? '';
          if (id.isEmpty) return true;
          return !_memberOnlyHistory(id);
        })
        .toList();
  }

  List<EnrollmentRecord> _historyEnrollments() {
    final ids = <String>{
      for (final member in _members)
        if ((member['uid']?.toString() ?? '').isNotEmpty)
          member['uid'].toString(),
    };
    return EnrollmentService.finishedPackages(
      _enrollments.where((item) => ids.contains(item.userId)),
    );
  }

  /// 글리머 주니어 수강이면 junior, 그 외 온라인 수강이면 glimmer, 없으면 null.
  String? _programKindFor(String memberId, List<WeekBooking> lessons) {
    final records =
        _enrollments.where((item) => item.userId == memberId && item.isActive);
    final hasJunior = records.any(
          (item) => EnrollmentService.isJuniorCourse(item.courseId),
        ) ||
        lessons.any((item) => item.isJunior);
    if (hasJunior) return 'junior';
    final hasGlimmer = records.any(
          (item) =>
              !EnrollmentService.isJuniorCourse(item.courseId) &&
              item.courseId != OnlineCourse.enrolledFreeTalk.id,
        ) ||
        lessons.any((item) =>
            !item.isJunior &&
            item.courseId != OnlineCourse.enrolledFreeTalk.id &&
            item.courseId.isNotEmpty);
    if (hasGlimmer) return 'glimmer';
    return null;
  }

  Widget _memberCard(Map<String, dynamic> member, {bool guest = false}) {
    final memberId = member['uid']?.toString() ?? '';
    final name = AuthService.profileDisplayName(member, fallback: '');
    final email = member['email']?.toString() ?? '';
    final assignedTeacherName = member['assignedTeacherName']?.toString() ?? '';
    final lessons = _bookingsFor(memberId)
      ..sort((a, b) {
        final byWeek = a.weekNumber.compareTo(b.weekNumber);
        if (byWeek != 0) return byWeek;
        return a.date.compareTo(b.date);
      });
    final activeLessonCount = lessons.where(_countsAsLesson).length;
    final note = (_studentNotes[memberId] ?? '').trim();
    final kind = _programKindFor(memberId, lessons);
    final isJunior = kind == 'junior';
    final borderColor = isJunior
        ? _juniorBorder
        : kind == 'glimmer'
            ? _glimmerBorder
            : Palette.grey200;
    return Card(
      margin: EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor, width: isJunior || kind == 'glimmer' ? 2 : 1),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isJunior)
              Container(
                width: double.maxFinite,
                padding: EdgeInsets.fromLTRB(14, 10, 10, 10),
                color: _juniorBorder.withValues(alpha: 0.1),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '글리머 주니어'),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: _juniorBorder,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          UrlUtil.open(AcademyLmsLinks.trophy9ClassRecordUrl),
                      icon: Icon(Icons.open_in_new, size: 16, color: _juniorBorder),
                      label: Text(
                        tr(context, 'Trophy9 기록'),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _juniorBorder,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
              )
            else if (kind == 'glimmer')
              Container(
                width: double.maxFinite,
                padding: EdgeInsets.fromLTRB(14, 8, 14, 8),
                color: _glimmerBorder.withValues(alpha: 0.08),
                child: Text(
                  tr(context, '글리머 온라인'),
                  style: TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: _glimmerBorder,
                  ),
                ),
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              leading: guest
                  ? Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Palette.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        tr(context, "타"),
                        style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Palette.accent,
                        ),
                      ),
                    )
                  : ProfileAvatar.fromData(member, size: 40, fallback: name),
              title: Text(
                name.isEmpty ? email : name,
                style: TextStyle(
                    fontFamily: "NotoSansKR", fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  if (guest && assignedTeacherName.isNotEmpty)
                    tf(context, '담당 {p0}', {'p0': assignedTeacherName}),
                  tf(context, '화상수업 {p0}건', {'p0': activeLessonCount}),
                  if (note.isNotEmpty) note,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey600),
              ),
              children: [
                if (_canWrite && memberId.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        final ok = await DirectMessageDialog.show(
                          context,
                          toUserId: memberId,
                          toDisplayName:
                              name.isEmpty ? (email.isEmpty ? tr(context, '수강생') : email) : name,
                        );
                        if (!mounted || !ok) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              tr(context, '메시지를 보냈습니다. 수강생 알림 종에서 확인할 수 있습니다.'),
                              style: const TextStyle(fontFamily: 'NotoSansKR'),
                            ),
                            backgroundColor: Palette.success,
                          ),
                        );
                      },
                      icon: Icon(Icons.mail_outline,
                          size: 16, color: Palette.secondaryDark),
                      label: Text(
                        tr(context, '수강생에게 메시지'),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 13,
                          color: Palette.secondaryDark,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 8),
                ],
                if (_teacherUid.isNotEmpty)
                  TeacherStudentNoteField(
                    teacherId: _teacherUid,
                    studentId: memberId,
                    initialNote: note,
                    enabled: _canWrite,
                    onSaved: (value) {
                      setState(() {
                        _studentNotes[memberId] = value;
                      });
                    },
                  ),
                if (_teacherUid.isNotEmpty) SizedBox(height: 12),
                if (lessons.every(
                    (b) => b.isCancelled || b.status == 'rejected' || b.isAppliedChangeRequest))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr(context, "아직 화상수업 이력이 없습니다."),
                      style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontSize: 13,
                          color: Palette.grey500),
                    ),
                  )
                else
                  ..._lessonSections(lessons),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool _bookingCompleted(WeekBooking booking) {
    final rating = LessonRatingService.forBooking(_ratings, booking.id);
    final feedback = LessonFeedbackService.forBooking(_feedbacks, booking.id);
    return EnrollmentService.bookingIsLessonComplete(
      booking,
      session: _sessionFor(booking),
      rated: rating?.isRated == true,
      feedbackWritten: feedback?.hasContent == true,
    );
  }

  /// 상단에는 이번/다음 수업 1개만, 이후·수강완료는 접어 둔다.
  List<Widget> _lessonSections(List<WeekBooking> lessons) {
    final open = <WeekBooking>[];
    final finished = <WeekBooking>[];
    for (final booking in lessons) {
      if (booking.isCancelled || booking.status == 'rejected' || booking.isAppliedChangeRequest) continue;
      if (_bookingCompleted(booking)) {
        finished.add(booking);
      } else {
        open.add(booking);
      }
    }
    open.sort(EnrollmentService.compareBookingStart);
    finished.sort((a, b) => EnrollmentService.compareBookingStart(b, a));

    WeekBooking? focus;
    for (final booking in open) {
      final session = _sessionFor(booking);
      if (session?.isLiveNow == true) {
        focus = booking;
        break;
      }
    }
    // 종료 후 별점 대기 회차를 이번 수업에 둔다.
    if (focus == null) {
      for (final booking in open) {
        final rating = LessonRatingService.forBooking(_ratings, booking.id);
        if (EnrollmentService.bookingAwaitingStudentRating(
          booking,
          session: _sessionFor(booking),
          rated: rating?.isRated == true,
          canStudentRate: rating?.canStudentRate == true,
        )) {
          focus = booking;
          break;
        }
      }
    }
    focus ??= open.isEmpty ? null : open.first;
    final later = <WeekBooking>[
      for (final booking in open)
        if (focus == null || booking.id != focus.id) booking,
    ];

    return [
      if (focus != null) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              tr(context, '이번 수업'),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: Palette.darkTeal,
              ),
            ),
          ),
        ),
        _lessonRow(focus, featured: true),
      ],
      if (later.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: false,
            tilePadding: EdgeInsets.zero,
            title: Text(
              tf(context, '이후 수업 {p0}', {'p0': later.length}),
              style: TextStyle(
                  fontFamily: "NotoSansKR", fontWeight: FontWeight.w700),
            ),
            children: later.map((booking) => _lessonRow(booking)).toList(),
          ),
        ),
      if (finished.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: false,
            tilePadding: EdgeInsets.zero,
            title: Text(
              tf(context, '수강완료 {p0}', {'p0': finished.length}),
              style: TextStyle(
                  fontFamily: "NotoSansKR", fontWeight: FontWeight.w700),
            ),
            children: finished
                .map((booking) => _lessonRow(booking, archive: true))
                .toList(),
          ),
        ),
    ];
  }

  Widget _lessonRow(
    WeekBooking booking, {
    bool archive = false,
    bool featured = false,
  }) {
    final feedback = LessonFeedbackService.forBooking(_feedbacks, booking.id);
    final rating = LessonRatingService.forBooking(_ratings, booking.id);
    final written = feedback != null && feedback.hasContent;
    final course = OnlineCourse.findById(booking.courseId);
    final session = _sessionFor(booking);
    final live = session?.isLiveNow == true;
    final ended = EnrollmentService.sessionHasEnded(session);
    final closed = _bookingCompleted(booking);
    final canHost =
        !archive && _canWrite && booking.isConfirmed && !ended && !closed;
    final canEnd = !archive &&
        _canWrite &&
        booking.isConfirmed &&
        !closed &&
        (live || (session?.isLive == true) || !ended);
    final enrollment = _enrollmentFor(booking);
    final weekId = _weekIdFor(booking);
    final materials = _materialsForBooking(
      booking: booking,
      enrollment: enrollment,
    );
    final canAttach = enrollment != null;
    final when =
        '${EnrollmentService.formatBookingDate(booking.date)} ${EnrollmentService.formatBookingTime(booking.time)}';
    final statusBit = live
        ? tr(context, '수업 중')
        : closed
            ? tr(context, '수강완료')
            : ended
                ? tr(context, '평가 대기')
                : booking.isPending
                    ? booking.statusLabel
                    : '';
    final heading = [
      if (booking.weekNumber > 0)
        tf(context, '{p0}회차', {'p0': booking.weekNumber}),
      when,
      if (statusBit.isNotEmpty) statusBit,
    ].join(' · ');

    return Container(
      width: double.maxFinite,
      margin: EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: featured
            ? Palette.white
            : (closed
                ? Palette.success.withValues(alpha: 0.06)
                : Palette.grey50),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: live || featured
              ? Palette.darkTeal
              : closed
                  ? Palette.success.withValues(alpha: 0.45)
                  : Palette.grey200,
          width: live || featured ? 1.5 : 1,
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: featured,
          tilePadding: EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          childrenPadding: EdgeInsets.fromLTRB(12, 0, 12, 12),
          title: Text(
            heading,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: "NotoSansKR",
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: closed ? Palette.success : Palette.black,
            ),
          ),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: written
                        ? Palette.secondary.withValues(alpha: 0.12)
                        : Palette.grey200,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    written ? tr(context, "피드백 작성됨") : tr(context, "피드백 미작성"),
                    style: TextStyle(
                      fontFamily: "NotoSansKR",
                      fontSize: 11,
                      color:
                          written ? Palette.secondaryDark : Palette.grey600,
                    ),
                  ),
                ),
                LessonRatingStatusChip(rating: rating),
                if (canHost)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Palette.darkTeal,
                      foregroundColor: Palette.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _busy ? null : () => _enterAsHost(booking),
                    icon: Icon(Icons.videocam, size: 16),
                    label: Text(tr(context, "호스트로 입장"),
                        style:
                            TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
                  ),
                if (canEnd && !ended)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _endClass(booking),
                    icon: Icon(Icons.stop_circle, size: 16),
                    label: Text(tr(context, "수업 종료"),
                        style:
                            TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
                  ),
                TextButton(
                  onPressed: () => _openFeedback(booking),
                  child: Text(
                    written
                        ? (_canWrite
                            ? tr(context, '피드백 확인 · 수정')
                            : tr(context, '피드백 확인'))
                        : (_canWrite
                            ? tr(context, '피드백 작성')
                            : tr(context, '확인')),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        color: Palette.secondaryDark),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            if (!canAttach)
              Text(
                tr(context, '이 학생의 수강 기록을 찾지 못해 아직 파일을 보낼 수 없습니다.'),
                style: TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: 12,
                  color: Palette.grey600,
                ),
              )
            else
              LessonMaterialTeacherPanel(
                materials: materials,
                enabled: _canWrite,
                busy: _busy,
                onUpload: (bytes, fileName) async {
                  setState(() => _busy = true);
                  final error = await LessonMaterialService.upload(
                    enrollment: enrollment,
                    weekId: weekId,
                    weekNumber: booking.weekNumber,
                    bookingId: booking.id,
                    teacherId: _teacherUid,
                    bytes: bytes,
                    fileName: fileName,
                    teacherName: _writerName,
                    courseTitle: course?.title ?? booking.courseId,
                    currentForWeek: materials,
                  );
                  if (!mounted) return error;
                  _materials = await LessonMaterialService.listForTeacher(
                    _teacherUid,
                  );
                  setState(() => _busy = false);
                  return error;
                },
                onDelete: (item) async {
                  setState(() => _busy = true);
                  final error = await LessonMaterialService.remove(
                    materialId: item.id,
                    teacherId: _teacherUid,
                  );
                  if (!mounted) return error;
                  _materials.removeWhere((m) => m.id == item.id);
                  setState(() => _busy = false);
                  return error;
                },
              ),
            if (rating != null && rating.review.trim().isNotEmpty) ...[
              SizedBox(height: 8),
              Text(
                rating.review.trim(),
                style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 13,
                  height: 1.45,
                  color: Palette.grey800,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
