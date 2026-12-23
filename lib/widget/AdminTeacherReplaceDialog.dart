import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/Palette.dart';

/// 메인 관리자가 한 수강 배정 또는 수업 회차의 강사를 바로 바꾼다.
class AdminTeacherReplaceDialog extends StatefulWidget {
  final String enrollmentId;
  final String userId;
  final String courseId;
  final String currentTeacherId;
  final String? bookingId;
  final String title;

  const AdminTeacherReplaceDialog({
    super.key,
    required this.enrollmentId,
    required this.userId,
    required this.courseId,
    required this.currentTeacherId,
    this.bookingId,
    this.title = '',
  });

  /// 바뀌었으면 true.
  static Future<bool> show(
    BuildContext context, {
    required String enrollmentId,
    required String userId,
    required String courseId,
    required String currentTeacherId,
    String? bookingId,
    String title = '',
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => AdminTeacherReplaceDialog(
        enrollmentId: enrollmentId,
        userId: userId,
        courseId: courseId,
        currentTeacherId: currentTeacherId,
        bookingId: bookingId,
        title: title,
      ),
    );
    return saved == true;
  }

  @override
  State<AdminTeacherReplaceDialog> createState() =>
      _AdminTeacherReplaceDialogState();
}

class _AdminTeacherReplaceDialogState extends State<AdminTeacherReplaceDialog> {
  bool _loading = true;
  bool _saving = false;
  String _error = '';
  String _selectedTeacherId = '';
  bool _allLessons = true;
  List<Map<String, dynamic>> _teachers = [];
  List<WeekBooking> _bookings = [];
  final Set<String> _selectedBookings = {};
  Set<String> _conducted = {};

  bool get _singleLesson => (widget.bookingId ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    _selectedTeacherId = widget.currentTeacherId;
    _allLessons = !_singleLesson;
    if (_singleLesson) _selectedBookings.add(widget.bookingId!);
    _load();
  }

  Future<void> _load() async {
    try {
      final teachers = await AuthService.listTeachers();
      final bookings = await EnrollmentService.weekBookingsForUser(widget.userId);
      final conducted = await AuthService.conductedBookingIds(widget.userId);
      final lessons = bookings
          .where((booking) =>
              booking.courseId == widget.courseId &&
              (booking.isPending || booking.isConfirmed))
          .toList()
        ..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          if (byDate != 0) return byDate;
          return a.time.compareTo(b.time);
        });
      if (!mounted) return;
      setState(() {
        _teachers = teachers
            .where((teacher) => (teacher['uid']?.toString() ?? '').isNotEmpty)
            .toList();
        _bookings = lessons;
        _conducted = conducted;
        if (_selectedTeacherId.isNotEmpty &&
            !_teachers.any((teacher) =>
                teacher['uid']?.toString() == _selectedTeacherId)) {
          _selectedTeacherId = '';
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '강사 목록을 불러오지 못했습니다.';
      });
    }
  }

  String _teacherLabel(Map<String, dynamic> teacher) {
    final uid = teacher['uid']?.toString() ?? '';
    final name = (teacher['name']?.toString() ?? '').trim();
    final email = (teacher['email']?.toString() ?? '').trim();
    final inactive = teacher['isActive'] == false;
    final base = name.isNotEmpty
        ? (email.isNotEmpty ? '$name ($email)' : name)
        : (email.isNotEmpty ? email : uid);
    return inactive ? '$base · ${tr(context, '비활성')}' : base;
  }

  String _bookingTeacher(WeekBooking booking) {
    final name = booking.nativeTeacherName.trim().isNotEmpty
        ? booking.nativeTeacherName.trim()
        : booking.assignedTeacherName.trim();
    return name.isEmpty ? tr(context, '미배정') : name;
  }

  Future<void> _save() async {
    if (_singleLesson && _conducted.contains(widget.bookingId)) {
      setState(() => _error = '이미 진행된 회차는 진행한 강사에게 남습니다.');
      return;
    }
    if (_selectedTeacherId.isEmpty) {
      setState(() => _error = '교체할 강사를 선택해 주세요.');
      return;
    }
    if (!_allLessons) {
      _selectedBookings.removeWhere(_conducted.contains);
    }
    if (!_allLessons && _selectedBookings.isEmpty) {
      setState(() => _error = '강사를 바꿀 수업을 선택해 주세요.');
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    final AdminTeacherReplaceResult result;
    if (_singleLesson) {
      result = await AuthService.replaceBookingTeacher(
        bookingId: widget.bookingId!,
        teacherId: _selectedTeacherId,
      );
    } else {
      result = await AuthService.replaceEnrollmentTeacher(
        enrollmentId: widget.enrollmentId,
        teacherId: _selectedTeacherId,
        bookingIds: _allLessons ? const {} : Set<String>.from(_selectedBookings),
      );
    }
    if (!mounted) return;
    if (result.error != null) {
      setState(() {
        _saving = false;
        _error = result.error!;
      });
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    final messages = <String>[
      if (result.conflicts > 0)
        tf(context, '강사를 교체했습니다. {p0}회차는 새 강사의 같은 시간에 다른 수업이 있어 시간 칸은 겹친 상태입니다.', {
          'p0': result.conflicts,
        })
      else
        tr(context, '강사를 교체했습니다.'),
      if (result.kept > 0)
        tf(context, '이미 진행된 {p0}회차는 이전 강사에게 남겼습니다.', {
          'p0': result.kept,
        }),
    ];
    Navigator.pop(context, true);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          messages.join(' '),
          style: const TextStyle(fontFamily: 'NotoSansKR'),
        ),
        backgroundColor:
            result.conflicts > 0 ? Palette.warning : Palette.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final heading = widget.title.trim().isEmpty
        ? tr(context, '강사 교체')
        : tf(context, '강사 교체 · {p0}', {'p0': widget.title});
    return AlertDialog(
      title: Text(heading, style: const TextStyle(fontFamily: 'Jalnan')),
      content: SizedBox(
        width: 460,
        child: _loading
            ? const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, '이미 진행된 회차는 진행한 강사에게 남고, 아직 진행하지 않은 수업만 새 강사에게 옮겨집니다.'),
                      style: const TextStyle(
                        fontFamily: 'NotoSansKR',
                        fontSize: 13,
                      ),
                    ),
                    if (_singleLesson && _conducted.contains(widget.bookingId)) ...[
                      const SizedBox(height: 8),
                      Text(
                        tr(context, '이미 진행된 회차는 진행한 강사에게 남습니다.'),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Palette.warning,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey('replace-teacher-$_selectedTeacherId'),
                      initialValue:
                          _selectedTeacherId.isEmpty ? null : _selectedTeacherId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: tr(context, '새 강사'),
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final teacher in _teachers)
                          DropdownMenuItem(
                            value: teacher['uid']?.toString() ?? '',
                            child: Text(
                              _teacherLabel(teacher),
                              style: const TextStyle(
                                fontFamily: 'NotoSansKR',
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(
                                () => _selectedTeacherId = value ?? '',
                              ),
                    ),
                    if (!_singleLesson) ...[
                      const SizedBox(height: 12),
                      RadioGroup<bool>(
                        groupValue: _allLessons,
                        onChanged: (value) {
                          if (_saving || value == null) return;
                          setState(() => _allLessons = value);
                        },
                        child: Column(
                          children: [
                            RadioListTile<bool>(
                              contentPadding: EdgeInsets.zero,
                              value: true,
                              title: Text(
                                tr(context, '이 프로그램의 남은 수업 모두'),
                                style: const TextStyle(fontFamily: 'NotoSansKR'),
                              ),
                            ),
                            RadioListTile<bool>(
                              contentPadding: EdgeInsets.zero,
                              value: false,
                              title: Text(
                                tr(context, '선택한 수업만'),
                                style: const TextStyle(fontFamily: 'NotoSansKR'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_allLessons)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: _bookings.isEmpty
                              ? Text(
                                  tr(context, '바꿀 수업이 없습니다.'),
                                  style: const TextStyle(
                                    fontFamily: 'NotoSansKR',
                                    fontSize: 13,
                                  ),
                                )
                              : ListView(
                                  shrinkWrap: true,
                                  children: [
                                    for (final booking in _bookings)
                                      CheckboxListTile(
                                        contentPadding: EdgeInsets.zero,
                                        value: _selectedBookings
                                            .contains(booking.id),
                                        onChanged: _saving ||
                                                _conducted.contains(booking.id)
                                            ? null
                                            : (checked) {
                                                setState(() {
                                                  if (checked == true) {
                                                    _selectedBookings
                                                        .add(booking.id);
                                                  } else {
                                                    _selectedBookings
                                                        .remove(booking.id);
                                                  }
                                                });
                                              },
                                        title: Text(
                                          '${booking.weekNumber > 0 ? '${booking.weekNumber}회차 · ' : ''}${EnrollmentService.formatBookingDate(booking.date)} ${EnrollmentService.formatBookingTime(booking.time)}',
                                          style: const TextStyle(
                                            fontFamily: 'NotoSansKR',
                                            fontSize: 13,
                                          ),
                                        ),
                                        subtitle: Text(
                                          _conducted.contains(booking.id)
                                              ? tf(context, '{p0} · 이미 진행된 회차', {
                                                  'p0': _bookingTeacher(booking),
                                                })
                                              : _bookingTeacher(booking),
                                          style: const TextStyle(
                                            fontFamily: 'NotoSansKR',
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                    ],
                    if (_error.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        tr(context, _error),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 13,
                          color: Palette.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: Text(tr(context, '닫기')),
        ),
        ElevatedButton(
          onPressed: _loading ||
                  _saving ||
                  (_singleLesson && _conducted.contains(widget.bookingId))
              ? null
              : _save,
          child: Text(tr(context, '강사 교체')),
        ),
      ],
    );
  }
}
