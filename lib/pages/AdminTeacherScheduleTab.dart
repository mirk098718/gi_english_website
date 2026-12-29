// ignore: deprecated_member_use
import 'package:gi_english_website/util/html_stub.dart'
    if (dart.library.html) 'dart:html' as html;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AppRoutes.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/class/TeacherClassBands.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/LessonFeedbackService.dart';
import 'package:gi_english_website/util/LessonRatingService.dart';
import 'package:gi_english_website/util/NotificationService.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/ScheduleChangeRequestService.dart';
import 'package:gi_english_website/util/ScheduleZone.dart';
import 'package:gi_english_website/util/PhoneUtil.dart';
import 'package:gi_english_website/util/TeacherPayroll.dart';
import 'package:gi_english_website/util/TeacherScheduleService.dart';
import 'package:gi_english_website/util/GoogleMeet.dart';
import 'package:gi_english_website/util/LessonMaterialService.dart';
import 'package:gi_english_website/widget/AdminTeacherReplaceDialog.dart';
import 'package:gi_english_website/widget/LessonMaterialPanel.dart';
import 'package:gi_english_website/widget/TeacherMonthLessonSummary.dart';
import 'package:gi_english_website/pages/StudentDetailPage.dart';
import 'package:gi_english_website/widget/AdminContentWidth.dart';
import 'package:gi_english_website/widget/NotificationBellButton.dart';
import 'package:gi_english_website/widget/SiteLogoButton.dart';

/// 스케줄만 따로 보는 전체 화면. `/schedule` 또는 허브의 ‘새 화면으로 열기’.
class AdminTeacherSchedulePage extends StatefulWidget {
  final bool? showAllBookings;
  final String teacherUid;

  const AdminTeacherSchedulePage({
    Key? key,
    this.showAllBookings,
    this.teacherUid = '',
  }) : super(key: key);

  static bool matchesUri(Uri uri) {
    if (uri.queryParameters['view'] == 'schedule') return true;
    return uri.path.toLowerCase().contains('/schedule');
  }

  static void openNewScreen(
    BuildContext context, {
    required bool showAllBookings,
    String teacherUid = '',
  }) {
    if (kIsWeb) {
      final path = AppRoutes.schedulePath(
        showAllBookings: showAllBookings,
        teacherUid: teacherUid,
      );
      final url = '${html.window.location.origin}$path';
      html.window.open(url, 'giSchedule');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AdminTeacherSchedulePage(
          showAllBookings: showAllBookings,
          teacherUid: teacherUid,
        ),
      ),
    );
  }

  @override
  State<AdminTeacherSchedulePage> createState() =>
      _AdminTeacherSchedulePageState();
}

class _AdminTeacherSchedulePageState extends State<AdminTeacherSchedulePage> {
  bool _checking = true;
  bool _authorized = false;
  bool _showAll = false;
  String _teacherUid = '';

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final isStaff = await AuthService.isStaff();
    if (!mounted) return;
    final fromQuery = Uri.base.queryParameters['all'] == '1';
    final teacherFromQuery = Uri.base.queryParameters['teacher'] ?? '';
    setState(() {
      _authorized = isStaff;
      _showAll = widget.showAllBookings ?? fromQuery;
      _teacherUid = widget.teacherUid.isNotEmpty
          ? widget.teacherUid
          : teacherFromQuery;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (!_authorized) {
      return Scaffold(
        appBar: AppBar(
          leading: SiteLogo.staffLeading(context),
          leadingWidth: SiteLogo.staffLeadingWidth(context),
          title: Text(tr(context, '내 스케줄'), style: TextStyle(fontFamily: "NotoSansKR")),
          backgroundColor: Palette.navy,
          foregroundColor: Palette.white,
        ),
        body: Center(
          child: Text(
            tr(context, '강사 또는 관리자로 로그인한 뒤 다시 열어 주세요.'),
            style: TextStyle(fontFamily: "NotoSansKR"),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Palette.white,
      appBar: AppBar(
        leading: SiteLogo.staffLeading(context),
        leadingWidth: SiteLogo.staffLeadingWidth(context),
        title: Text(tr(context, '내 스케줄'),
            style: TextStyle(fontFamily: "NotoSansKR")),
        backgroundColor: Palette.navy,
        foregroundColor: Palette.white,
      ),
      body: SafeArea(
        child: AdminContentWidth(
          child: AdminTeacherScheduleTab(
            showAllBookings: _showAll,
            standalone: true,
            teacherUid: _teacherUid,
          ),
        ),
      ),
    );
  }
}

enum _OverviewKind { pending, confirmed, completed, cancelled }

/// 강사 스케줄(불가 시간)과 수업 예약을 한 화면에서 보고 컨펌한다.
class AdminTeacherScheduleTab extends StatefulWidget {
  final bool showAllBookings;
  final bool standalone;
  final String teacherUid;
  final bool schoolOverview;

  const AdminTeacherScheduleTab({
    Key? key,
    this.showAllBookings = false,
    this.teacherUid = '',
    this.standalone = false,
    this.schoolOverview = false,
  }) : super(key: key);

  /// 칸을 감싸는 여백. 왼쪽 시간 라벨에는 이 여백이 없다.
  static const double slotPadding = 1;

  /// 다른 나라 시각이 붙으면 시간 라벨이 두 줄이 된다.
  static double timeRowHeight({required bool otherZone}) =>
      otherZone ? 50 : 36;

  /// 칸 테두리 높이. 위아래 여백을 더하면 [timeRowHeight]와 같다.
  static double slotHeight({required bool otherZone}) =>
      timeRowHeight(otherZone: otherZone) - slotPadding * 2;

  @override
  _AdminTeacherScheduleTabState createState() =>
      _AdminTeacherScheduleTabState();
}

class _AdminTeacherScheduleTabState extends State<AdminTeacherScheduleTab> {
  TeacherAvailability _availability = TeacherAvailability(teacherUid: '');
  List<WeekBooking> _bookings = [];
  List<LessonRating> _ratings = [];
  List<LessonFeedback> _feedbacks = [];
  List<OnlineSession> _sessions = [];
  List<TeacherSettlement> _settlements = [];
  List<EnrollmentRecord> _enrollments = [];
  List<LessonMaterial> _materials = [];
  List<AppNotification> _notifications = [];
  DateTime _weekStart = EnrollmentService.weekStart(DateTime.now());
  bool _loading = true;
  bool _saving = false;
  bool _materialBusy = false;
  String _teacherUid = '';
  String _writerName = '';
  String _staffPhone = '';
  TeacherFeeSchedule _fees = const TeacherFeeSchedule();
  DateTime? _selectAnchorDate;
  String? _selectAnchorTime;
  bool _selecting = false;
  final Set<String> _selectedKeys = {};
  TeacherClassBands _bands = TeacherClassBands.empty;
  bool _savingBands = false;
  String _zoneId = ScheduleZone.koreaId;
  bool _isOwner = false;
  /// false면 주간 시간표. true일 때만 한달 달력을 보여 준다.
  bool _monthCalendarView = false;
  DateTime _monthCursor = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final isOwner = await AuthService.isAdmin();
    final uid = widget.teacherUid.isNotEmpty
        ? widget.teacherUid
        : await AuthService.currentStaffUid();
    await EnrollmentService.publishFixedSessionPlans(uid);
    final availability = widget.schoolOverview
        ? TeacherAvailability(teacherUid: uid)
        : await TeacherScheduleService.load(uid);
    final bookings = widget.schoolOverview
        ? await EnrollmentService.staffWeekBookings(mineOnly: false)
        : widget.teacherUid.isNotEmpty
            ? await EnrollmentService.weekBookingsForTeacher(uid)
            : await EnrollmentService.staffWeekBookings(
                mineOnly: !widget.showAllBookings,
              );
    await GoogleMeet.preload([
      uid,
      if (isOwner)
        for (final booking in bookings)
          if (booking.isConfirmed)
            _meetTeacherFor(booking, isOwner: isOwner, uid: uid),
    ]);
    final bookingIds = bookings.map((b) => b.id);
    final ratings = uid.isEmpty
        ? <LessonRating>[]
        : LessonRatingService.mergeById([
            ...await LessonRatingService.listForTeacher(uid),
            ...await LessonRatingService.listForBookingIds(bookingIds),
          ]);
    final feedbacks = uid.isEmpty
        ? <LessonFeedback>[]
        : LessonFeedbackService.mergeById([
            ...await LessonFeedbackService.listForTeacher(uid),
            ...await LessonFeedbackService.listForBookingIds(bookingIds),
          ]);
    final sessions = uid.isEmpty
        ? <OnlineSession>[]
        : await EnrollmentService.sessionsForTeacher(uid);
    final settlements = uid.isEmpty || widget.schoolOverview
        ? <TeacherSettlement>[]
        : await AuthService.listLessonSettlementsFor(uid);
    if (widget.standalone || widget.schoolOverview) {
      var fees = const TeacherFeeSchedule();
      if (widget.standalone && !widget.schoolOverview && uid.isNotEmpty) {
        final profile = widget.teacherUid.isNotEmpty
            ? await AuthService.staffProfile(widget.teacherUid)
            : await AuthService.currentStaffProfile();
        fees = EnrollmentService.feeScheduleOf(profile);
      }
      if (!mounted) return;
      setState(() {
        _isOwner = isOwner;
        _teacherUid = uid;
        _availability = availability;
        _bands = availability.classBands;
        _bookings = bookings;
        _ratings = ratings;
        _feedbacks = feedbacks;
        _sessions = sessions;
        _settlements = settlements;
        _enrollments = [];
        _materials = [];
        _staffPhone = '';
        _writerName = '';
        _fees = fees;
        _notifications = [];
        _loading = false;
      });
      return;
    }
    final profile = widget.teacherUid.isNotEmpty
        ? await AuthService.staffProfile(widget.teacherUid)
        : await AuthService.currentStaffProfile();
    final fees = EnrollmentService.feeScheduleOf(profile);
    final writerName = await AuthService.getAdminName();
    final notifications = widget.teacherUid.isNotEmpty
        ? <AppNotification>[]
        : await NotificationService.listMine();
    final enrollments =
        await EnrollmentService.listEnrollments(teacherUid: uid);
    final materials = uid.isEmpty
        ? <LessonMaterial>[]
        : await LessonMaterialService.listForTeacher(uid);
    if (!mounted) return;
    setState(() {
      _isOwner = isOwner;
      _teacherUid = uid;
      _availability = availability;
      _bands = availability.classBands;
      _bookings = bookings;
      _ratings = ratings;
      _feedbacks = feedbacks;
      _sessions = sessions;
      _settlements = settlements;
      _enrollments = enrollments;
      _materials = materials;
      _staffPhone = profile?['phone']?.toString() ?? '';
      _writerName = (profile?['name']?.toString() ?? '').trim().isNotEmpty
          ? profile!['name'].toString().trim()
          : writerName;
      _fees = fees;
      _notifications = notifications.where((item) => !item.read).toList();
      _loading = false;
    });
  }

  bool _canOfferReschedule(WeekBooking booking) {
    if (!booking.isPending && !booking.isConfirmed) return false;
    if (_isOwner) return true;
    return !widget.schoolOverview;
  }

  Future<TeacherAvailability> _availabilityForReschedule(
      WeekBooking booking) async {
    if (!widget.schoolOverview) return _availability;
    final teacherUid = booking.teacherId.isNotEmpty
        ? booking.teacherId
        : booking.nativeTeacherUid;
    if (teacherUid.isEmpty) {
      return TeacherAvailability(teacherUid: '');
    }
    return TeacherScheduleService.load(teacherUid);
  }

  Future<void> _promptOwnerBookingActions(WeekBooking booking) async {
    final canEnter = booking.isConfirmed && _board.isOnDeck(booking);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  tf(context, '{p0} {p1}', {
                    'p0': EnrollmentService.formatBookingDate(booking.date),
                    'p1': EnrollmentService.formatBookingTime(booking.time),
                  }),
                  style: TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  booking.memberName.isNotEmpty
                      ? booking.memberName
                      : booking.userId,
                  style: TextStyle(fontFamily: 'NotoSansKR'),
                ),
              ),
              if (canEnter)
                ListTile(
                  leading: Icon(Icons.videocam_outlined),
                  title: Text(
                    tr(context, '화상 수업 들어가기'),
                    style: TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'enter'),
                ),
              if (_isOwner && (booking.isPending || booking.isConfirmed))
                ListTile(
                  leading: Icon(Icons.swap_horiz),
                  title: Text(
                    tr(context, '강사 교체'),
                    style: TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                  subtitle: Text(
                    tr(context, '이 수업의 강사를 지금 바로 바꿉니다.'),
                    style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'teacher'),
                ),
              if (_canOfferReschedule(booking))
                ListTile(
                  leading: Icon(Icons.schedule),
                  title: Text(
                    tr(context, '다른 요일·시간으로 변경'),
                    style: TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                  subtitle: Text(
                    tr(context, '날짜를 고르면 요일이 바뀝니다.'),
                    style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'reschedule'),
                ),
              ListTile(
                leading: Icon(Icons.close),
                title: Text(tr(context, '닫기'),
                    style: TextStyle(fontFamily: 'NotoSansKR')),
                onTap: () => Navigator.pop(sheetContext),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'enter') {
      await _openVideoForBooking(booking);
      return;
    }
    if (action == 'reschedule') {
      await _promptReschedule(booking);
    }
    if (action == 'teacher') {
      await _replaceBookingTeacher(booking);
    }
  }

  Future<void> _replaceBookingTeacher(WeekBooking booking) async {
    if (!_isOwner) return;
    final enrollment = _enrollmentFor(booking);
    final saved = await AdminTeacherReplaceDialog.show(
      context,
      enrollmentId: enrollment?.id ?? '',
      userId: booking.userId,
      courseId: booking.courseId,
      currentTeacherId: booking.teacherId.isNotEmpty
          ? booking.teacherId
          : booking.nativeTeacherUid,
      bookingId: booking.id,
      title:
          '${booking.memberName.isNotEmpty ? booking.memberName : booking.userId} · ${EnrollmentService.formatBookingDate(booking.date)} ${EnrollmentService.formatBookingTime(booking.time)}',
    );
    if (!saved || !mounted) return;
    await _refresh();
  }

  Future<void> _promptReschedule(WeekBooking booking) async {
    if (!_canOfferReschedule(booking)) return;
    final asRequest = !_isOwner;
    if (asRequest && widget.schoolOverview) return;
    DateTime? pickedDate = EnrollmentService.dateOnly(booking.date);
    String pickedTime = booking.time;
    final reasonCtrl = TextEditingController();
    final slotAvailability = await _availabilityForReschedule(booking);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            final openTimes = EnrollmentService.bookingTimeSlots.where((time) {
              if (asRequest && slotAvailability.isClosed(pickedDate!, time)) {
                return false;
              }
              if (slotAvailability.isOccupied(pickedDate!, time) &&
                  !(EnrollmentService.dateOnly(booking.date) == pickedDate &&
                      booking.time == time)) {
                return false;
              }
              return true;
            }).toList();
            if (openTimes.isNotEmpty && !openTimes.contains(pickedTime)) {
              pickedTime = openTimes.first;
            }
            return AlertDialog(
              title: Text(
                tr(context, asRequest ? '시간 변경 요청' : '시간 변경'),
                style: TextStyle(fontFamily: 'Jalnan', fontSize: 16),
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tf(context, '지금 {p0} {p1}', {
                        'p0': EnrollmentService.formatBookingDate(booking.date),
                        'p1': EnrollmentService.formatBookingTime(booking.time),
                      }),
                      style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 13,
                          color: Palette.grey700),
                    ),
                    if (!asRequest) ...[
                      SizedBox(height: 8),
                      Text(
                        tr(context, '날짜를 바꾸면 다른 요일로도 옮길 수 있습니다.'),
                        style: TextStyle(
                            fontFamily: 'NotoSansKR',
                            fontSize: 12,
                            color: Palette.grey600,
                            height: 1.4),
                      ),
                    ],
                    if (asRequest) ...[
                      SizedBox(height: 8),
                      Text(
                        tr(context, '되도록 미리 불가 시간을 닫아 두세요. 요청은 꼭 필요할 때만 보냅니다. 수강생과 메인 관리자에게 알림이 갑니다.'),
                        style: TextStyle(
                            fontFamily: 'NotoSansKR',
                            fontSize: 12,
                            color: Palette.grey600,
                            height: 1.4),
                      ),
                    ],
                    SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final next = await showDatePicker(
                          context: dialogContext,
                          initialDate: pickedDate!,
                          firstDate: DateTime.now()
                              .subtract(const Duration(days: 1)),
                          lastDate:
                              DateTime.now().add(const Duration(days: 120)),
                          helpText: tr(context, '옮길 날짜(요일)'),
                        );
                        if (next == null) return;
                        setLocal(() {
                          pickedDate = EnrollmentService.dateOnly(next);
                        });
                      },
                      icon: Icon(Icons.event, size: 18),
                      label: Text(
                        EnrollmentService.formatBookingDate(pickedDate!),
                        style: TextStyle(fontFamily: 'NotoSansKR'),
                      ),
                    ),
                    SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue:
                          openTimes.contains(pickedTime) ? pickedTime : null,
                      decoration: InputDecoration(
                        labelText: tr(context, '새 시간'),
                        border: OutlineInputBorder(),
                      ),
                      items: openTimes
                          .map((time) => DropdownMenuItem(
                                value: time,
                                child: Text(
                                  EnrollmentService.formatBookingTime(time),
                                  style: TextStyle(fontFamily: 'NotoSansKR'),
                                ),
                              ))
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setLocal(() => pickedTime = value);
                      },
                    ),
                    if (asRequest) ...[
                      SizedBox(height: 12),
                      TextField(
                        controller: reasonCtrl,
                        maxLines: 4,
                        maxLength: ScheduleChangeRequestService.maxReasonLength,
                        decoration: InputDecoration(
                          labelText: tr(context, '변경 사유'),
                          hintText: tr(context, '수강생에게 보낼 사유를 적어 주세요.'),
                          border: OutlineInputBorder(),
                        ),
                        style: TextStyle(fontFamily: 'NotoSansKR'),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(tr(context, '닫기')),
                ),
                ElevatedButton(
                  onPressed: openTimes.isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, true),
                  child: Text(tr(context, asRequest ? '요청 보내기' : '시간 바꾸기')),
                ),
              ],
            );
          },
        );
      },
    );
    final reason = reasonCtrl.text;
    reasonCtrl.dispose();
    if (ok != true || pickedDate == null) return;
    String? error;
    if (asRequest) {
      error = await ScheduleChangeRequestService.createTeacherRequest(
        booking: booking,
        toDate: pickedDate!,
        toTime: pickedTime,
        reason: reason,
      );
    } else {
      error = await EnrollmentService.adminRescheduleBooking(
        current: booking,
        date: pickedDate!,
        time: pickedTime,
      );
      final requestId = booking.teacherChangeRequestId;
      if (error == null && requestId.isNotEmpty) {
        await ScheduleChangeRequestService.markApplied(requestId);
      }
    }
    if (!mounted) return;
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, asRequest ? '시간 변경 요청을 보냈습니다.' : '수업 시간을 바꿨습니다.'));
    await _refresh();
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

  List<LessonMaterial> _materialsForBooking(WeekBooking booking) {
    final enrollment = _enrollmentFor(booking);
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

  bool _belongsOnMyCalendar(WeekBooking booking) {
    if (widget.schoolOverview || widget.showAllBookings) return true;
    if (_teacherUid.isEmpty) return false;
    return booking.teacherId == _teacherUid ||
        booking.nativeTeacherUid == _teacherUid ||
        booking.rosterTeacherId == _teacherUid;
  }

  bool _isSlotPast(DateTime date, String time, {int minutes = 0}) {
    final at = EnrollmentService.bookingDateTime(date, time);
    if (at == null) return false;
    final length =
        minutes > 0 ? minutes : EnrollmentService.lessonMinutes;
    return DateTime.now().isAfter(at.add(Duration(minutes: length)));
  }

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

  bool _isLessonComplete(WeekBooking booking) {
    final rating = LessonRatingService.forBooking(_ratings, booking.id);
    final feedback = LessonFeedbackService.forBooking(_feedbacks, booking.id);
    return EnrollmentService.bookingIsLessonComplete(
      booking,
      session: _sessionFor(booking),
      rated: rating?.isRated == true,
      feedbackWritten: feedback?.hasContent == true,
    );
  }

  /// 지난 시각 수업(피드백·별점 이어쓰기용). 취소는 완료로 보지 않는다.
  bool _isBookingSettled(WeekBooking booking) {
    if (booking.isCancelled || booking.status == 'rejected') return false;
    return booking.isConfirmed &&
        _isSlotPast(booking.date, booking.time, minutes: booking.lessonMinutes);
  }

  WeekBooking? _bookingAt(DateTime date, String time) {
    final day = EnrollmentService.dateOnly(date);
    WeekBooking? confirmed;
    WeekBooking? rejected;
    for (final booking in _bookings) {
      if (!_belongsOnMyCalendar(booking)) continue;
      if (EnrollmentService.dateOnly(booking.date) != day) continue;
      if (booking.time.trim() != time.trim()) continue;
      if (booking.isAppliedChangeRequest) continue;
      if (booking.isPending) return booking;
      if (booking.isConfirmed) confirmed ??= booking;
      if (booking.status == 'rejected') rejected ??= booking;
    }
    return confirmed ?? rejected;
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr(context, message), style: TextStyle(fontFamily: "NotoSansKR")),
        backgroundColor: error ? Palette.danger : Palette.success,
      ),
    );
  }

  Future<void> _openVideoForBooking(WeekBooking booking) async {
    // 이름이 보이는 칸(=대기 아님)이면 화상으로 연결한다.
    if (booking.isPending) {
      _toast(tr(context, '대기 중인 예약입니다. 아래에서 먼저 확정해 주세요.'), error: true);
      return;
    }
    if (booking.status == 'rejected') {
      _toast(tr(context, '취소된 예약입니다.'), error: true);
      return;
    }
    if (_isBookingSettled(booking)) {
      await _openPastBookingActions(booking);
      return;
    }
    if (booking.courseId.trim().isEmpty || booking.id.trim().isEmpty) {
      _toast(tr(context, '화상수업 정보를 찾을 수 없습니다.'), error: true);
      return;
    }

    // 팝업 차단을 피하려고 미리 읽어 둔 링크를 클릭 직후 바로 연다.
    final url = await GoogleMeet.openForTeacher(
      _meetTeacherFor(booking, isOwner: _isOwner, uid: _teacherUid),
    );
    if (!mounted) return;
    if (url == null) {
      _toast(GoogleMeet.missingMessage, error: true);
      return;
    }
    _toast(tf(context, '{p0} 화상수업을 엽니다.', {'p0': booking.memberName.isEmpty ? tr(context, '수강생'): booking.memberName}));

    final sessionId = booking.sessionId.trim().isNotEmpty
        ? booking.sessionId.trim()
        : EnrollmentService.sessionDocIdForBooking(booking.id);
    final profile = await AuthService.currentStaffProfile();
    final hostName = (profile?['name'] ?? '').toString().trim();
    final error = await EnrollmentService.setSessionLive(
      sessionId: sessionId,
      isLive: true,
      hostName: hostName,
      courseId: booking.courseId,
      bookingId: booking.id,
      userId: booking.userId,
      teacherId: booking.teacherId.isNotEmpty
          ? booking.teacherId
          : booking.nativeTeacherUid,
      meetingUrl: url,
      memberName: booking.memberName,
      weekNumber: booking.weekNumber,
    );
    if (error != null && mounted) _toast(error, error: true);
  }

  String _meetTeacherFor(
    WeekBooking booking, {
    required bool isOwner,
    required String uid,
  }) {
    final allBookings = widget.schoolOverview ||
        (widget.showAllBookings && widget.teacherUid.isEmpty);
    return GoogleMeet.teacherForBooking(
      booking,
      staffUid: isOwner ? (AuthService.currentUser?.uid ?? uid) : uid,
      isOwner: isOwner,
      viewingUid: allBookings ? '' : uid,
    );
  }

  Future<void> _openPastBookingActions(WeekBooking booking) async {
    final cancelled =
        booking.isCancelled || booking.status == 'rejected';
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
            cancelled
                ? tr(context, '취소된 수업')
                : (_isLessonComplete(booking)
                    ? tr(context, '완료된 수업')
                    : tr(context, '지난 수업')),
            style: TextStyle(fontFamily: "Jalnan")),
        content: Text(
          [
            if (booking.memberName.isNotEmpty) booking.memberName,
            if (booking.weekNumber > 0) tf(context, '{p0}회차', {'p0': booking.weekNumber}),
            '${EnrollmentService.formatBookingDate(booking.date)} ${EnrollmentService.formatBookingTime(booking.time)}',
          ].join(' · '),
          style: TextStyle(fontFamily: "NotoSansKR", height: 1.5),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr(context, '닫기'))),
          if (!cancelled)
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, 'feedback'),
              child: Text(tr(context, '피드백')),
            ),
        ],
      ),
    );
    if (action != 'feedback' || !mounted) return;
    final profile = await AuthService.currentStaffProfile();
    final teacherName = (profile?['name'] ?? '').toString().trim();
    final existing = await LessonFeedbackService.listForTeacher(_teacherUid);
    final saved = await LessonFeedbackService.showEditor(
      context: context,
      booking: booking,
      existing: LessonFeedbackService.forBooking(existing, booking.id),
      canWrite: true,
      teacherId: _teacherUid,
      teacherName: teacherName.isNotEmpty ? teacherName : tr(context, '강사'),
    );
    if (saved) _toast(tr(context, '피드백을 저장했습니다.'));
  }

  Future<void> _onCellTap(DateTime date, String time) async {
    if (_saving) return;
    final existing = _bookingAt(date, time);
    if (existing != null) {
      if (_isOwner && (existing.isPending || existing.isConfirmed)) {
        await _promptOwnerBookingActions(existing);
        return;
      }
      if (existing.isConfirmed && !_board.isOnDeck(existing)) {
        _toast(tr(context, '이전 회차가 끝나면 이 수업이 열립니다.'), error: true);
        return;
      }
      await _openVideoForBooking(existing);
      return;
    }
    if (_availability.isOccupied(date, time)) {
      _toast(tr(context, '이미 예약이 있는 시간은 닫을 수 없습니다. 예약을 먼저 처리하세요.'), error: true);
      return;
    }
    final remaining =
        EnrollmentService.remainingTimeSlots(date).contains(time);
    if (!remaining && !_availability.isClosed(date, time)) {
      return;
    }

    final routine = _availability.isRoutine(date, time);
    final exception = _availability.isException(date, time);
    final oneOff = _availability.isOneOffClosed(date, time);
    final existingNote = _availability.noteFor(date, time);
    final timeLabel = EnrollmentService.formatBookingTime(time);
    final dateLabel = EnrollmentService.formatBookingDate(date);
    final weekday = _availability.weekdayLabel(date);
    final noteController = TextEditingController(text: existingNote);

    final action = await showDialog<_SlotAction>(
      context: context,
      builder: (dialogContext) {
        Widget option(_SlotAction value, IconData icon, String title,
            String subtitle,
            {Color? iconColor}) {
          return ListTile(
            leading: Icon(icon, color: iconColor ?? Palette.darkTeal),
            title: Text(title, style: TextStyle(fontFamily: "NotoSansKR")),
            subtitle: Text(subtitle,
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey600)),
            onTap: () => Navigator.pop(dialogContext, value),
          );
        }

        final options = <Widget>[];
        if (routine && !exception) {
          options.addAll([
            option(
              _SlotAction.openThisDay,
              Icons.lock_open,
              tr(context, '이번만 열기'),
              tf(context, '루틴은 유지하고 {p0}만 다시 엽니다.', {'p0': dateLabel}),
            ),
            option(
              _SlotAction.unpinRoutine,
              Icons.push_pin_outlined,
              tr(context, '루틴 해제'),
              tf(context, '매주 {p0}요일 {p1}을 다시 엽니다.', {'p0': weekday, 'p1': timeLabel}),
            ),
          ]);
        } else if (exception) {
          options.addAll([
            option(
              _SlotAction.closeThisWeek,
              Icons.event_busy,
              tr(context, '이번 주도 닫기'),
              tf(context, '루틴대로 {p0} {p1}을 다시 닫습니다.', {'p0': dateLabel, 'p1': timeLabel}),
            ),
            option(
              _SlotAction.unpinRoutine,
              Icons.push_pin_outlined,
              tr(context, '루틴 해제'),
              tf(context, '매주 {p0}요일 {p1} 닫기를 해제합니다.', {'p0': weekday, 'p1': timeLabel}),
            ),
          ]);
        } else if (oneOff) {
          options.addAll([
            option(
              _SlotAction.openOnce,
              Icons.lock_open,
              tr(context, '다시 열기'),
              tf(context, '{p0} {p1}만 다시 엽니다.', {'p0': dateLabel, 'p1': timeLabel}),
            ),
            option(
              _SlotAction.pinRoutine,
              Icons.push_pin,
              tr(context, '매주 이 시간 닫기로 고정'),
              tf(context, '매주 {p0}요일 {p1}을 닫아 둡니다.', {'p0': weekday, 'p1': timeLabel}),
            ),
          ]);
        } else {
          options.addAll([
            option(
              _SlotAction.closeOnce,
              Icons.event_busy,
              tr(context, '이번만 닫기'),
              tf(context, '{p0} {p1}만 닫습니다.', {'p0': dateLabel, 'p1': timeLabel}),
            ),
            option(
              _SlotAction.pinRoutine,
              Icons.push_pin,
              tr(context, '매주 이 시간 닫기 (루틴 고정)'),
              tf(context, '매주 {p0}요일 {p1}을 닫아 둡니다. 언제든 해제할 수 있습니다.', {'p0': weekday, 'p1': timeLabel}),
            ),
          ]);
        }
        options.add(option(
          _SlotAction.savePersonal,
          Icons.circle,
          existingNote.isEmpty ? tr(context, '개인 일정으로 닫기'): tr(context, '개인 일정 저장'),
          tr(context, '아래 사유를 빨간 점으로 표시하고 이 시간을 닫습니다.'),
          iconColor: Palette.danger,
        ));

        return AlertDialog(
          backgroundColor: Palette.white,
          surfaceTintColor: Palette.white,
          title: Text('$dateLabel $timeLabel',
              style: TextStyle(fontFamily: "Jalnan", fontSize: 16)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, '수업은 20분입니다. 닫거나, 매주 같은 시간을 고정하거나, 사유를 적어 개인 일정을 표시할 수 있습니다.'),
                  style: TextStyle(
                      fontFamily: "NotoSansKR",
                      fontSize: 13,
                      color: Palette.grey600),
                ),
                SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: tr(context, '개인 일정 사유'),
                    hintText: tr(context, '예: 병원, 출장'),
                    helperText: tr(context, '사유를 적으면 빨간 점으로 표시됩니다.'),
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                  ),
                ),
                SizedBox(height: 8),
                ...options,
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr(context, '취소'),
                  style: TextStyle(
                      fontFamily: "NotoSansKR", color: Palette.grey600)),
            ),
          ],
        );
      },
    );
    final note = noteController.text.trim();
    noteController.dispose();
    if (action == null || !mounted) return;
    await _applySlotAction(action, date, time, note: note);
  }

  Future<void> _applySlotAction(
      _SlotAction action, DateTime date, String time,
      {String note = ''}) async {
    setState(() => _saving = true);
    String? error;
    switch (action) {
      case _SlotAction.savePersonal:
        if (note.isEmpty) {
          setState(() => _saving = false);
          _toast(tr(context, '개인 일정 사유를 입력해 주세요.'), error: true);
          return;
        }
        error = await TeacherScheduleService.setClosed(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          closed: true,
          note: note,
        );
        break;
      case _SlotAction.closeOnce:
        error = await TeacherScheduleService.setClosed(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          closed: true,
          note: note,
        );
        break;
      case _SlotAction.openOnce:
        error = await TeacherScheduleService.setClosed(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          closed: false,
        );
        break;
      case _SlotAction.pinRoutine:
        error = await TeacherScheduleService.setRoutineClosed(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          closed: true,
        );
        break;
      case _SlotAction.unpinRoutine:
        error = await TeacherScheduleService.setRoutineClosed(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          closed: false,
        );
        if (error == null) {
          error = await TeacherScheduleService.setClosed(
            teacherUid: _teacherUid,
            date: date,
            time: time,
            closed: false,
          );
        }
        if (error == null) {
          error = await TeacherScheduleService.setOpenException(
            teacherUid: _teacherUid,
            date: date,
            time: time,
            openThisDay: false,
          );
        }
        break;
      case _SlotAction.openThisDay:
        error = await TeacherScheduleService.setOpenException(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          openThisDay: true,
        );
        break;
      case _SlotAction.closeThisWeek:
        error = await TeacherScheduleService.setOpenException(
          teacherUid: _teacherUid,
          date: date,
          time: time,
          openThisDay: false,
        );
        break;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    await _refresh();
  }

  Future<void> _confirm(WeekBooking booking) async {
    final error = await EnrollmentService.confirmWeekBooking(booking.id);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(
      context,
      booking.isPendingStudentTimeChange
          ? '시간 변경을 확정했습니다. 원래 수업이 요청한 시간으로 옮겨졌습니다.'
          : '예약을 확인했습니다. 화상수업 회차가 자동 생성되었고 수강생에게 확정 알림을 보냅니다.',
    ));
    await _refresh();
  }

  Future<void> _reject(WeekBooking booking) async {
    final error = await EnrollmentService.rejectWeekBooking(booking.id);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(
      context,
      booking.isPendingStudentTimeChange
          ? '시간 변경 요청을 거절했습니다. 원래 수업 시간은 그대로입니다.'
          : '예약을 거절했습니다. 해당 시간은 다시 열리고 수강생에게 알림을 보냅니다.',
    ));
    await _refresh();
  }

  Future<void> _editStaffPhone() async {
    final controller =
        TextEditingController(text: PhoneUtil.display(_staffPhone));
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.white,
        surfaceTintColor: Palette.white,
        title: Text(tr(context, '강사 휴대폰 번호'), style: TextStyle(fontFamily: "Jalnan")),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: '010-0000-0000',
            helperText: tr(context, '수강생이 수업을 신청하면 이 번호로 알림 문자를 보냅니다.'),
            helperMaxLines: 2,
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(context, '닫기')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(context, '저장')),
          ),
        ],
      ),
    );
    final phone = controller.text;
    controller.dispose();
    if (saved != true) return;
    final error = await AuthService.updateOwnStaffPhone(phone);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, '연락처를 저장했습니다.'));
    await _refresh();
  }

  List<Widget> _staffAlerts() {
    final hasPhone = PhoneUtil.isValid(_staffPhone);
    return [
      Container(
        width: double.maxFinite,
        padding: EdgeInsets.all(14),
        margin: EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: hasPhone ? Palette.grey50 : const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: hasPhone ? Palette.grey200 : const Color(0xFFFDBA74)),
        ),
        child: Row(
          children: [
            Icon(Icons.smartphone,
                color: hasPhone ? Palette.grey600 : Palette.warning, size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                hasPhone
                    ? tf(context, '예약 알림 수신 번호 {p0}', {'p0': PhoneUtil.display(_staffPhone)}): tr(context, '수강생 예약 알림을 받으려면 휴대폰 번호를 등록해 주세요.'),
                style: TextStyle(fontFamily: "NotoSansKR", fontSize: 13),
              ),
            ),
            TextButton(
              onPressed: _editStaffPhone,
              child: Text(hasPhone ? tr(context, '변경'): tr(context, '등록'),
                  style: TextStyle(
                      fontFamily: "NotoSansKR", color: Palette.secondaryDark)),
            ),
          ],
        ),
      ),
      ..._notifications.take(5).map((item) => Container(
            width: double.maxFinite,
            margin: EdgeInsets.only(bottom: 10),
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Palette.secondary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border:
                  Border.all(color: Palette.secondary.withValues(alpha: 0.25)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.notifications_active_outlined,
                    color: Palette.secondaryDark, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title,
                          style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontWeight: FontWeight.w700,
                              fontSize: 13)),
                      SizedBox(height: 4),
                      Text(item.body,
                          style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontSize: 13,
                              height: 1.45)),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await NotificationService.markRead(item.id);
                    if (!mounted) return;
                    setState(() {
                      _notifications = _notifications
                          .where((n) => n.id != item.id)
                          .toList();
                    });
                  },
                  child: Text(tr(context, '확인'),
                      style: TextStyle(
                          fontFamily: "NotoSansKR",
                          color: Palette.secondaryDark)),
                ),
              ],
            ),
          )),
    ];
  }

  static const double _timeColWidth = 62;
  static const double _dayHeaderHeight = 32;

  bool get _zoneActive =>
      !widget.schoolOverview && _zoneId != ScheduleZone.koreaId;

  ScheduleZone get _zone => ScheduleZone.byId(_zoneId);

  double get _timeColWidthNow {
    if (widget.schoolOverview) return _timeColWidth;
    return _zoneActive ? 108 : 76;
  }

  double get _rowPitchNow =>
      AdminTeacherScheduleTab.timeRowHeight(otherZone: _zoneActive);

  double get _cellHeightNow =>
      AdminTeacherScheduleTab.slotHeight(otherZone: _zoneActive);

  List<DateTime> get _days =>
      List.generate(7, (i) => _weekStart.add(Duration(days: i)));

  bool _dayHasClass(DateTime day) {
    final date = EnrollmentService.dateOnly(day);
    final prefix = '${TeacherScheduleService.dateKey(date)}_';
    for (final key in _availability.occupiedKeys) {
      if (key.startsWith(prefix)) return true;
    }
    for (final booking in _bookings) {
      if (!_belongsOnMyCalendar(booking)) continue;
      if (booking.isCancelled || booking.status == 'rejected' || booking.isAppliedChangeRequest) continue;
      if (EnrollmentService.dateOnly(booking.date) == date) return true;
    }
    return false;
  }

  Set<String> _classTimesOn(DateTime day) {
    final date = EnrollmentService.dateOnly(day);
    final prefix = '${TeacherScheduleService.dateKey(date)}_';
    final times = <String>{};
    for (final key in _availability.occupiedKeys) {
      if (!key.startsWith(prefix)) continue;
      final time = key.substring(prefix.length);
      if (time.contains(':')) times.add(time);
    }
    for (final booking in _bookings) {
      if (!_belongsOnMyCalendar(booking)) continue;
      if (booking.isCancelled || booking.status == 'rejected' || booking.isAppliedChangeRequest) continue;
      if (EnrollmentService.dateOnly(booking.date) != date) continue;
      if (booking.time.trim().isNotEmpty) times.add(booking.time.trim());
    }
    return times;
  }

  List<DateTime> get _visibleDays {
    if (widget.schoolOverview || !_bands.active) return _days;
    final days = _days
        .where((day) =>
            _bands.days.contains(day.weekday) || _dayHasClass(day))
        .toList();
    return days.isEmpty ? _days : days;
  }

  List<String> get _visibleSlots {
    final extra = <String>{};
    for (final day in _days) {
      if (!_visibleDays.any((item) =>
          EnrollmentService.dateOnly(item) ==
          EnrollmentService.dateOnly(day))) {
        continue;
      }
      extra.addAll(_classTimesOn(day));
    }
    if (widget.schoolOverview || !_bands.active) {
      final all = {...EnrollmentService.bookingTimeSlots, ...extra}.toList()
        ..sort();
      return all;
    }
    final slots = EnrollmentService.bookingTimeSlots
        .where((time) =>
            _bands.periods.contains(TeacherClassBands.periodOf(time)) ||
            extra.contains(time))
        .toList();
    return slots;
  }

  String _historyLabel(WeekBooking booking) {
    final cancelled =
        booking.isCancelled || booking.status == 'rejected';
    final status = cancelled
        ? tr(context, '취소')
        : (_isLessonComplete(booking)
            ? tr(context, '완료')
            : tr(context, '진행'));
    final raw = booking.memberName.trim().isNotEmpty
        ? booking.memberName.trim()
        : booking.email.trim();
    final name = raw.isEmpty
        ? status
        : WeekBooking.scheduleStudentName(raw);
    if (raw.isEmpty) return status;
    if (booking.weekNumber <= 0) return '$name\n$status';
    return tf(context, '{p0}\n{p1}회·{p2}', {'p0': name, 'p1': booking.weekNumber, 'p2': status});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.standalone) {
      return ListView(
        physics: _selecting
            ? const NeverScrollableScrollPhysics()
            : const ClampingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(8, 2, 8, 8),
        children: [
          _scheduleViewToggle(compact: true),
          SizedBox(height: 4),
          if (_monthCalendarView) ...[
            _monthBar(compact: true),
            SizedBox(height: 6),
            _monthCalendarGrid(compact: true),
          ] else ...[
            _weekBar(compact: true),
            _monthSummary(compact: true),
            SizedBox(height: 6),
            _bandPicker(compact: true),
            _zonePicker(compact: true),
            SizedBox(height: 6),
            _grid(),
          ],
        ],
      );
    }

    return ListView(
      physics: _selecting
          ? const NeverScrollableScrollPhysics()
          : const ClampingScrollPhysics(),
      padding: EdgeInsets.all(20),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      widget.schoolOverview
                          ? tr(context, '전체 스케줄'): (widget.teacherUid.isEmpty ? tr(context, '내 스케줄'): tr(context, '스케줄 · 예약')),
                      style: TextStyle(fontFamily: "Jalnan", fontSize: 18)),
                  SizedBox(height: 8),
                  Text(
                    widget.schoolOverview
                        ? tr(context, '학원 전체 예약을 같은 시간표로 봅니다. 숫자는 그 시간 건수이고, 색은 상태입니다. 숫자를 누르면 해당 수강생이 나옵니다.'): widget.showAllBookings
                            ? tr(context, '화상수업은 20분입니다. 7:30 AM–11:00 PM 칸을 눌러 이번만 닫거나 매주 같은 시간을 루틴으로 고정하세요.\n학원 전체 예약이 칸과 아래 목록에 함께 보입니다. 담당이 비어 있으면 컨펌 시 내 스케줄로 연결됩니다.'): tr(context, '화상수업은 20분입니다. 칸을 누르거나 드래그해서 여러 시간을 한꺼번에 닫을 수 있습니다.\n고정한 루틴은 언제든 해제할 수 있고, 수강생은 열린 시간만 예약합니다.'),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 13,
                        color: Palette.grey600),
                  ),
                ],
              ),
            ),
            SizedBox(width: 12),
            if (!widget.schoolOverview)
              OutlinedButton.icon(
                onPressed: () => AdminTeacherSchedulePage.openNewScreen(
                  context,
                  showAllBookings: widget.showAllBookings,
                  teacherUid: widget.teacherUid,
                ),
                icon: Icon(Icons.open_in_new, size: 18),
                label: Text(tr(context, '새 화면으로 열기'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
              ),
          ],
        ),
        SizedBox(height: 16),
        if (!widget.schoolOverview && widget.teacherUid.isEmpty)
          ..._staffAlerts(),
        if (widget.schoolOverview) _overviewWeekSummary() else _monthSummary(),
        SizedBox(height: 12),
        _scheduleViewToggle(),
        SizedBox(height: 8),
        if (_monthCalendarView) ...[
          _monthBar(),
          SizedBox(height: 8),
          Text(
            tr(context, '예약·닫힌 날만 간단히 보여 줍니다. 칸을 누르면 그 주 시간표로 이동합니다.'),
            style: TextStyle(
                fontFamily: "NotoSansKR", fontSize: 12, color: Palette.grey600),
          ),
          SizedBox(height: 10),
          _monthCalendarGrid(),
        ] else ...[
          _weekBar(),
          SizedBox(height: 8),
          _legendRow(),
          SizedBox(height: 16),
          _bandPicker(),
          _zonePicker(),
          SizedBox(height: 12),
          _grid(),
        ],
        if (!widget.schoolOverview) ...[
        SizedBox(height: 28),
        Text(tr(context, '수업 예약'),
            style: TextStyle(fontFamily: "Jalnan", fontSize: 16)),
        SizedBox(height: 8),
        Text(
          widget.showAllBookings
              ? tr(context, '회원이 신청한 회차 수업입니다. 날짜·시간을 확인하고 컨펌하세요.')
              : tr(
                  context,
                  widget.teacherUid.isEmpty
                      ? '내 담당 수강생과, 다른 강사 담당이지만 내 시간에 신청한 타 수강생 예약이 함께 보입니다. 타 수강생은 보라색입니다.'
                      : '담당 수강생과, 다른 강사 담당이지만 이 강사 시간에 신청한 타 수강생 예약이 함께 보입니다. 타 수강생은 보라색입니다.',
                ),
          style: TextStyle(
              fontFamily: "NotoSansKR", fontSize: 13, color: Palette.grey600),
        ),
        SizedBox(height: 4),
        Text(
          tr(context, '가까운 수업만 보여 줍니다. 미리 잡힌 주니어 수업은 직전 회차가 끝난 뒤에 다음 회차가 열리고, 완료된 수업은 아래에 모입니다.'),
          style: TextStyle(
              fontFamily: "NotoSansKR", fontSize: 13, color: Palette.grey600),
        ),
        SizedBox(height: 12),
        _bookingList(),
        ],
      ],
    );
  }

  TeacherPayroll get _payroll {
    final now = DateTime.now();
    return TeacherPayroll.forTeacher(
      bookings: _bookings,
      ratings: _ratings,
      teacherUid: _teacherUid,
      year: now.year,
      month: now.month,
      fees: _fees,
      settlements: _settlements,
    );
  }

  Widget _monthSummary({bool compact = false}) {
    return TeacherMonthLessonSummary(
      payroll: _payroll,
      compact: compact,
      loading: _loading,
    );
  }

  DateTime get _thisWeekStart =>
      EnrollmentService.weekStart(DateTime.now());

  int get _weekOffsetFromToday {
    final diff = EnrollmentService.dateOnly(_weekStart)
        .difference(EnrollmentService.dateOnly(_thisWeekStart))
        .inDays;
    return (diff / 7).round();
  }

  String get _weekRelativeLabel {
    final offset = _weekOffsetFromToday;
    if (offset == 0) return tr(context, '이번 주');
    if (offset == 1) return tr(context, '다음 주');
    if (offset == -1) return tr(context, '지난 주');
    if (offset > 1) return tf(context, '{p0}주 후', {'p0': offset});
    return tf(context, '{p0}주 전', {'p0': -offset});
  }

  void _shiftWeek(int weeks) {
    setState(() {
      _weekStart = EnrollmentService.weekStart(
        _weekStart.add(Duration(days: 7 * weeks)),
      );
    });
  }

  void _goToThisWeek() {
    setState(() {
      _weekStart = _thisWeekStart;
    });
  }

  Future<void> _pickWeek() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _weekStart,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      helpText: tr(context, '볼 주를 고르세요'),
      cancelText: tr(context, '취소'),
      confirmText: tr(context, '이동'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _weekStart = EnrollmentService.weekStart(picked);
      _monthCursor = DateTime(picked.year, picked.month);
    });
  }

  void _setMonthCalendarView(bool enabled) {
    setState(() {
      _monthCalendarView = enabled;
      if (enabled) {
        _monthCursor = DateTime(_weekStart.year, _weekStart.month);
      } else {
        _weekStart = EnrollmentService.weekStart(
          DateTime(_monthCursor.year, _monthCursor.month, 1),
        );
      }
    });
  }

  void _shiftMonth(int months) {
    setState(() {
      _monthCursor = DateTime(_monthCursor.year, _monthCursor.month + months);
    });
  }

  void _goToThisMonth() {
    final now = DateTime.now();
    setState(() {
      _monthCursor = DateTime(now.year, now.month);
    });
  }

  Future<void> _pickMonth() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_monthCursor.year, _monthCursor.month, 1),
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      helpText: tr(context, '볼 달을 고르세요'),
      cancelText: tr(context, '취소'),
      confirmText: tr(context, '이동'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _monthCursor = DateTime(picked.year, picked.month);
    });
  }

  List<WeekBooking> _bookingsOnDay(DateTime day) {
    final date = EnrollmentService.dateOnly(day);
    final list = <WeekBooking>[];
    for (final booking in _bookings) {
      if (!_belongsOnMyCalendar(booking)) continue;
      if (booking.isCancelled || booking.status == 'rejected' || booking.isAppliedChangeRequest) continue;
      if (EnrollmentService.dateOnly(booking.date) != date) continue;
      list.add(booking);
    }
    list.sort((a, b) => a.time.compareTo(b.time));
    return list;
  }

  bool _dayHasClosed(DateTime day) {
    for (final time in EnrollmentService.bookingTimeSlots) {
      if (_availability.isClosed(day, time) &&
          !_availability.isOccupied(day, time) &&
          _bookingAt(day, time) == null) {
        return true;
      }
    }
    return false;
  }

  Widget _scheduleViewToggle({bool compact = false}) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChoiceChip(
            label: Text(
              tr(context, '주간'),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: compact ? 12 : 13,
              ),
            ),
            selected: !_monthCalendarView,
            onSelected: (selected) {
              if (selected) _setMonthCalendarView(false);
            },
          ),
          ChoiceChip(
            label: Text(
              tr(context, '한달 보기'),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: compact ? 12 : 13,
              ),
            ),
            selected: _monthCalendarView,
            onSelected: (selected) {
              if (selected) _setMonthCalendarView(true);
            },
          ),
        ],
      ),
    );
  }

  Widget _monthBar({bool compact = false}) {
    final density = compact ? VisualDensity.compact : null;
    final now = DateTime.now();
    final isThisMonth =
        _monthCursor.year == now.year && _monthCursor.month == now.month;
    final label = tf(context, '{p0}년 {p1}월', {
      'p0': _monthCursor.year,
      'p1': _monthCursor.month,
    });
    return Row(
      children: [
        IconButton(
          tooltip: tr(context, '이전 달'),
          visualDensity: density,
          onPressed: () => _shiftMonth(-1),
          icon: Icon(Icons.chevron_left),
        ),
        Expanded(
          child: InkWell(
            onTap: _pickMonth,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: compact ? 4 : 6),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: compact ? 13 : 15,
                  fontWeight: FontWeight.w800,
                  color: Palette.darkTeal,
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: tr(context, '다음 달'),
          visualDensity: density,
          onPressed: () => _shiftMonth(1),
          icon: Icon(Icons.chevron_right),
        ),
        if (!isThisMonth)
          TextButton(
            onPressed: _goToThisMonth,
            child: Text(
              tr(context, '이번 달로'),
              style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _monthCalendarGrid({bool compact = false}) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final first = DateTime(_monthCursor.year, _monthCursor.month, 1);
    final daysInMonth =
        DateTime(_monthCursor.year, _monthCursor.month + 1, 0).day;
    final leading = first.weekday - 1; // Mon=0
    final totalCells = leading + daysInMonth;
    final rows = ((totalCells + 6) / 7).floor();
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    final cellMinH = compact ? 54.0 : 72.0;

    return Column(
      children: [
        Row(
          children: [
            for (final name in names)
              Expanded(
                child: Text(
                  tr(context, name),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Palette.grey600,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 6),
        for (var row = 0; row < rows; row++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: _monthDayCell(
                    index: row * 7 + col,
                    leading: leading,
                    daysInMonth: daysInMonth,
                    minHeight: cellMinH,
                    compact: compact,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _monthDayCell({
    required int index,
    required int leading,
    required int daysInMonth,
    required double minHeight,
    required bool compact,
  }) {
    final dayNum = index - leading + 1;
    if (dayNum < 1 || dayNum > daysInMonth) {
      return SizedBox(height: minHeight);
    }
    final day = DateTime(_monthCursor.year, _monthCursor.month, dayNum);
    final today = EnrollmentService.dateOnly(DateTime.now());
    final date = EnrollmentService.dateOnly(day);
    final bookings = _bookingsOnDay(day);
    final closed = !widget.schoolOverview && _dayHasClosed(day);
    final inBand = !_bands.active || _bands.days.contains(day.weekday);
    final isToday = date == today;

    Color border = Palette.grey200;
    Color fill = Palette.white;
    if (!inBand && bookings.isEmpty && !closed) {
      fill = Palette.grey100;
    }
    if (closed && bookings.isEmpty) {
      fill = Palette.grey200;
      border = Palette.grey400;
    }
    if (bookings.isNotEmpty) {
      fill = Palette.primary.withValues(alpha: 0.08);
      border = Palette.primary.withValues(alpha: 0.45);
    }
    if (isToday) {
      border = Palette.darkTeal;
    }

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: border, width: isToday ? 1.4 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () {
            setState(() {
              _weekStart = EnrollmentService.weekStart(day);
              _monthCalendarView = false;
            });
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  compact ? 4 : 6, 4, compact ? 4 : 6, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$dayNum',
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: compact ? 11 : 12,
                      fontWeight: FontWeight.w800,
                      color: isToday ? Palette.darkTeal : Palette.grey800,
                    ),
                  ),
                  if (bookings.isEmpty && closed)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        tr(context, '닫힘'),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 9,
                          color: Palette.grey600,
                        ),
                      ),
                    ),
                  for (final booking in bookings.take(compact ? 2 : 3))
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Tooltip(
                        message:
                            '${EnrollmentService.formatBookingTime(booking.time)} ${booking.memberName.trim().isNotEmpty ? booking.memberName.trim() : _monthBookingName(booking)}',
                        waitDuration: const Duration(milliseconds: 250),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final line in [
                                EnrollmentService.formatBookingTime(
                                    booking.time),
                                _monthBookingName(booking),
                              ])
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    line,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontFamily: 'NotoSansKR',
                                      fontSize: compact ? 9 : 11,
                                      fontWeight: FontWeight.w600,
                                      color: booking.isPending
                                          ? Palette.warning
                                          : Palette.primaryDark,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (bookings.length > (compact ? 2 : 3))
                    Text(
                      '+${bookings.length - (compact ? 2 : 3)}',
                      style: TextStyle(
                        fontFamily: 'NotoSansKR',
                        fontSize: 9,
                        color: Palette.grey600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _monthBookingName(WeekBooking booking) {
    final raw = booking.memberName.trim().isNotEmpty
        ? booking.memberName.trim()
        : (booking.isPending ? tr(context, '대기') : tr(context, '확정'));
    return WeekBooking.scheduleStudentName(raw);
  }

  Widget _weekBar({bool compact = false}) {
    final density = compact ? VisualDensity.compact : null;
    final range =
        '${EnrollmentService.formatBookingDate(_weekStart)} ~ ${EnrollmentService.formatBookingDate(_days.last)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: tr(context, '이전 주'),
              visualDensity: density,
              onPressed: () => _shiftWeek(-1),
              icon: Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: tr(context, '4주 전'),
              visualDensity: density,
              onPressed: () => _shiftWeek(-4),
              icon: Icon(Icons.keyboard_double_arrow_left),
            ),
            Expanded(
              child: InkWell(
                onTap: _pickWeek,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: compact ? 4 : 6),
                  child: Column(
                    children: [
                      Text(
                        _weekRelativeLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: compact ? 12 : 13,
                          fontWeight: FontWeight.w800,
                          color: Palette.darkTeal,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        range,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: compact ? 11 : 12,
                          color: Palette.grey700,
                        ),
                      ),
                      Text(
                        tr(context, '날짜를 눌러 다른 주로 이동'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 10,
                          color: Palette.grey500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: tr(context, '4주 후'),
              visualDensity: density,
              onPressed: () => _shiftWeek(4),
              icon: Icon(Icons.keyboard_double_arrow_right),
            ),
            IconButton(
              tooltip: tr(context, '다음 주'),
              visualDensity: density,
              onPressed: () => _shiftWeek(1),
              icon: Icon(Icons.chevron_right),
            ),
          ],
        ),
        SizedBox(height: compact ? 2 : 4),
        Row(
          children: [
            if (_weekOffsetFromToday != 0)
              TextButton(
                onPressed: _goToThisWeek,
                child: Text(
                  tr(context, '이번 주로'),
                  style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12),
                ),
              ),
            Spacer(),
            if (compact) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: Palette.danger,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 4),
              Text(tr(context, '개인'),
                  style: TextStyle(
                      fontFamily: "NotoSansKR",
                      fontSize: 11,
                      color: Palette.grey600)),
              const NotificationBellButton(),
              IconButton(
                tooltip: tr(context, '새로고침'),
                visualDensity: VisualDensity.compact,
                onPressed: _loading ? null : _refresh,
                icon: Icon(Icons.refresh, size: 18),
              ),
            ] else
              OutlinedButton.icon(
                onPressed: _loading ? null : _refresh,
                icon: Icon(Icons.refresh, size: 18),
                label: Text(tr(context, '새로고침'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
              ),
          ],
        ),
      ],
    );
  }

  Widget _legendRow() {
    if (widget.schoolOverview) {
      return Wrap(
        spacing: 12,
        runSpacing: 6,
        children: [
          _legend(Palette.warning.withValues(alpha: 0.16), Palette.warning,
              tr(context, '예약')),
          _legend(Palette.primary.withValues(alpha: 0.12), Palette.primary,
              tr(context, '확정')),
          _legend(Palette.success.withValues(alpha: 0.14), Palette.success,
              tr(context, '완료')),
          _legend(Palette.grey200, Palette.grey400, tr(context, '취소')),
        ],
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        _legend(Palette.white, Palette.grey300, tr(context, '열림')),
        _legend(Palette.grey200, Palette.grey400, tr(context, '이번만 닫힘')),
        _legend(Palette.grey200, Palette.navy, tr(context, '매주 닫힘')),
        _legend(Palette.white, Palette.darkTeal, tr(context, '이번만 열림')),
        _legend(Palette.warning.withValues(alpha: 0.16), Palette.warning,
            tr(context, '예약 대기')),
        _legend(Palette.primary.withValues(alpha: 0.12), Palette.primary,
            tr(context, widget.teacherUid.isEmpty ? '내 수강생 확정' : '담당 수강생 확정')),
        _legend(const Color(0xFFFFF1E6), const Color(0xFFEA7A1A),
            tr(context, '주니어 30분')),
        _legend(Palette.accent.withValues(alpha: 0.16), Palette.accent,
            tr(context, '타 수강생')),
        _legend(Palette.grey200, Palette.grey400, tr(context, '완료 · 취소')),
        _legend(Palette.grey100, Palette.grey300, tr(context, '지난 시간')),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: Palette.danger,
                shape: BoxShape.circle,
              ),
            ),
            SizedBox(width: 6),
            Text(tr(context, '개인 일정'),
                style: TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
          ],
        ),
      ],
    );
  }

  Future<void> _setBands(TeacherClassBands next) async {
    if (_teacherUid.isEmpty || _savingBands) return;
    final previous = _bands;
    setState(() {
      _bands = next;
      _savingBands = true;
    });
    final error = await TeacherScheduleService.saveClassBands(
      teacherUid: _teacherUid,
      bands: next,
    );
    if (!mounted) return;
    setState(() => _savingBands = false);
    if (error != null) {
      setState(() => _bands = previous);
      _toast(error);
    }
  }

  Widget _bandPicker({bool compact = false}) {
    if (widget.schoolOverview) return const SizedBox.shrink();
    final dayNames = [tr(context, '월'), tr(context, '화'), tr(context, '수'), tr(context, '목'), tr(context, '금'), tr(context, '토'), tr(context, '일')];
    final preview = _bands
        .keywordsFor(_availability.routineKeys)
        .map((word) => tr(context, word))
        .join(', ');
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 8 : 12),
      decoration: BoxDecoration(
        color: Palette.grey50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.grey200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, '수업 가능 시간'),
            style: TextStyle(fontFamily: 'Jalnan', fontSize: compact ? 13 : 14),
          ),
          SizedBox(height: 4),
          Text(
            tr(context, '가능 요일과 오전·오후를 고르면 그 칸만 시간표에 나옵니다. 고르지 않으면 모든 시간이 열립니다. 고른 뒤에도 칸을 눌러 개인 일정이나 특정 시간을 막을 수 있습니다.'),
            style: TextStyle(
              fontFamily: 'NotoSansKR',
              fontSize: compact ? 11 : 12,
              height: 1.45,
              color: Palette.grey600,
            ),
          ),
          SizedBox(height: 8),
          Text(tr(context, '가능 요일'),
              style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12)),
          SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < dayNames.length; i++)
                FilterChip(
                  label: Text(dayNames[i],
                      style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12)),
                  selected: _bands.days.contains(i + 1),
                  onSelected: _savingBands
                      ? null
                      : (_) => _setBands(_bands.toggleDay(i + 1)),
                ),
            ],
          ),
          SizedBox(height: 8),
          Text(tr(context, '시간대'),
              style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12)),
          SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              FilterChip(
                label: Text(tr(context, '오전'),
                    style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12)),
                selected: _bands.periods.contains(TeacherClassBands.am),
                onSelected: _savingBands
                    ? null
                    : (_) => _setBands(_bands.togglePeriod(TeacherClassBands.am)),
              ),
              FilterChip(
                label: Text(tr(context, '오후'),
                    style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 12)),
                selected: _bands.periods.contains(TeacherClassBands.pm),
                onSelected: _savingBands
                    ? null
                    : (_) => _setBands(_bands.togglePeriod(TeacherClassBands.pm)),
              ),
            ],
          ),
          if (_bands.days.isNotEmpty && _bands.periods.isEmpty) ...[
            SizedBox(height: 8),
            Text(
              tr(context, '오전 또는 오후를 고르면 그 시간만 시간표에 나옵니다.'),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 12,
                color: Palette.accent,
              ),
            ),
          ],
          if (_bands.periods.isNotEmpty && _bands.days.isEmpty) ...[
            SizedBox(height: 8),
            Text(
              tr(context, '요일을 고르면 그 요일만 시간표에 나옵니다.'),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 12,
                color: Palette.accent,
              ),
            ),
          ],
          if (preview.isNotEmpty) ...[
            SizedBox(height: 8),
            Text(
              'Class Time : $preview',
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Palette.darkTeal,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _zonePicker({bool compact = false}) {
    if (widget.schoolOverview) return const SizedBox.shrink();
    final zone = _zone;
    return Padding(
      padding: EdgeInsets.only(top: compact ? 6 : 12),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            tr(context, '지역'),
            style: TextStyle(
              fontFamily: 'NotoSansKR',
              fontSize: compact ? 12 : 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(
            width: compact ? 168 : 200,
            child: DropdownButton<String>(
              value: zone.id,
              isExpanded: true,
              isDense: true,
              underline: const SizedBox.shrink(),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: compact ? 12 : 13,
                color: Palette.black,
              ),
              items: [
                for (final item in ScheduleZone.choices)
                  DropdownMenuItem(
                    value: item.id,
                    child: Text(
                      tr(context, item.label),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'NotoSansKR',
                        fontSize: compact ? 12 : 13,
                        color: Palette.black,
                      ),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null || value == _zoneId) return;
                setState(() => _zoneId = value);
              },
            ),
          ),
          if (!zone.isKorea)
            Text(
              tf(context, '색으로 적힌 시각은 {p0} 시간입니다.', {
                'p0': tr(context, zone.label),
              }),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w700,
                color: Palette.primary,
              ),
            ),
        ],
      ),
    );
  }

  /// 한 줄의 한국 시각이 보이는 요일마다 같은 지역 시각이면 그 문장. 아니면 null.
  String? _sharedZoneLine(String time) {
    if (!_zoneActive) return null;
    final days = _visibleDays;
    if (days.isEmpty) return null;
    final labels = <String>{};
    for (final day in days) {
      final line = _zoneLineFor(day, time, withWeekday: false);
      if (line == null) return null;
      labels.add(line);
    }
    if (labels.length != 1) return null;
    return labels.first;
  }

  String? _zoneLineFor(DateTime day, String time, {required bool withWeekday}) {
    final local = _zone.localTime(day, time);
    if (local == null) return null;
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    final clock = EnrollmentService.formatBookingTime(local.hhmm);
    final weekday = tr(context, names[local.weekday - 1]);
    if (local.dayDelta == 0) {
      return withWeekday ? '$weekday $clock' : clock;
    }
    final shift = local.dayDelta < 0 ? tr(context, '전날') : tr(context, '다음날');
    return withWeekday ? '$shift $weekday $clock' : '$shift $clock';
  }

  Widget _grid() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final rowH = widget.schoolOverview ? 36.0 : _rowPitchNow;
    final cellH = rowH - AdminTeacherScheduleTab.slotPadding * 2;
    return Listener(
      onPointerUp: (_) => _finishSelect(),
      onPointerCancel: (_) => _finishSelect(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              SizedBox(
                width: _timeColWidthNow,
                height: _dayHeaderHeight,
                child: widget.schoolOverview
                    ? null
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr(context, '한국시각'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: "Jalnan",
                            fontSize: 9,
                            color: Palette.grey700,
                          ),
                        ),
                      ),
              ),
              ..._visibleSlots.map((t) => _timeLabel(t, height: rowH)),
            ],
          ),
          Expanded(
            child: Column(
              children: [
                Row(
                  children: _visibleDays
                      .map((d) => Expanded(child: _dayHeader(d)))
                      .toList(),
                ),
                ..._visibleSlots.map(
                  (t) => _timeCells(t, height: cellH),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _canToggleSlot(DateTime date, String time) {
    if (widget.schoolOverview) return false;
    if (!_bands.allows(date.weekday, time)) return false;
    if (_isSlotPast(date, time)) return false;
    if (_bookingAt(date, time) != null) return false;
    if (_availability.isOccupied(date, time)) return false;
    return true;
  }

  void _beginSelect(DateTime date, String time) {
    if (_saving || !_canToggleSlot(date, time)) return;
    _selecting = true;
    _selectAnchorDate = EnrollmentService.dateOnly(date);
    _selectAnchorTime = time;
    _applySelectRect(date, time);
  }

  void _hoverSelect(DateTime date, String time) {
    if (!_selecting) return;
    _applySelectRect(date, time);
  }

  void _applySelectRect(DateTime date, String time) {
    final anchorDate = _selectAnchorDate;
    final anchorTime = _selectAnchorTime;
    if (anchorDate == null || anchorTime == null) return;
    final slots = EnrollmentService.bookingTimeSlots;
    final aTime = slots.indexOf(anchorTime);
    final bTime = slots.indexOf(time);
    if (aTime < 0 || bTime < 0) return;
    final startTime = aTime < bTime ? aTime : bTime;
    final endTime = aTime < bTime ? bTime : aTime;
    var startDay = EnrollmentService.dateOnly(anchorDate);
    var endDay = EnrollmentService.dateOnly(date);
    if (endDay.isBefore(startDay)) {
      final swap = startDay;
      startDay = endDay;
      endDay = swap;
    }
    final keys = <String>{};
    for (var day = startDay;
        !day.isAfter(endDay);
        day = day.add(const Duration(days: 1))) {
      for (var i = startTime; i <= endTime; i++) {
        final slotTime = slots[i];
        if (!_bands.allows(day.weekday, slotTime)) continue;
        if (!_canToggleSlot(day, slotTime)) continue;
        keys.add(TeacherScheduleService.slotKey(day, slotTime));
      }
    }
    setState(() {
      _selectedKeys
        ..clear()
        ..addAll(keys);
    });
  }

  Future<void> _finishSelect() async {
    if (!_selecting) return;
    final keys = Set<String>.from(_selectedKeys);
    _selecting = false;
    _selectAnchorDate = null;
    _selectAnchorTime = null;
    if (keys.isEmpty) return;
    if (keys.length == 1) {
      final parsed = _parseSlotKey(keys.first);
      setState(() => _selectedKeys.clear());
      if (parsed != null) await _onCellTap(parsed.date, parsed.time);
      return;
    }
    await _onMultiSelect(keys);
    if (mounted) setState(() => _selectedKeys.clear());
  }

  _PickedSlot? _parseSlotKey(String key) {
    final at = key.lastIndexOf('_');
    if (at <= 0) return null;
    final date = DateTime.tryParse(key.substring(0, at));
    final time = key.substring(at + 1);
    if (date == null || time.isEmpty) return null;
    return _PickedSlot(EnrollmentService.dateOnly(date), time);
  }

  Future<void> _onMultiSelect(Set<String> keys) async {
    final slots = <_PickedSlot>[];
    for (final key in keys) {
      final parsed = _parseSlotKey(key);
      if (parsed != null) slots.add(parsed);
    }
    if (slots.isEmpty) return;
    slots.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      return a.time.compareTo(b.time);
    });

    final noteController = TextEditingController();
    final action = await showDialog<_SlotAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.white,
        surfaceTintColor: Palette.white,
        title: Text(tf(context, '선택한 {p0}칸', {'p0': slots.length}),
            style: TextStyle(fontFamily: "Jalnan", fontSize: 16)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, '드래그한 시간을 한꺼번에 닫거나 다시 열 수 있습니다. 사유를 적으면 빨간 점으로 개인 일정이 표시됩니다.'),
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 13,
                    color: Palette.grey600),
              ),
              SizedBox(height: 12),
              TextField(
                controller: noteController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: tr(context, '개인 일정 사유 (선택)'),
                  hintText: tr(context, '예: 병원, 출장'),
                  border: OutlineInputBorder(),
                ),
              ),
              SizedBox(height: 8),
              ListTile(
                leading: Icon(Icons.event_busy, color: Palette.darkTeal),
                title: Text(tr(context, '이번만 닫기'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
                subtitle: Text(tr(context, '선택한 칸만 이번 주에 닫습니다.'),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 12,
                        color: Palette.grey600)),
                onTap: () =>
                    Navigator.pop(dialogContext, _SlotAction.closeOnce),
              ),
              ListTile(
                leading: Icon(Icons.circle, color: Palette.danger, size: 16),
                title: Text(tr(context, '개인 일정으로 닫기'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
                subtitle: Text(tr(context, '사유를 빨간 점으로 표시하고 선택한 칸을 닫습니다.'),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 12,
                        color: Palette.grey600)),
                onTap: () =>
                    Navigator.pop(dialogContext, _SlotAction.savePersonal),
              ),
              ListTile(
                leading: Icon(Icons.push_pin, color: Palette.darkTeal),
                title: Text(tr(context, '매주 이 시간 닫기'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
                subtitle: Text(tr(context, '각 칸의 요일·시간을 매주 반복해서 닫습니다.'),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 12,
                        color: Palette.grey600)),
                onTap: () =>
                    Navigator.pop(dialogContext, _SlotAction.pinRoutine),
              ),
              ListTile(
                leading: Icon(Icons.lock_open, color: Palette.darkTeal),
                title: Text(tr(context, '다시 열기'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
                subtitle: Text(tr(context, '선택한 칸의 닫기·루틴을 해제합니다.'),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 12,
                        color: Palette.grey600)),
                onTap: () =>
                    Navigator.pop(dialogContext, _SlotAction.openOnce),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr(context, '취소'),
                style: TextStyle(
                    fontFamily: "NotoSansKR", color: Palette.grey600)),
          ),
        ],
      ),
    );
    final note = noteController.text.trim();
    noteController.dispose();
    if (action == null || !mounted) return;
    if (action == _SlotAction.savePersonal && note.isEmpty) {
      _toast(tr(context, '개인 일정 사유를 입력해 주세요.'), error: true);
      return;
    }

    setState(() => _saving = true);
    String? error;
    final dates = slots.map((s) => s.date).toList();
    final times = slots.map((s) => s.time).toList();
    if (action == _SlotAction.pinRoutine) {
      error = await TeacherScheduleService.setRoutineClosedMany(
        teacherUid: _teacherUid,
        dates: dates,
        times: times,
        closed: true,
      );
    } else if (action == _SlotAction.closeOnce ||
        action == _SlotAction.savePersonal) {
      error = await TeacherScheduleService.setClosedMany(
        teacherUid: _teacherUid,
        dates: dates,
        times: times,
        closed: true,
        note: note,
      );
    } else {
      error = await TeacherScheduleService.setRoutineClosedMany(
        teacherUid: _teacherUid,
        dates: dates,
        times: times,
        closed: false,
      );
      if (error == null) {
        error = await TeacherScheduleService.setClosedMany(
          teacherUid: _teacherUid,
          dates: dates,
          times: times,
          closed: false,
        );
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tf(context, '{p0}칸을 반영했습니다.', {'p0': slots.length}));
    await _refresh();
  }

  TeacherBookingBoard get _board => TeacherBookingBoard.from(
        _bookings,
        isCompleted: _isLessonComplete,
      );

  Widget _bookingList() {
    if (_loading) return SizedBox.shrink();
    final board = _board;
    if (board.isEmpty) {
      return Text(tr(context, '아직 들어온 예약이 없습니다.'),
          style: TextStyle(fontFamily: "NotoSansKR", color: Palette.grey500));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (board.upcoming.isEmpty)
          Text(tr(context, '다가오는 수업이 없습니다.'),
              style: TextStyle(fontFamily: "NotoSansKR", color: Palette.grey500))
        else
          ...board.upcoming.map(_bookingCard),
        if (board.finished.isNotEmpty) ...[
          SizedBox(height: 8),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                tf(context, '완료된 수업 {p0}', {'p0': board.finished.length}),
                style: TextStyle(fontFamily: "Jalnan", fontSize: 15),
              ),
              children: board.finished
                  .map((booking) => _bookingCard(booking, archive: true))
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _legend(Color fill, Color border, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        SizedBox(width: 6),
        Text(label,
            style: TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
      ],
    );
  }

  Widget _dayHeader(DateTime day) {
    return SizedBox(
      height: _dayHeaderHeight,
      child: Center(
        child: Text(
          EnrollmentService.formatBookingDate(day).replaceFirst(
              RegExp(r'^\d{4}\.'), ''),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: "NotoSansKR", fontSize: 10),
        ),
      ),
    );
  }

  Widget _timeLabel(String time, {double? height}) {
    final zoneLine = _sharedZoneLine(time);
    return SizedBox(
      width: _timeColWidthNow,
      height: height ?? _rowPitchNow,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              EnrollmentService.formatBookingTime(time),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: "Jalnan",
                fontSize: 10,
                color: Palette.grey700,
              ),
            ),
            if (zoneLine != null)
              Text(
                zoneLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 9,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: Palette.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _timeCells(String time, {double? height}) {
    return Row(
      children: _visibleDays
          .map((day) => Expanded(
                child: _cell(day, time, height: height),
              ))
          .toList(),
    );
  }

  Widget _cell(DateTime date, String time, {double? height}) {
    if (widget.schoolOverview) {
      return _overviewCell(date, time, height: height);
    }
    final booking = _bookingAt(date, time);
    final personalNote = _availability.noteFor(date, time);
    final hasPersonal = personalNote.isNotEmpty && booking == null;
    final occupied = booking != null || _availability.isOccupied(date, time);
    final closed = _availability.isClosed(date, time);
    final routine = _availability.isRoutine(date, time);
    final exception = _availability.isException(date, time);
    final slotPast = _isSlotPast(
      date,
      time,
      minutes: booking?.lessonMinutes ??
          (_availability.isJunior(date, time)
              ? EnrollmentService.juniorLessonMinutes
              : 0),
    );
    final pastEmpty = slotPast && !closed && !occupied;
    Color fill = Palette.white;
    Color border = Palette.grey300;
    Color textColor = Palette.secondaryDark;
    String label = tr(context, '열림');
    if (booking != null && booking.status == 'rejected') {
      fill = Palette.grey200;
      border = Palette.grey400;
      textColor = Palette.grey500;
      label = _historyLabel(booking);
    } else if (booking != null && booking.isPending) {
      final guest = booking.isGuestFor(_teacherUid);
      fill = guest
          ? Palette.accent.withValues(alpha: 0.14)
          : Palette.warning.withValues(alpha: 0.16);
      border = guest ? Palette.accent : Palette.warning;
      textColor = guest ? Palette.accent : Palette.warning;
      label = booking.hasTeacherChangeRequest
          ? tr(context, '강사요청\n시간변경')
          : (guest ? tr(context, '타·대기') : booking.calendarLabel);
    } else if (booking != null && slotPast) {
      fill = Palette.grey200;
      border = Palette.grey400;
      textColor = Palette.grey500;
      label = _historyLabel(booking);
    } else if (pastEmpty) {
      fill = Palette.grey100;
      border = Palette.grey300;
      textColor = Palette.grey500;
      label = '';
    } else if (booking != null && booking.isJunior) {
      fill = booking.hasTeacherChangeRequest
          ? const Color(0xFFFFE4E6)
          : const Color(0xFFFFF1E6);
      border = booking.hasTeacherChangeRequest
          ? Palette.danger
          : const Color(0xFFEA7A1A);
      textColor = booking.hasTeacherChangeRequest
          ? Palette.danger
          : const Color(0xFFC2410C);
      label = booking.hasTeacherChangeRequest
          ? tr(context, '강사요청\n시간변경')
          : booking.calendarLabel;
    } else if (booking != null) {
      final guest = booking.isGuestFor(_teacherUid);
      fill = booking.hasTeacherChangeRequest
          ? Palette.danger.withValues(alpha: 0.12)
          : guest
              ? Palette.accent.withValues(alpha: 0.16)
              : Palette.primary.withValues(alpha: 0.12);
      border = booking.hasTeacherChangeRequest
          ? Palette.danger
          : guest
              ? Palette.accent
              : Palette.primary;
      textColor = booking.hasTeacherChangeRequest
          ? Palette.danger
          : guest
              ? Palette.accent
              : Palette.primaryDark;
      label = booking.hasTeacherChangeRequest
          ? tr(context, '강사요청\n시간변경')
          : booking.calendarLabel;
    } else if (occupied && _availability.isJunior(date, time)) {
      fill = const Color(0xFFFFF1E6);
      border = const Color(0xFFEA7A1A);
      textColor = const Color(0xFFC2410C);
      label = tr(context, '주니어 30분');
    } else if (occupied) {
      fill = Palette.primary.withValues(alpha: 0.12);
      border = Palette.primary;
      textColor = Palette.primaryDark;
      label = tr(context, '예약');
    } else if (exception) {
      fill = Palette.white;
      border = Palette.darkTeal;
      textColor = Palette.darkTeal;
      label = tr(context, '이번 열림');
    } else if (closed && routine) {
      fill = Palette.grey200;
      border = Palette.navy;
      textColor = Palette.navy;
      label = tr(context, '매주 닫힘');
    } else if (closed) {
      fill = Palette.grey200;
      border = Palette.grey400;
      textColor = Palette.grey600;
      label = tr(context, '닫힘');
    }

    final sharedZone = _sharedZoneLine(time);
    final zoneLine =
        sharedZone == null ? _zoneLineFor(date, time, withWeekday: true) : null;
    final settled = booking != null && _isBookingSettled(booking);
    final canOpenBooking = booking != null &&
        booking.isConfirmed &&
        !settled &&
        _board.isOnDeck(booking);
    final canToggleSlot = _canToggleSlot(date, time);
    final selected =
        _selectedKeys.contains(TeacherScheduleService.slotKey(date, time));
    final tappable = canOpenBooking ||
        canToggleSlot ||
        booking != null ||
        (booking != null && settled);
    if (selected) {
      fill = Palette.secondary.withValues(alpha: 0.18);
      border = Palette.secondaryDark;
      textColor = Palette.secondaryDark;
    }

    return Padding(
      padding: const EdgeInsets.all(AdminTeacherScheduleTab.slotPadding),
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          button: true,
          excludeSemantics: true,
          enabled: tappable,
          label:
              '${EnrollmentService.formatBookingDate(date)} ${EnrollmentService.formatBookingTime(time)} ${label.isEmpty ? tr(context, '지난 시간'): label.replaceAll('\n', ' ')}${zoneLine == null || zoneLine.isEmpty ? '' : ' · $zoneLine'}${hasPersonal ? ' · $personalNote' : ''}${canOpenBooking ? tr(context, ' · 화상수업 입장'): ''}',
          child: MouseRegion(
            onEnter: (_) => _hoverSelect(date, time),
            child: Listener(
              onPointerDown: canToggleSlot
                  ? (event) {
                      if (event.buttons == 1) _beginSelect(date, time);
                    }
                  : null,
              child: InkWell(
                onTap: (!tappable || canToggleSlot)
                    ? null
                    : () => _onCellTap(date, time),
                borderRadius: BorderRadius.circular(4),
                child: _slotFace(
                  studentName: booking != null &&
                          (label == booking.calendarLabel ||
                              label == _historyLabel(booking)) &&
                          !(booking.isPending && label == booking.calendarLabel)
                      ? (booking.memberName.trim().isNotEmpty
                          ? booking.memberName.trim()
                          : booking.email.trim())
                      : '',
                  height: height ?? _cellHeightNow,
                  fill: fill,
                  border: border,
                  selected: selected,
                  label: label,
                  textColor: textColor,
                  emphasize: canOpenBooking || settled,
                  underline: canOpenBooking,
                  personalNote: hasPersonal ? personalNote : '',
                  zoneLine: zoneLine ?? '',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<WeekBooking> _bookingsAtSlot(DateTime date, String time) {
    final day = EnrollmentService.dateOnly(date);
    return _bookings.where((booking) {
      return EnrollmentService.dateOnly(booking.date) == day &&
          booking.time.trim() == time.trim();
    }).toList();
  }

  _OverviewKind? _overviewKindOf(WeekBooking booking) {
    if (booking.isAppliedChangeRequest) return null;
    if (booking.isCancelled || booking.status == 'rejected') {
      return _OverviewKind.cancelled;
    }
    if (booking.isPending) return _OverviewKind.pending;
    if (booking.isConfirmed && _isLessonComplete(booking)) {
      return _OverviewKind.completed;
    }
    if (booking.isConfirmed) return _OverviewKind.confirmed;
    return null;
  }

  Color _overviewColor(_OverviewKind kind) {
    switch (kind) {
      case _OverviewKind.pending:
        return Palette.warning;
      case _OverviewKind.confirmed:
        return Palette.primary;
      case _OverviewKind.completed:
        return Palette.success;
      case _OverviewKind.cancelled:
        return Palette.grey500;
    }
  }

  String _overviewLabel(_OverviewKind kind) {
    switch (kind) {
      case _OverviewKind.pending:
        return tr(context, '예약');
      case _OverviewKind.confirmed:
        return tr(context, '확정');
      case _OverviewKind.completed:
        return tr(context, '완료');
      case _OverviewKind.cancelled:
        return tr(context, '취소');
    }
  }

  Map<_OverviewKind, int> _overviewCounts(Iterable<WeekBooking> items) {
    final counts = <_OverviewKind, int>{};
    for (final booking in items) {
      final kind = _overviewKindOf(booking);
      if (kind == null) continue;
      counts[kind] = (counts[kind] ?? 0) + 1;
    }
    return counts;
  }

  Widget _overviewWeekSummary() {
    final start = EnrollmentService.dateOnly(_weekStart);
    final end = start.add(const Duration(days: 7));
    final week = _bookings.where((booking) {
      final day = EnrollmentService.dateOnly(booking.date);
      return !day.isBefore(start) && day.isBefore(end);
    });
    final counts = _overviewCounts(week);
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: _OverviewKind.values.map((kind) {
        final count = counts[kind] ?? 0;
        return Text(
          tf(context, '{p0} {p1}건', {'p0': _overviewLabel(kind), 'p1': count}),
          style: TextStyle(
            fontFamily: "NotoSansKR",
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: count == 0 ? Palette.grey500 : _overviewColor(kind),
          ),
        );
      }).toList(),
    );
  }

  Widget _overviewCell(DateTime date, String time, {double? height}) {
    final items = _bookingsAtSlot(date, time);
    final counts = _overviewCounts(items);
    final past = _isSlotPast(date, time);
    final h = height ??
        (36 - AdminTeacherScheduleTab.slotPadding * 2);
    return Padding(
      padding: const EdgeInsets.all(AdminTeacherScheduleTab.slotPadding),
      child: Container(
        width: double.infinity,
        height: h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: items.isEmpty && past ? Palette.grey100 : Palette.white,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: items.isEmpty ? Palette.grey300 : Palette.grey400,
          ),
        ),
        child: items.isEmpty
            ? const SizedBox.shrink()
            : Wrap(
                alignment: WrapAlignment.center,
                spacing: 2,
                runSpacing: 0,
                children: _OverviewKind.values
                    .where((kind) => (counts[kind] ?? 0) > 0)
                    .map((kind) {
                  final color = _overviewColor(kind);
                  final count = counts[kind] ?? 0;
                  return InkWell(
                    onTap: () =>
                        _showOverviewStudents(date, time, kind, items),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 3, vertical: 1),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          fontFamily: "Jalnan",
                          fontSize: 13,
                          color: color,
                          decoration: TextDecoration.underline,
                          decorationColor: color,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
      ),
    );
  }

  Future<void> _showOverviewStudents(
    DateTime date,
    String time,
    _OverviewKind kind,
    List<WeekBooking> slotItems,
  ) async {
    final items = slotItems
        .where((booking) => _overviewKindOf(booking) == kind)
        .toList()
      ..sort((a, b) => a.memberName.compareTo(b.memberName));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          tf(context, '{p0} {p1} · {p2} {p3}건', {'p0': EnrollmentService.formatBookingDate(date), 'p1': EnrollmentService.formatBookingTime(time), 'p2': _overviewLabel(kind), 'p3': items.length}),
          style: TextStyle(fontFamily: "Jalnan", fontSize: 16),
        ),
        content: SizedBox(
          width: 420,
          child: items.isEmpty
              ? Text(tr(context, '해당하는 수강생이 없습니다.'),
                  style: TextStyle(fontFamily: "NotoSansKR"))
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final booking = items[index];
                      final course = OnlineCourse.findById(booking.courseId);
                      final teacher = booking.nativeTeacherName.trim().isNotEmpty
                          ? booking.nativeTeacherName
                          : booking.assignedTeacherName;
                      final name = booking.memberName.trim().isEmpty
                          ? (booking.email.isEmpty ? tr(context, '이름 미등록'): booking.email)
                          : booking.memberName;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(name,
                            style: TextStyle(
                                fontFamily: "NotoSansKR",
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                        subtitle: Text(
                          [
                            if (booking.email.isNotEmpty) booking.email,
                            if (course != null) course.title,
                            if (teacher.trim().isNotEmpty) tf(context, '담당 {p0}', {'p0': teacher}),
                            if (booking.weekNumber > 0)
                              tf(context, '{p0}회차', {'p0': booking.weekNumber}),
                          ].join(' · '),
                          style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontSize: 12,
                              color: Palette.grey600),
                        ),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => StudentDetailPage(
                                member: {
                                  'uid': booking.userId,
                                  'name': booking.memberName,
                                  'email': booking.email,
                                  'phone': booking.phone,
                                  'nativeTeacherName': teacher,
                                },
                                teacherName: teacher,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr(context, '닫기'), style: TextStyle(fontFamily: "NotoSansKR")),
          ),
        ],
      ),
    );
  }

  Widget _slotFace({
    required double height,
    required Color fill,
    required Color border,
    required bool selected,
    required String label,
    required Color textColor,
    required bool emphasize,
    required bool underline,
    required String personalNote,
    String zoneLine = '',
    String studentName = '',
  }) {
    final face = Container(
      width: double.infinity,
      height: height,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (label.isNotEmpty && studentName.isNotEmpty)
                  for (final line in label.split('\n'))
                    Flexible(
                      child: SizedBox(
                        width: double.infinity,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            line,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontFamily: "NotoSansKR",
                              fontSize: 10,
                              height: 1.15,
                              fontWeight:
                                  emphasize ? FontWeight.w700 : FontWeight.w500,
                              color: textColor,
                              decoration:
                                  underline ? TextDecoration.underline : null,
                            ),
                          ),
                        ),
                      ),
                    )
                else if (label.isNotEmpty)
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: zoneLine.isEmpty ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: "NotoSansKR",
                      fontSize: 8,
                      height: 1.15,
                      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w400,
                      color: textColor,
                      decoration: underline ? TextDecoration.underline : null,
                    ),
                  ),
                if (zoneLine.isNotEmpty)
                  Text(
                    zoneLine,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: "NotoSansKR",
                      fontSize: 8,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: Palette.primary,
                    ),
                  ),
              ],
            ),
          ),
          if (personalNote.isNotEmpty)
            Positioned(
              top: 3,
              left: 3,
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: Palette.danger,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
    if (personalNote.isEmpty && studentName.isEmpty) return face;
    return Tooltip(
      message: studentName.isNotEmpty ? studentName : personalNote,
      waitDuration: const Duration(milliseconds: 250),
      child: face,
    );
  }

  Widget _bookingCard(WeekBooking booking, {bool archive = false}) {
    final course = OnlineCourse.findById(booking.courseId);
    final complete = _isLessonComplete(booking);
    final settled = complete || _isBookingSettled(booking);
    final cancelled =
        booking.isCancelled || booking.status == 'rejected';
    return Card(
      margin: EdgeInsets.only(bottom: 10),
      color: complete ? Palette.grey50 : null,
      child: Padding(
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    booking.memberName.isEmpty
                        ? booking.email
                        : '${booking.memberName} · ${booking.email}',
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontWeight: FontWeight.bold,
                        color: complete ? Palette.grey600 : null),
                  ),
                ),
                if (booking.isGuestFor(_teacherUid)) ...[
                  Container(
                    margin: EdgeInsets.only(right: 8),
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Palette.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      tr(context, '타 수강생'),
                      style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Palette.accent,
                      ),
                    ),
                  ),
                ],
                Text(
                  cancelled
                      ? booking.statusLabel
                      : complete
                          ? tr(context, '완료')
                          : booking.statusLabel,
                  style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: cancelled
                        ? Palette.warning
                        : complete
                            ? Palette.grey500
                            : booking.isConfirmed
                                ? Palette.success
                                : Palette.warning,
                  ),
                ),
              ],
            ),
            SizedBox(height: 6),
            Text(
              tf(context, '{p0} · {p1}회차{p2}', {'p0': course?.title ?? booking.courseId, 'p1': booking.weekNumber, 'p2': booking.weekTitle.isEmpty ? '' : ' · ${booking.weekTitle}'}),
              style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 13,
                  color: Palette.grey600),
            ),
            SizedBox(height: 4),
            Text(
              '${EnrollmentService.formatBookingDate(booking.date)} ${EnrollmentService.formatBookingTime(booking.time)}',
              style: TextStyle(fontFamily: "Jalnan", fontSize: 15),
            ),
            if (booking.isPendingStudentTimeChange) ...[
              SizedBox(height: 4),
              Text(
                booking.changeFromDate == null
                    ? tr(context, '수강생 시간 변경 요청 · 확인 전에는 원래 시간이 유지됩니다.')
                    : tf(
                        context,
                        '수강생 시간 변경 요청 · 원래 시간 {p0} {p1}. 확인 전에는 원래 시간이 유지됩니다.',
                        {
                          'p0': EnrollmentService.formatBookingDate(
                              booking.changeFromDate!),
                          'p1': EnrollmentService.formatBookingTime(
                              booking.changeFromTime),
                        },
                      ),
                style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Palette.warning,
                ),
              ),
            ],
            if (PhoneUtil.isValid(booking.phone)) ...[
              SizedBox(height: 4),
              Text(
                tf(context, '연락처 {p0}', {'p0': PhoneUtil.display(booking.phone)}),
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey600),
              ),
            ],
            if (booking.nativeTeacherName.isNotEmpty) ...[
              SizedBox(height: 4),
              Text(
                tf(context, '원어민 · {p0}', {'p0': booking.nativeTeacherName}),
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey600),
              ),
            ],
            SizedBox(height: 10),
            Builder(
              builder: (context) {
                final enrollment = _enrollmentFor(booking);
                final materials = _materialsForBooking(booking);
                if (enrollment == null) {
                  return Text(
                    tr(context, '이 학생의 수강 기록을 찾지 못해 아직 파일을 보낼 수 없습니다.'),
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                      color: Palette.grey600,
                    ),
                  );
                }
                return LessonMaterialTeacherPanel(
                  materials: materials,
                  enabled: !widget.schoolOverview && _teacherUid.isNotEmpty,
                  busy: _materialBusy,
                  onUpload: (bytes, fileName) async {
                    setState(() => _materialBusy = true);
                    final error = await LessonMaterialService.upload(
                      enrollment: enrollment,
                      weekId: _weekIdFor(booking),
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
                    setState(() => _materialBusy = false);
                    return error;
                  },
                  onDelete: (item) async {
                    setState(() => _materialBusy = true);
                    final error = await LessonMaterialService.remove(
                      materialId: item.id,
                      teacherId: _teacherUid,
                    );
                    if (!mounted) return error;
                    _materials.removeWhere((m) => m.id == item.id);
                    setState(() => _materialBusy = false);
                    return error;
                  },
                );
              },
            ),
            if (_isOwner && (booking.isPending || booking.isConfirmed)) ...[
              SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _replaceBookingTeacher(booking),
                  icon: Icon(Icons.swap_horiz, size: 16),
                  label: Text(
                    tr(context, '강사 교체'),
                    style: TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                ),
              ),
            ],
            if (!archive && _canOfferReschedule(booking)) ...[
              SizedBox(height: 10),
              if (booking.hasTeacherChangeRequest)
                Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    tr(context, '강사요청으로 시간변경'),
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Palette.danger,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _promptReschedule(booking),
                  icon: Icon(Icons.schedule, size: 16),
                  label: Text(
                    tr(context,
                        _isOwner ? '다른 요일·시간으로 변경' : '시간 변경 요청'),
                    style: TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                ),
              ),
            ],
            if (!archive && booking.isPending) ...[
              SizedBox(height: 12),
              Row(
                children: [
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Palette.darkTeal,
                      foregroundColor: Palette.white,
                    ),
                    onPressed: () => _confirm(booking),
                    child: Text(tr(context, '컨펌'), style: TextStyle(fontFamily: "Jalnan")),
                  ),
                  SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _reject(booking),
                    child: Text(tr(context, '거절'),
                        style: TextStyle(fontFamily: "NotoSansKR")),
                  ),
                ],
              ),
            ] else if (!archive &&
                booking.isConfirmed &&
                _board.isOnDeck(booking)) ...[
              SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Palette.darkTeal,
                  foregroundColor: Palette.white,
                ),
                onPressed: () => _openVideoForBooking(booking),
                icon: Icon(Icons.videocam, size: 18),
                label: Text(tr(context, '화상수업 입장'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
              ),
            ] else if (archive) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _openPastBookingActions(booking),
                  child: Text(tr(context, '기록 보기'),
                      style: TextStyle(fontFamily: "NotoSansKR")),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PickedSlot {
  final DateTime date;
  final String time;

  _PickedSlot(this.date, this.time);
}

enum _SlotAction {
  closeOnce,
  savePersonal,
  openOnce,
  pinRoutine,
  unpinRoutine,
  openThisDay,
  closeThisWeek,
}
