import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/class/JuniorLevel.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/PaymentService.dart';
import 'package:gi_english_website/util/PhoneUtil.dart';
import 'package:gi_english_website/widget/AdminContentWidth.dart';
import 'package:gi_english_website/widget/AdminFixedScheduleDialog.dart';
import 'package:gi_english_website/widget/AdminTeacherReplaceDialog.dart';
import 'package:gi_english_website/widget/NotificationBellButton.dart';
import 'package:gi_english_website/widget/PackageHistorySection.dart';
import 'package:gi_english_website/widget/SiteLogoButton.dart';
import 'package:gi_english_website/widget/ProfileAvatar.dart';
import 'package:gi_english_website/widget/StudentLearningProgressPanel.dart';

/// 수강생 한 명의 가입·담당·수강·결제 정보를 모두 보여 준다.
class StudentDetailPage extends StatefulWidget {
  final Map<String, dynamic> member;
  final String teacherName;

  const StudentDetailPage({
    Key? key,
    required this.member,
    this.teacherName = '',
  }) : super(key: key);

  @override
  State<StudentDetailPage> createState() => _StudentDetailPageState();
}

class _StudentDetailPageState extends State<StudentDetailPage> {
  late Map<String, dynamic> _member;
  List<EnrollmentRecord> _enrollments = [];
  Map<String, List<StudentWeekProgress>> _learning = {};
  List<WeekBooking> _bookings = [];
  List<PaymentOrder> _payments = [];
  String _teacherName = '';
  bool _loading = true;
  bool _isOwner = false;
  bool _savingLevel = false;
  String _editBand = JuniorLevel.elementary;
  int _editLevel = JuniorLevel.minLevel;

  String get _uid => _member['uid']?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    _member = Map<String, dynamic>.from(widget.member);
    _teacherName = widget.teacherName;
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final uid = _uid;
    final fresh = uid.isEmpty ? null : await AuthService.getMember(uid);
    final teachers = await AuthService.listTeachers();
    final teacherNames = <String, String>{
      for (final teacher in teachers)
        if ((teacher['uid']?.toString() ?? '').isNotEmpty)
          teacher['uid'].toString(): teacher['name']?.toString() ?? '',
    };
    final isOwner = await AuthService.isAdmin();
    final staffUid = await AuthService.currentStaffUid();
    await EnrollmentService.publishFixedSessionPlans(isOwner ? '' : staffUid);
    var enrollments = uid.isEmpty
        ? <EnrollmentRecord>[]
        : await EnrollmentService.listEnrollments(
            memberIds: [uid],
            teacherUid: isOwner ? null : staffUid,
          );
    if (isOwner) {
      await EnrollmentService.purgeInactiveEnrollments(enrollments);
    }
    enrollments = enrollments.where((item) => item.isActive).toList();
    final learning = await EnrollmentService.learningByEnrollment(enrollments);
    final bookings = uid.isEmpty
        ? <WeekBooking>[]
        : await EnrollmentService.weekBookingsForUser(uid);
    final payments =
        uid.isEmpty ? <PaymentOrder>[] : await PaymentService.paymentsForUser(uid);
    if (!mounted) return;
    final member = fresh ?? _member;
    final currentLevel = JuniorLevel.fromMap(member);
    setState(() {
      _member = member;
      if (currentLevel != null) {
        _editBand = currentLevel.band;
        _editLevel = currentLevel.level;
      }
      _teacherName = AuthService.memberTeacherName(member,
              teacherNames: teacherNames)
          .ifEmpty(_teacherName);
      _enrollments = enrollments;
      _learning = learning;
      _bookings = bookings;
      _payments = payments;
      _isOwner = isOwner;
      _loading = false;
    });
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr(context, message), style: TextStyle(fontFamily: "NotoSansKR")),
        backgroundColor: error ? Palette.danger : Palette.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = AuthService.profileDisplayName(_member, fallback: tr(context, '수강생 정보'));
    return Theme(
      data: Palette.adminTheme(Theme.of(context)),
      child: Scaffold(
        backgroundColor: Palette.white,
        appBar: AppBar(
          leading: SiteLogo.staffLeading(context),
          leadingWidth: SiteLogo.staffLeadingWidth(context),
          title: Text(name.isEmpty ? tr(context, "수강생 정보") : name,
              style: TextStyle(fontFamily: "NotoSansKR")),
          backgroundColor: Palette.navy,
          foregroundColor: Palette.white,
          actions: const [
            NotificationBellButton(light: true),
            SizedBox(width: 8),
          ],
        ),
        body: AdminContentWidth(
          child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    _profileCard(),
                    const SizedBox(height: 28),
                    _sectionTitle(tr(context, '수강 배정')),
                    const SizedBox(height: 8),
                    Text(
                      tr(context, "배정된 과정, 남은 회차, 결제 여부를 한곳에서 보고 수정할 수 있습니다."),
                      style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontSize: 13,
                          color: Palette.grey600),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ElevatedButton.icon(
                        onPressed: _showAssignDialog,
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(tr(context, "수업 배정"),
                            style: TextStyle(fontFamily: "NotoSansKR")),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Palette.darkTeal,
                          foregroundColor: Palette.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_enrollments.isEmpty)
                      Text(tr(context, "배정된 수업이 없습니다."),
                          style: TextStyle(
                              fontFamily: "NotoSansKR", color: Palette.grey500))
                    else ...[
                      ...EnrollmentService.activePackages(_enrollments)
                          .map(_enrollmentCard),
                      PackageHistoryFolder(
                        records:
                            EnrollmentService.finishedPackages(_enrollments),
                      ),
                    ],
                    const SizedBox(height: 28),
                    _sectionTitle(tr(context, '결제 내역')),
                    const SizedBox(height: 8),
                    Text(
                      tr(context, "토스페이먼츠로 결제한 주문과, 수강 카드에 직접 기록한 결제 정보를 함께 보여 줍니다."),
                      style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontSize: 13,
                          color: Palette.grey600),
                    ),
                    const SizedBox(height: 12),
                    _paymentSummary(),
                    const SizedBox(height: 12),
                    if (_payments.isEmpty)
                      Text(tr(context, "토스 결제 주문이 없습니다."),
                          style: TextStyle(
                              fontFamily: "NotoSansKR", color: Palette.grey500))
                    else
                      ..._payments.map(_paymentTile),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(text, style: TextStyle(fontFamily: "Jalnan", fontSize: 16));
  }

  Widget _profileCard() {
    final legalName = _member['name']?.toString().trim() ?? '';
    final nickname = _member['nickname']?.toString().trim() ?? '';
    final displayName =
        AuthService.profileDisplayName(_member, fallback: tr(context, '이름 미등록 회원'));
    final email = _member['email']?.toString().trim() ?? '';
    final phone = _member['phone']?.toString() ?? '';
    final joined = AuthService.memberCreatedAt(_member);
    final active = _member['isActive'] != false;
    return Container(
      width: double.maxFinite,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.grey50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.grey200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProfileAvatar.fromData(_member, size: 64, fallback: displayName),
              const SizedBox(width: 14),
              Expanded(
                child: Text(displayName,
                    style: TextStyle(fontFamily: "Jalnan", fontSize: 18)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _infoRow(tr(context, '닉네임'), nickname.isEmpty ? '-' : nickname),
          _infoRow(tr(context, '이름'), legalName.isEmpty ? '-' : legalName),
          _infoRow(tr(context, '이메일'), email.isEmpty ? '-' : email),
          _infoRow(
              tr(context, '연락처'),
              PhoneUtil.isValid(phone) ? PhoneUtil.display(phone) : (phone.isEmpty ? '-' : phone)),
          _infoRow(tr(context, '담당 강사'), _teacherName.isEmpty ? tr(context, '미배정'): _teacherName),
          if (_isOwner) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _assignTeacher,
                icon: Icon(Icons.swap_horiz, size: 16, color: Palette.secondaryDark),
                label: Text(
                  tr(context, '강사 배정·교체'),
                  style: TextStyle(
                    fontFamily: 'NotoSansKR',
                    color: Palette.secondaryDark,
                  ),
                ),
              ),
            ),
          ],
          _infoRow(tr(context, '가입일'), _formatDateTime(joined, dateOnly: true)),
          _infoRow(tr(context, '상태'), active ? tr(context, '이용 중'): tr(context, '비활성')),
          _infoRow(
            tr(context, '현재 레벨'),
            _shownLevel?.label ?? tr(context, '아직 없음'),
          ),
          if (_isOwner) _levelEditor(),
          _infoRow(
              tr(context, '수강'),
              tf(context, '배정 {p0}건 · 결제완료 {p1}건', {'p0': _enrollments.length, 'p1': _enrollments.where((e) => e.isPaid).length})),
        ],
      ),
    );
  }

  JuniorLevel? get _shownLevel {
    final fromMember = JuniorLevel.fromMap(_member);
    if (fromMember != null) return fromMember;
    for (final record in _enrollments) {
      final level = record.juniorLevelInfo;
      if (level != null) return level;
    }
    return null;
  }

  Future<void> _saveLevel() async {
    final level = JuniorLevel.parse(band: _editBand, level: _editLevel);
    if (level == null || _uid.isEmpty) return;
    setState(() => _savingLevel = true);
    final error = await EnrollmentService.saveJuniorLevel(
      userId: _uid,
      level: level,
    );
    if (!mounted) return;
    setState(() {
      _savingLevel = false;
      if (error == null) {
        _member = {
          ..._member,
          ...level.toMap(),
        };
      }
    });
    _toast(error ?? '현재 레벨을 저장했습니다.', error: error != null);
  }

  Widget _levelEditor() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, '레벨 수정'),
            style: TextStyle(
              fontFamily: "NotoSansKR",
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(tr(context, '초등부'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
                selected: _editBand == JuniorLevel.elementary,
                onSelected: _savingLevel
                    ? null
                    : (_) => setState(() => _editBand = JuniorLevel.elementary),
              ),
              ChoiceChip(
                label: Text(tr(context, '중등부'),
                    style: TextStyle(fontFamily: "NotoSansKR")),
                selected: _editBand == JuniorLevel.middle,
                onSelected: _savingLevel
                    ? null
                    : (_) => setState(() => _editBand = JuniorLevel.middle),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (var level = JuniorLevel.minLevel;
                  level <= JuniorLevel.maxLevel;
                  level++)
                ChoiceChip(
                  label: Text('$level',
                      style: TextStyle(fontFamily: "NotoSansKR")),
                  selected: _editLevel == level,
                  onSelected: _savingLevel
                      ? null
                      : (_) => setState(() => _editLevel = level),
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _savingLevel ? null : _saveLevel,
              child: Text(tr(context, _savingLevel ? '저장 중' : '레벨 저장')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(label,
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 13,
                    color: Palette.grey500)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _paymentSummary() {
    final paid = _payments.where((p) => p.status == 'paid').toList();
    final recorded = _enrollments.where((e) => e.isPaid && e.paidAmount > 0);
    final tossSum = paid.fold<int>(0, (sum, p) => sum + p.amount);
    final recordedSum = recorded.fold<int>(0, (sum, e) => sum + e.paidAmount);
    return Text(
      tf(context, '토스 결제완료 {p0}건 {p1} · 수강 카드 기록 {p2}', {'p0': paid.length, 'p1': _formatWon(tossSum), 'p2': _formatWon(recordedSum)}),
      style: TextStyle(
          fontFamily: "NotoSansKR",
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: Palette.secondaryDark),
    );
  }

  Widget _enrollmentCard(EnrollmentRecord record) {
    final course = record.course;
    final title =
        course == null ? record.courseId : '${course.order}. ${course.title}';
    final sessionsConfigured = record.totalSessions > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: record.isActive ? Palette.white : Palette.grey100,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.grey200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontFamily: "NotoSansKR", fontWeight: FontWeight.bold)),
              ),
              if (!record.isActive)
                Text(tr(context, "배정 취소됨"),
                    style: TextStyle(
                        fontFamily: "NotoSansKR",
                        fontSize: 12,
                        color: Palette.danger)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            sessionsConfigured
                ? tf(context, '진행 {p0}회 / 전체 {p1}회 · 남은 {p2}회', {'p0': record.completedSessions, 'p1': record.totalSessions, 'p2': record.remainingSessions}): tr(context, "수업 횟수 미설정"),
            style: TextStyle(
                fontFamily: "NotoSansKR",
                fontSize: 13,
                color:
                    sessionsConfigured ? Palette.secondaryDark : Palette.danger,
                fontWeight: FontWeight.bold),
          ),
          if (record.nativeTeacherLabel.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(tf(context, '수업 강사 {p0}', {'p0': record.nativeTeacherLabel}),
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey600)),
          ],
          if (record.lastSessionAt != null) ...[
            const SizedBox(height: 4),
            Text(tf(context, '최근 수업 처리: {p0}', {'p0': _formatDateTime(record.lastSessionAt)}),
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey500)),
          ],
          const SizedBox(height: 4),
          Text(
            record.isPaid
                ? tf(context, '결제 완료{p0}{p1}', {'p0': record.paidAmount > 0 ? ' · ${_formatWon(record.paidAmount)}' : '', 'p1': record.paymentNote.isNotEmpty ? ' · ${record.paymentNote}' : ''}): tr(context, "미결제"),
            style: TextStyle(
                fontFamily: "NotoSansKR",
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: record.isPaid ? Palette.success : Palette.danger),
          ),
          if (record.paidAt != null) ...[
            const SizedBox(height: 2),
            Text(tf(context, '결제일 {p0}', {'p0': _formatDateTime(record.paidAt)}),
                style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 12,
                    color: Palette.grey500)),
          ],
          const SizedBox(height: 12),
          if (record.course?.fixedSpeakingPrice == true) ...[
            _fixedScheduleSummary(record),
            const SizedBox(height: 12),
          ],
          StudentLearningProgressPanel(
            enrollments: [record],
            progressByEnrollment: _learning,
            bookings: _bookings
                .where((item) =>
                    item.userId == record.userId &&
                    item.courseId == record.courseId)
                .toList(),
            dense: true,
          ),
          if (_isOwner) ...[
            const SizedBox(height: 12),
            _upcomingRescheduleList(record),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _showPaymentDialog(record),
                icon: const Icon(Icons.payments_outlined, size: 16),
                label: Text(tr(context, "결제 정보"),
                    style: TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
              ),
              OutlinedButton(
                onPressed: () => _showEditDialog(record),
                child: Text(tr(context, "배정 변경"),
                    style: TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
              ),
              if (_isOwner && record.course?.fixedSpeakingPrice == true)
                OutlinedButton.icon(
                  onPressed: () => _offerFixedSchedule(record),
                  icon: const Icon(Icons.schedule, size: 16),
                  label: Text(
                      tr(
                          context,
                          _fixedSchedulePattern(record).isEmpty
                              ? "수업 시간 정하기"
                              : "수업 시간 바꾸기"),
                      style: TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
                ),
              if (_isOwner)
                OutlinedButton.icon(
                  onPressed: () => _replaceEnrollmentTeacher(record),
                  icon: const Icon(Icons.swap_horiz, size: 16),
                  label: Text(tr(context, "강사 교체"),
                      style: TextStyle(fontFamily: "NotoSansKR", fontSize: 12)),
                ),
              if (_isOwner)
                TextButton(
                  onPressed: () => _cancelEnrollment(record),
                  child: Text(tr(context, "배정 취소"),
                      style: TextStyle(
                          fontFamily: "NotoSansKR",
                          fontSize: 12,
                          color: Palette.danger)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _fixedSchedulePattern(EnrollmentRecord record) {
    return EnrollmentService.fixedSchedulePatternLabel(
      enrollment: record,
      bookings: _bookings
          .where((item) =>
              item.userId == record.userId &&
              item.courseId == record.courseId)
          .toList(),
    );
  }

  Widget _fixedScheduleSummary(EnrollmentRecord record) {
    final pattern = _fixedSchedulePattern(record);
    final teacher = record.nativeTeacherLabel.trim().isNotEmpty
        ? record.nativeTeacherLabel.trim()
        : (_teacherName.isNotEmpty ? _teacherName : '');
    final hasPattern = pattern.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: hasPattern
            ? Palette.primary.withValues(alpha: 0.08)
            : Palette.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasPattern ? Palette.primary.withValues(alpha: 0.35) : Palette.warning,
        ),
      ),
      child: Text(
        hasPattern
            ? tf(context, '고정 수업 {p0}{p1}', {
                'p0': pattern,
                'p1': teacher.isNotEmpty ? ' · $teacher' : '',
              })
            : tr(context, '고정 수업 시간이 아직 없습니다. 아래에서 정해 주세요.'),
        style: TextStyle(
          fontFamily: 'NotoSansKR',
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: hasPattern ? Palette.primaryDark : Palette.warning,
        ),
      ),
    );
  }

  Widget _upcomingRescheduleList(EnrollmentRecord record) {
    final upcoming = _bookings
        .where((item) =>
            item.userId == record.userId &&
            item.courseId == record.courseId &&
            (item.isPending || item.isConfirmed))
        .toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        return a.time.compareTo(b.time);
      });
    if (upcoming.isEmpty) return const SizedBox.shrink();
    final shown = upcoming;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, '수업 목록'),
          style: TextStyle(
            fontFamily: 'NotoSansKR',
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Palette.grey700,
          ),
        ),
        const SizedBox(height: 6),
        ...shown.map((booking) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${EnrollmentService.formatBookingDate(booking.date)} · ${EnrollmentService.formatBookingTime(booking.time)}'
                  '${booking.nativeTeacherName.trim().isEmpty ? '' : ' · ${booking.nativeTeacherName.trim()}'}',
                  style: TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontSize: 12,
                    color: Palette.grey700,
                  ),
                ),
                TextButton(
                  onPressed: () => _replaceBookingTeacher(record, booking),
                  child: Text(
                    tr(context, '강사 교체'),
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                      color: Palette.secondaryDark,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _promptOwnerReschedule(booking),
                  child: Text(
                    tr(context, '다른 요일·시간으로 변경'),
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                      color: Palette.secondaryDark,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Future<void> _promptOwnerReschedule(WeekBooking booking) async {
    if (!_isOwner) return;
    DateTime? pickedDate = EnrollmentService.dateOnly(booking.date);
    String pickedTime = booking.time;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            final openTimes =
                List<String>.from(EnrollmentService.bookingTimeSlots);
            if (!openTimes.contains(pickedTime) && openTimes.isNotEmpty) {
              pickedTime = openTimes.first;
            }
            return AlertDialog(
              title: Text(
                tr(context, '시간 변경'),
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
                        color: Palette.grey700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(context, '날짜를 바꾸면 다른 요일로도 옮길 수 있습니다.'),
                      style: TextStyle(
                        fontFamily: 'NotoSansKR',
                        fontSize: 12,
                        color: Palette.grey600,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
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
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(
                        EnrollmentService.formatBookingDate(pickedDate!),
                        style: TextStyle(fontFamily: 'NotoSansKR'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue:
                          openTimes.contains(pickedTime) ? pickedTime : null,
                      decoration: InputDecoration(
                        labelText: tr(context, '새 시간'),
                        border: const OutlineInputBorder(),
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
                  child: Text(tr(context, '시간 바꾸기')),
                ),
              ],
            );
          },
        );
      },
    );
    if (ok != true || pickedDate == null || !mounted) return;
    final error = await EnrollmentService.adminRescheduleBooking(
      current: booking,
      date: pickedDate!,
      time: pickedTime,
    );
    if (!mounted) return;
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, '수업 시간을 바꿨습니다.'));
    await _load();
  }

  Widget _paymentTile(PaymentOrder payment) {
    final color = payment.status == 'paid'
        ? Palette.success
        : (payment.status == 'failed' ? Palette.danger : Palette.grey600);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        title: Text(
          payment.courseTitle.isEmpty ? payment.orderId : payment.courseTitle,
          style: TextStyle(
              fontFamily: "NotoSansKR",
              fontWeight: FontWeight.bold,
              fontSize: 13),
        ),
        subtitle: Text(
          tf(context, '{p0} · 화상 {p1}회 · {p2}\n주문 {p3}\n생성 {p4}{p5}{p6}{p7}', {'p0': payment.amountLabel, 'p1': payment.totalSessions, 'p2': payment.statusLabel, 'p3': payment.orderId, 'p4': _formatDateTime(payment.createdAt), 'p5': payment.paidAt != null ? tf(context, ' · 결제 {p0}', {'p0': _formatDateTime(payment.paidAt)}): '', 'p6': payment.nativeTeacherName.isNotEmpty ? tf(context, '\n강사 {p0}', {'p0': payment.nativeTeacherName}): '', 'p7': payment.method != null && payment.method!.isNotEmpty ? tf(context, '\n수단 {p0}', {'p0': payment.method}): ''}),
          style: TextStyle(
              fontFamily: "NotoSansKR",
              fontSize: 12,
              height: 1.45,
              color: Palette.grey600),
        ),
        isThreeLine: true,
        trailing: Text(payment.statusLabel,
            style: TextStyle(
                fontFamily: "NotoSansKR",
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color)),
      ),
    );
  }

  Future<void> _assignTeacher() async {
    if (!_isOwner) {
      _toast(tr(context, '메인 관리자만 강사를 배정할 수 있습니다.'), error: true);
      return;
    }
    final teachers = await AuthService.listTeachers();
    if (!mounted) return;
    final activeTeachers = teachers
        .where((t) => (t['uid']?.toString() ?? '').isNotEmpty)
        .toList();
    String selectedTeacherId = _member['teacherId']?.toString() ?? '';
    final activeIds = {
      for (final t in activeTeachers) t['uid']?.toString() ?? '',
    };
    if (selectedTeacherId.isNotEmpty && !activeIds.contains(selectedTeacherId)) {
      selectedTeacherId = '';
    }
    final currentTeacherId = selectedTeacherId;
    const moveConfirmed = true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr(context, '강사 배정'), style: TextStyle(fontFamily: 'Jalnan')),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${AuthService.profileDisplayName(_member)} (${_member['email'] ?? ''})',
                  style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 13),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey('assign-teacher-$selectedTeacherId'),
                  initialValue:
                      selectedTeacherId.isEmpty ? '' : selectedTeacherId,
                  decoration: InputDecoration(
                    labelText: tr(context, '담당 강사'),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(tr(context, '배정 없음'),
                          style: TextStyle(fontFamily: 'NotoSansKR')),
                    ),
                    ...activeTeachers.map((t) {
                      final uid = t['uid']?.toString() ?? '';
                      final name = (t['name']?.toString() ?? '').trim();
                      final email = (t['email']?.toString() ?? '').trim();
                      final label = name.isNotEmpty
                          ? (email.isNotEmpty ? '$name ($email)' : name)
                          : (email.isNotEmpty ? email : uid);
                      return DropdownMenuItem(
                        value: uid,
                        child: Text(label,
                            style: TextStyle(
                                fontFamily: 'NotoSansKR', fontSize: 13)),
                      );
                    }),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => selectedTeacherId = v ?? ''),
                ),
                if (selectedTeacherId != currentTeacherId) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr(context, '이 수강생의 아직 진행하지 않은 수업이 선택한 강사에게 옮겨집니다. 이미 진행된 회차는 이전 강사에게 남습니다.'),
                    style: TextStyle(
                        fontFamily: 'NotoSansKR', fontSize: 12),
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
              onPressed: () async {
                final error = await AuthService.assignMemberToTeacher(
                  memberId: _uid,
                  teacherId: selectedTeacherId,
                  moveConfirmed: moveConfirmed,
                );
                if (!mounted) return;
                if (error != null) {
                  _toast(error, error: true);
                  return;
                }
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: Text(tr(context, '저장')),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      _toast(tr(context, '회원-강사 배정이 저장되었습니다.'));
      await _load();
    }
  }

  Future<void> _showAssignDialog() async {
    final email = _member['email']?.toString().trim() ?? '';
    if (email.isEmpty) {
      _toast(tr(context, '이메일 없는 회원은 수동 배정할 수 없습니다.'), error: true);
      return;
    }
    OnlineCourse selectedCourse = OnlineCourse.catalog.first;
    final sessionsController = TextEditingController(text: '8');
    var assignedTotal = 0;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr(context, "수업 배정"), style: TextStyle(fontFamily: "Jalnan")),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<OnlineCourse>(
                  initialValue: selectedCourse,
                  isExpanded: true,
                  decoration:  InputDecoration(
                      labelText: tr(context, '과정'), border: OutlineInputBorder()),
                  items: OnlineCourse.catalog
                      .map((course) => DropdownMenuItem(
                            value: course,
                            child: Text(course.assignMenuLabel,
                                style: TextStyle(fontFamily: "NotoSansKR"),
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() {
                        selectedCourse = value;
                        if (value.fixedSpeakingPrice) {
                          sessionsController.text = '${value.defaultSessions}';
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: sessionsController,
                  keyboardType: TextInputType.number,
                  decoration:  InputDecoration(
                    labelText: tr(context, '전체 화상수업 횟수'),
                    suffixText: tr(context, '회'),
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tr(context, "닫기"))),
            ElevatedButton(
              onPressed: () async {
                final total = int.tryParse(sessionsController.text.trim()) ?? 0;
                assignedTotal = total;
                final error = await EnrollmentService.assignCourseByEmail(
                  email: email,
                  courseId: selectedCourse.id,
                  totalSessions: total,
                );
                if (!mounted) return;
                if (error != null) {
                  _toast(error, error: true);
                  return;
                }
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: Text(tr(context, "배정하기")),
            ),
          ],
        ),
      ),
    );
    sessionsController.dispose();
    if (saved == true) {
      _toast(tr(context, '수업이 배정되었습니다.'));
      if (selectedCourse.fixedSpeakingPrice && _isOwner) {
        final timed = await _openFixedSchedule(
          userId: _uid,
          email: email,
          memberName: AuthService.profileDisplayName(_member),
          phone: _member['phone']?.toString() ?? '',
          preferredTeacherUid: _member['teacherId']?.toString() ?? '',
          course: selectedCourse,
          totalSessions: assignedTotal,
        );
        if (timed) _toast(tr(context, '수업 시간을 넣었습니다.'));
      }
      await _load();
    }
  }

  Future<void> _offerFixedSchedule(EnrollmentRecord record) async {
    final course = record.course;
    if (course == null) return;
    final timed = await _openFixedSchedule(
      userId: record.userId,
      email: record.email,
      memberName: record.memberName,
      phone: _member['phone']?.toString() ?? '',
      preferredTeacherUid: record.nativeTeacherUid.isNotEmpty
          ? record.nativeTeacherUid
          : (_member['teacherId']?.toString() ?? ''),
      course: course,
      totalSessions: record.totalSessions,
    );
    if (!mounted || !timed) return;
    _toast(tr(context, '수업 시간을 넣었습니다.'));
    await _load();
  }

  Future<bool> _openFixedSchedule({
    required String userId,
    required String email,
    required String memberName,
    required String phone,
    required String preferredTeacherUid,
    required OnlineCourse course,
    required int totalSessions,
  }) {
    return AdminFixedScheduleDialog.open(
      context,
      userId: userId,
      email: email,
      memberName: memberName,
      phone: phone,
      preferredTeacherUid: preferredTeacherUid,
      course: course,
      totalSessions: totalSessions,
    );
  }

  Future<void> _showEditDialog(EnrollmentRecord record) async {
    OnlineCourse selectedCourse = record.course ?? OnlineCourse.catalog.first;
    final sessionsController = TextEditingController(
        text: record.totalSessions > 0 ? '${record.totalSessions}' : '8');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr(context, "배정 변경"), style: TextStyle(fontFamily: "Jalnan")),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<OnlineCourse>(
                  initialValue: selectedCourse,
                  isExpanded: true,
                  decoration:  InputDecoration(
                      labelText: tr(context, '과정'), border: OutlineInputBorder()),
                  items: OnlineCourse.catalog
                      .map((course) => DropdownMenuItem(
                            value: course,
                            child: Text(course.assignMenuLabel,
                                style: TextStyle(fontFamily: "NotoSansKR"),
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedCourse = value);
                    }
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: sessionsController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr(context, '전체 화상수업 횟수'),
                    suffixText: tr(context, '회'),
                    helperText: selectedCourse.id == record.courseId
                        ? tr(context, '같은 과정이면 현재 진행 횟수를 유지합니다.'): tr(context, '과정을 변경하면 진행 횟수가 0회로 초기화됩니다.'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tr(context, "닫기"))),
            ElevatedButton(
              onPressed: () async {
                final total = int.tryParse(sessionsController.text.trim()) ?? 0;
                final error = await EnrollmentService.updateEnrollment(
                  enrollmentId: record.id,
                  userId: record.userId,
                  currentCourseId: record.courseId,
                  courseId: selectedCourse.id,
                  totalSessions: total,
                );
                if (!mounted) return;
                if (error != null) {
                  _toast(error, error: true);
                  return;
                }
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: Text(tr(context, "변경 저장")),
            ),
          ],
        ),
      ),
    );
    sessionsController.dispose();
    if (saved == true) {
      _toast(tr(context, '배정 정보가 변경되었습니다.'));
      await _load();
    }
  }

  Future<void> _showPaymentDialog(EnrollmentRecord record) async {
    var isPaid = record.isPaid;
    final amountController = TextEditingController(
        text: record.paidAmount > 0 ? '${record.paidAmount}' : '');
    final noteController = TextEditingController(text: record.paymentNote);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr(context, "결제 정보"), style: TextStyle(fontFamily: "Jalnan")),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title:
                      Text(tr(context, "결제 완료"), style: TextStyle(fontFamily: "NotoSansKR")),
                  value: isPaid,
                  onChanged: (value) => setDialogState(() => isPaid = value),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  decoration:  InputDecoration(
                    labelText: tr(context, '결제 금액'),
                    suffixText: tr(context, '원'),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  maxLines: 2,
                  decoration:  InputDecoration(
                    labelText: tr(context, '메모 (예: 계좌이체 / 카드)'),
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tr(context, "닫기"))),
            ElevatedButton(
              onPressed: () async {
                final amount = int.tryParse(amountController.text.trim()) ?? 0;
                final error = await EnrollmentService.updatePaymentInfo(
                  enrollmentId: record.id,
                  isPaid: isPaid,
                  paidAmount: amount,
                  paymentNote: noteController.text.trim(),
                );
                if (!mounted) return;
                if (error != null) {
                  _toast(error, error: true);
                  return;
                }
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: Text(tr(context, "저장")),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    noteController.dispose();
    if (saved == true) {
      _toast(tr(context, '결제 정보가 저장되었습니다.'));
      await _load();
    }
  }

  Future<void> _replaceEnrollmentTeacher(EnrollmentRecord record) async {
    if (!_isOwner) return;
    final saved = await AdminTeacherReplaceDialog.show(
      context,
      enrollmentId: record.id,
      userId: record.userId,
      courseId: record.courseId,
      currentTeacherId: record.nativeTeacherUid,
      title: record.course?.title ?? record.courseId,
    );
    if (!saved || !mounted) return;
    await _load();
  }

  Future<void> _replaceBookingTeacher(
    EnrollmentRecord record,
    WeekBooking booking,
  ) async {
    if (!_isOwner) return;
    final saved = await AdminTeacherReplaceDialog.show(
      context,
      enrollmentId: record.id,
      userId: record.userId,
      courseId: record.courseId,
      currentTeacherId: booking.teacherId.isNotEmpty
          ? booking.teacherId
          : booking.nativeTeacherUid,
      bookingId: booking.id,
      title: '${EnrollmentService.formatBookingDate(booking.date)} ${EnrollmentService.formatBookingTime(booking.time)}',
    );
    if (!saved || !mounted) return;
    await _load();
  }

  Future<void> _cancelEnrollment(EnrollmentRecord record) async {
    if (!_isOwner) {
      _toast(tr(context, '메인 관리자만 배정을 취소할 수 있습니다.'), error: true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(context, "배정 취소")),
        content: Text(tr(context, "이 배정을 취소하면 수강 기록과 수업 일정이 모두 삭제됩니다. 같은 프로그램을 다시 배정할 수 있습니다. 결제 내역은 남습니다.")),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr(context, "아니요"))),
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr(context, "배정 취소"), style: TextStyle(color: Palette.danger))),
        ],
      ),
    );
    if (confirmed != true) return;
    final error = await EnrollmentService.removeEnrollment(record.id);
    if (error != null) {
      _toast(error, error: true);
      return;
    }
    _toast(tr(context, '배정을 삭제했습니다. 같은 프로그램을 다시 배정할 수 있습니다.'));
    await _load();
  }

  String _formatDateTime(DateTime? dt, {bool dateOnly = false}) {
    if (dt == null) return '-';
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${dt.year}.${two(dt.month)}.${two(dt.day)}';
    if (dateOnly) return date;
    return '$date ${two(dt.hour)}:${two(dt.minute)}';
  }

  String _formatWon(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return tf(context, '{p0}원', {'p0': buf.toString()});
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
