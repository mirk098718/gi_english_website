import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:gi_english_website/util/NoticeImages.dart';
import 'package:gi_english_website/util/notice_image_prepare.dart';
import 'package:gi_english_website/class/JuniorLevel.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/class/TeacherClassBands.dart';
import 'package:gi_english_website/class/OnlineNativeTeacher.dart';
import 'package:gi_english_website/class/OnlinePlan.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/FixedWeeklySchedule.dart';
import 'package:gi_english_website/util/PhoneUtil.dart';
import 'package:gi_english_website/util/TeacherScheduleService.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';

/// 온라인 프로그램 수강 정보(결제/배정)와 강의 자료를 다루는 서비스.
///
/// Firestore 구조
/// - members/{uid} : { email, name, phone, isActive, teacherId }
/// - enrollments/{docId} : {
///     userId, email, memberName, courseId, isActive,
///     totalSessions, completedSessions, remainingSessions,
///     isPaid, paidAmount, paidAt, paymentNote,
///     nativeTeacherId, nativeTeacherName,
///     expiresAt, createdAt, lastSessionAt
///   }
/// - online_courses/{courseId} : { meetingUrl, updatedAt }
/// - online_lessons/{docId} : { courseId, title, description, videoUrl, order, createdAt }
/// - online_weeks/{docId} : {
///     courseId, weekNumber, title, description, videoUrl,
///     problemLinks: [{ title, url }],
///     checklistItems: [{ id, label }],
///     createdAt, updatedAt
///   }
/// - enrollments/{id}/session_logs/{logId} : { delta, completedAfter, totalSessions, adminName, createdAt }
/// - enrollments/{id}/week_progress/{weekId} : {
///     checkedItemIds, weekNumber, weekTitle, videoUrl,
///     problemLinks: [{ title, url }], updatedAt
///   }
/// - week_bookings/{docId} : {
///     userId, memberName, courseId, weekId, weekNumber,
///     date, time, status, teacherId, createdAt, confirmedAt, confirmedBy
///   }
class EnrollmentService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FirebaseStorage _storage = FirebaseStorage.instance;

  /// 화상수업 링크가 따로 등록되지 않은 경우 사용하는 기본 Jitsi 회의실.
  static const String _jitsiBaseUrl = 'https://meet.jit.si';

  /// 관리자 강사 배정(members.teacherId)과 결제 시 선택한 강사를 수강 기록에 합친다.
  static void _applyAssignedTeacher(
    Map<String, dynamic> data,
    Map<String, dynamic>? member,
  ) {
    final memberTeacherId = member?['teacherId']?.toString() ?? '';
    final memberUid = member?['nativeTeacherUid']?.toString() ?? '';
    final enrollmentUid = data['nativeTeacherUid']?.toString() ?? '';

    var uid = memberTeacherId;
    if (uid.isEmpty) uid = enrollmentUid;
    if (uid.isEmpty) uid = memberUid;

    var profileId = data['nativeTeacherId']?.toString() ?? '';
    if (profileId.isEmpty) {
      profileId = member?['nativeTeacherId']?.toString() ?? '';
    }
    var name = data['nativeTeacherName']?.toString() ?? '';
    if (name.isEmpty) {
      name = member?['nativeTeacherName']?.toString() ?? '';
    }

    if (OnlineNativeTeacher.isDummyProfile(profileId) && uid.isNotEmpty) {
      profileId = '';
    }

    final assigned = OnlineNativeTeacher.findAssigned(
      profileId: profileId,
      accountUid: uid,
    );
    if (assigned != null) {
      final resolved =
          assigned.accountUid.isNotEmpty ? assigned.accountUid : uid;
      data['nativeTeacherId'] = assigned.id;
      data['nativeTeacherName'] = assigned.name;
      data['nativeTeacherUid'] = resolved;
      if (resolved.isNotEmpty) data['teacherId'] = resolved;
      return;
    }

    if (uid.isNotEmpty) {
      data['nativeTeacherUid'] = uid;
      data['teacherId'] = uid;
    }
    if (profileId.isNotEmpty &&
        !OnlineNativeTeacher.isDummyProfile(profileId)) {
      data['nativeTeacherId'] = profileId;
    }
    if (name.isNotEmpty) data['nativeTeacherName'] = name;
  }

  /// 1주차에 기본으로 넣는 실험 인강. 선생님이 따로 등록하지 않아도 모든 과정에 보인다.
  static const String defaultWeek1VideoUrl = 'https://youtu.be/C4Dr_beoGoc';

  static const String beginnerCourseId = 'beginner_phonics';
  static const String basicCourseId = 'basic_grammar_speaking';
  static const String intermediateCourseId = 'intermediate_grammar_speaking';
  static const String businessCourseId = 'business_english';
  static const String advancedCourseId = 'advanced_premium_speaking';

  /// 왕초보 과정에 연결된 인강. 회차 번호와 강의 순서가 같다.
  static const List<CatalogLesson> beginnerLessons = [
    CatalogLesson(
      order: 1,
      title: '1강',
      videoUrl: 'https://youtu.be/UMTr9cXimZM',
      problemTitle: '1강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson1-quiz.html',
    ),
    CatalogLesson(
      order: 2,
      title: '2강',
      videoUrl: 'https://youtu.be/ikDXCNb66Yo',
      problemTitle: '2강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson02-quiz.html',
    ),
    CatalogLesson(
      order: 3,
      title: '3강',
      videoUrl: 'https://youtu.be/mHrkwI56dVw',
      problemTitle: '3강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson3-quiz.html',
    ),
    CatalogLesson(
      order: 4,
      title: '4강',
      videoUrl: 'https://youtu.be/6oYf9w2g-DQ',
      problemTitle: '4강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson4-quiz.html',
    ),
    CatalogLesson(
      order: 5,
      title: '5강',
      videoUrl: '',
      problemTitle: '5강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson5-quiz.html',
    ),
    CatalogLesson(
      order: 6,
      title: '6강',
      videoUrl: '',
      problemTitle: '6강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson6-quiz.html',
    ),
    CatalogLesson(
      order: 7,
      title: '7강',
      videoUrl: '',
      problemTitle: '7강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson7-quiz.html',
    ),
    CatalogLesson(
      order: 8,
      title: '8강',
      videoUrl: '',
      problemTitle: '8강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson8-quiz.html',
    ),
    CatalogLesson(
      order: 9,
      title: '9강',
      videoUrl: '',
      problemTitle: '9강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson9-quiz.html',
    ),
    CatalogLesson(
      order: 10,
      title: '10강',
      videoUrl: '',
      problemTitle: '10강 연습문제',
      problemUrl: '/quizzes/gleam-level1-lesson10-quiz.html',
    ),
  ];

  /// 중급영어 과정에 연결된 인강.
  static const List<CatalogLesson> intermediateLessons = [
    CatalogLesson(
      order: 1,
      title: '1강',
      videoUrl: 'https://youtu.be/Wnp7FbT_AZ0',
      problemTitle: '1강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson1-quiz.html',
    ),
    CatalogLesson(
      order: 2,
      title: '2강',
      videoUrl: 'https://youtu.be/ycjiMoPOpy8',
      problemTitle: '2강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson2-quiz.html',
    ),
    CatalogLesson(
      order: 3,
      title: '3강',
      videoUrl: '',
      problemTitle: '3강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson3-quiz.html',
    ),
    CatalogLesson(
      order: 4,
      title: '4강',
      videoUrl: '',
      problemTitle: '4강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson4-quiz.html',
    ),
    CatalogLesson(
      order: 5,
      title: '5강',
      videoUrl: '',
      problemTitle: '5강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson5-quiz.html',
    ),
    CatalogLesson(
      order: 6,
      title: '6강',
      videoUrl: '',
      problemTitle: '6강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson6-quiz.html',
    ),
    CatalogLesson(
      order: 7,
      title: '7강',
      videoUrl: '',
      problemTitle: '7강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson7-quiz.html',
    ),
    CatalogLesson(
      order: 8,
      title: '8강',
      videoUrl: '',
      problemTitle: '8강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson8-quiz.html',
    ),
    CatalogLesson(
      order: 9,
      title: '9강',
      videoUrl: '',
      problemTitle: '9강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson9-quiz.html',
    ),
    CatalogLesson(
      order: 10,
      title: '10강',
      videoUrl: '',
      problemTitle: '10강 연습문제',
      problemUrl: '/quizzes/gleam-level3-lesson10-quiz.html',
    ),
  ];

  /// 기초영어 과정에 연결된 연습문제. 인강은 아직 없다.
  static const List<CatalogLesson> basicLessons = [
    CatalogLesson(
      order: 1,
      title: '1강',
      videoUrl: '',
      problemTitle: '1강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson1-quiz.html',
    ),
    CatalogLesson(
      order: 2,
      title: '2강',
      videoUrl: '',
      problemTitle: '2강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson2-quiz.html',
    ),
    CatalogLesson(
      order: 3,
      title: '3강',
      videoUrl: '',
      problemTitle: '3강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson3-quiz.html',
    ),
    CatalogLesson(
      order: 4,
      title: '4강',
      videoUrl: '',
      problemTitle: '4강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson4-quiz.html',
    ),
    CatalogLesson(
      order: 5,
      title: '5강',
      videoUrl: '',
      problemTitle: '5강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson5-quiz.html',
    ),
    CatalogLesson(
      order: 6,
      title: '6강',
      videoUrl: '',
      problemTitle: '6강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson6-quiz.html',
    ),
    CatalogLesson(
      order: 7,
      title: '7강',
      videoUrl: '',
      problemTitle: '7강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson7-quiz.html',
    ),
    CatalogLesson(
      order: 8,
      title: '8강',
      videoUrl: '',
      problemTitle: '8강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson8-quiz.html',
    ),
    CatalogLesson(
      order: 9,
      title: '9강',
      videoUrl: '',
      problemTitle: '9강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson9-quiz.html',
    ),
    CatalogLesson(
      order: 10,
      title: '10강',
      videoUrl: '',
      problemTitle: '10강 연습문제',
      problemUrl: '/quizzes/gleam-level2-lesson10-quiz.html',
    ),
  ];

  /// 고급영어 과정에 연결된 연습문제. 인강은 아직 없다.
  static const List<CatalogLesson> advancedLessons = [
    CatalogLesson(
      order: 1,
      title: '1강',
      videoUrl: '',
      problemTitle: '1강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson1-quiz.html',
    ),
    CatalogLesson(
      order: 2,
      title: '2강',
      videoUrl: '',
      problemTitle: '2강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson2-quiz.html',
    ),
    CatalogLesson(
      order: 3,
      title: '3강',
      videoUrl: '',
      problemTitle: '3강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson3-quiz.html',
    ),
    CatalogLesson(
      order: 4,
      title: '4강',
      videoUrl: '',
      problemTitle: '4강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson4-quiz.html',
    ),
    CatalogLesson(
      order: 5,
      title: '5강',
      videoUrl: '',
      problemTitle: '5강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson5-quiz.html',
    ),
    CatalogLesson(
      order: 6,
      title: '6강',
      videoUrl: '',
      problemTitle: '6강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson6-quiz.html',
    ),
    CatalogLesson(
      order: 7,
      title: '7강',
      videoUrl: '',
      problemTitle: '7강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson7-quiz.html',
    ),
    CatalogLesson(
      order: 8,
      title: '8강',
      videoUrl: '',
      problemTitle: '8강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson8-quiz.html',
    ),
    CatalogLesson(
      order: 9,
      title: '9강',
      videoUrl: '',
      problemTitle: '9강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson9-quiz.html',
    ),
    CatalogLesson(
      order: 10,
      title: '10강',
      videoUrl: '',
      problemTitle: '10강 연습문제',
      problemUrl: '/quizzes/gleam-level5-lesson10-quiz.html',
    ),
  ];

  /// 실전 비즈니스 영어 과정에 연결된 연습문제. 인강은 아직 없다.
  static const List<CatalogLesson> businessLessons = [
    CatalogLesson(
      order: 1,
      title: '1강',
      videoUrl: '',
      problemTitle: '1강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson1-quiz.html',
    ),
    CatalogLesson(
      order: 2,
      title: '2강',
      videoUrl: '',
      problemTitle: '2강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson2-quiz.html',
    ),
    CatalogLesson(
      order: 3,
      title: '3강',
      videoUrl: '',
      problemTitle: '3강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson3-quiz.html',
    ),
    CatalogLesson(
      order: 4,
      title: '4강',
      videoUrl: '',
      problemTitle: '4강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson4-quiz.html',
    ),
    CatalogLesson(
      order: 5,
      title: '5강',
      videoUrl: '',
      problemTitle: '5강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson5-quiz.html',
    ),
    CatalogLesson(
      order: 6,
      title: '6강',
      videoUrl: '',
      problemTitle: '6강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson6-quiz.html',
    ),
    CatalogLesson(
      order: 7,
      title: '7강',
      videoUrl: '',
      problemTitle: '7강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson7-quiz.html',
    ),
    CatalogLesson(
      order: 8,
      title: '8강',
      videoUrl: '',
      problemTitle: '8강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson8-quiz.html',
    ),
    CatalogLesson(
      order: 9,
      title: '9강',
      videoUrl: '',
      problemTitle: '9강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson9-quiz.html',
    ),
    CatalogLesson(
      order: 10,
      title: '10강',
      videoUrl: '',
      problemTitle: '10강 연습문제',
      problemUrl: '/quizzes/gleam-level4-lesson10-quiz.html',
    ),
  ];

  static List<CatalogLesson> catalogLessons(String courseId) {
    if (courseId == beginnerCourseId) return beginnerLessons;
    if (courseId == basicCourseId) return basicLessons;
    if (courseId == intermediateCourseId) return intermediateLessons;
    if (courseId == businessCourseId) return businessLessons;
    if (courseId == advancedCourseId) return advancedLessons;
    return const [];
  }

  static CatalogLesson? catalogLesson(String courseId, int order) {
    for (final lesson in catalogLessons(courseId)) {
      if (lesson.order == order) return lesson;
    }
    return null;
  }

  static String catalogLevelLabel(String courseId) {
    if (courseId == beginnerCourseId) return '왕초보';
    if (courseId == basicCourseId) return '기초';
    if (courseId == intermediateCourseId) return '중급';
    if (courseId == businessCourseId) return '비즈니스';
    if (courseId == advancedCourseId) return '고급';
    return '';
  }

  static String _catalogWeekDescription(
    String courseId,
    String title, {
    required bool hasVideo,
  }) {
    final level = catalogLevelLabel(courseId);
    final prefix = level.isEmpty ? '' : '$level ';
    if (!hasVideo) {
      return '$prefix$title 연습문제를 푼 뒤 체크리스트를 확인하세요.';
    }
    return '$prefix$title 인강을 시청한 뒤 체크리스트를 확인하세요.';
  }

  static const List<WeekChecklistItem> videoAndProblemChecklist = [
    WeekChecklistItem(id: 'watch_video', label: '인강 시청하기'),
    WeekChecklistItem(id: 'solve_problems', label: '문제풀이 하기'),
  ];

  static const List<WeekChecklistItem> problemOnlyChecklist = [
    WeekChecklistItem(id: 'solve_problems', label: '문제풀이 하기'),
  ];

  /// 글리머 주니어·재원생 화상의 과제 체크. 화상 예약과는 상관없다.
  static const WeekChecklistItem onlineProblemChecklist = WeekChecklistItem(
    id: 'online_problem_done',
    label: '온라인 문제풀이',
  );

  static const WeekChecklistItem workbookChecklist = WeekChecklistItem(
    id: 'workbook_done',
    label: '교재 풀이',
  );

  static const List<WeekChecklistItem> assignmentChecklists = [
    onlineProblemChecklist,
    workbookChecklist,
  ];

  static const int maxAssignmentPhotos = 8;
  static const int assignmentPhotoRetentionDays = 30;
  static const String assignmentPhotoPrefix = 'assignment-photo:';
  static final Map<String, Uint8List> _assignmentPhotoBytes = {};

  static List<WeekChecklistItem> checklistForVideo(String videoUrl) {
    if (videoUrl.trim().isEmpty) return problemOnlyChecklist;
    return videoAndProblemChecklist;
  }

  static bool weekHasVideo(OnlineWeek week) => week.videoUrl.trim().isNotEmpty;

  /// 예약 전에 체크해야 하는 항목. 영상 주소가 없으면 인강 시청은 빼 둔다.
  static List<WeekChecklistItem> requiredChecklistItems(OnlineWeek week) {
    final source = weekHasVideo(week)
        ? week.checklistItems
        : week.checklistItems.where((item) => !isVideoChecklistItem(item));
    return source.where((item) => !isAssignmentChecklistItem(item)).toList();
  }

  static String bookingChecklistHint(OnlineWeek week) {
    final items = requiredChecklistItems(week);
    final video = items.any(isVideoChecklistItem);
    final problem = items.any(isProblemChecklistItem);
    if (video && problem) {
      return '인강 시청과 문제풀이를 모두 체크해야 아래 예약이 열립니다.';
    }
    if (problem) {
      return '문제풀이를 체크하면 아래 예약이 열립니다. 이 회차에는 인강이 없습니다.';
    }
    if (video) {
      return '인강 시청을 체크하면 아래 예약이 열립니다.';
    }
    return '이 회차는 별도 체크 없이 예약할 수 있습니다.';
  }

  static String defaultWeekId(String courseId, int weekNumber) =>
      '${courseId}_week_$weekNumber';

  static OnlineWeek defaultWeek1(String courseId) {
    return defaultWeek(courseId, 1);
  }

  static bool isVideoChecklistItem(WeekChecklistItem item) {
    return item.id == 'watch_video' || item.label.contains('인강');
  }

  static bool isProblemChecklistItem(WeekChecklistItem item) {
    if (isAssignmentChecklistItem(item)) return false;
    return item.id == 'solve_problems' || item.label.contains('문제풀이');
  }

  static bool isAssignmentChecklistItem(WeekChecklistItem item) {
    return item.id == onlineProblemChecklist.id ||
        item.id == workbookChecklist.id;
  }

  /// 글리머 주니어만 온라인 문제풀이·교재 풀이 체크가 있다. 재원생 프리토킹에는 없다.
  static bool tracksAssignmentWork(String courseId) => isJuniorCourse(courseId);

  /// 결제할 때 시간이 고정된 수업의 회차. 인강·퀴즈는 없고, 주니어만 과제 체크가 있다.
  static List<OnlineWeek> speakingSessionWeeks(OnlineCourse course, int total) {
    final count = total < 1 ? 1 : total;
    final items = tracksAssignmentWork(course.id)
        ? assignmentChecklists
        : const <WeekChecklistItem>[];
    return [
      for (var n = 1; n <= count; n++)
        OnlineWeek(
          id: 'native_speaking_session_$n',
          courseId: course.id,
          weekNumber: n,
          title: '$n회 회화',
          description: '원어민과 1:1로 말하는 회화 수업입니다.',
          videoUrl: '',
          checklistItems: items,
        ),
    ];
  }

  /// 예약에 필요한 체크가 끝났는지.
  /// 영상 주소가 비어 있으면 인강 시청 체크는 요구하지 않는다.
  static bool isWeekReadyToBook(OnlineWeek week, List<String> checked) {
    final items = requiredChecklistItems(week);
    if (items.isEmpty) return !weekHasVideo(week);
    return items.every((item) => checked.contains(item.id));
  }

  /// 아직 관리자가 등록하지 않은 회차도 예약·학습 UI가 보이도록 하는 자리표시.
  static OnlineWeek defaultWeek(String courseId, int weekNumber) {
    final catalog = catalogLesson(courseId, weekNumber);
    if (catalog != null) {
      return OnlineWeek(
        id: defaultWeekId(courseId, weekNumber),
        courseId: courseId,
        weekNumber: weekNumber,
        title: catalog.title,
        description: _catalogWeekDescription(
          courseId,
          catalog.title,
          hasVideo: catalog.videoUrl.trim().isNotEmpty,
        ),
        videoUrl: catalog.videoUrl,
        problemLinks: _catalogProblemLinks(catalog),
        checklistItems: checklistForVideo(catalog.videoUrl),
      );
    }
    if (weekNumber <= 1) {
      return OnlineWeek(
        id: defaultWeekId(courseId, 1),
        courseId: courseId,
        weekNumber: 1,
        title: '1회차 인강: 관사의 쓰임',
        description: '이번 주 인강을 시청한 뒤 체크리스트를 직접 확인하세요.',
        videoUrl: defaultWeek1VideoUrl,
        problemLinks: const [
          WeekProblemLink(title: '리뷰 및 문제풀이', url: ''),
        ],
        checklistItems: checklistForVideo(defaultWeek1VideoUrl),
      );
    }
    return OnlineWeek(
      id: defaultWeekId(courseId, weekNumber),
      courseId: courseId,
      weekNumber: weekNumber,
      title: '$weekNumber회차 학습',
      description: '인강과 문제풀이가 등록되면 여기에 표시됩니다. '
          '화상수업 예약은 아래에서 진행할 수 있습니다.',
      videoUrl: '',
      problemLinks: const [],
      checklistItems: problemOnlyChecklist,
    );
  }

  static List<WeekProblemLink> _catalogProblemLinks(CatalogLesson catalog) {
    if (catalog.problemUrl.trim().isEmpty) {
      return const [
        WeekProblemLink(title: '리뷰 및 문제풀이', url: ''),
      ];
    }
    return [
      WeekProblemLink(
        title: catalog.problemTitle,
        url: catalog.problemUrl,
      ),
    ];
  }

  /// 저장된 회차에 영상이 없거나 임시 영상이면 과정 기본 인강으로 채운다.
  /// 연습문제 링크가 비어 있으면 과정에 등록된 문제 페이지를 붙인다.
  static OnlineWeek withCatalogVideo(OnlineWeek week) {
    final catalog = catalogLesson(week.courseId, week.weekNumber);
    if (catalog == null) return week;
    final url = week.videoUrl.trim();
    final normalized = UrlUtil.normalizeVideoUrl(url);
    final catalogVideo = UrlUtil.normalizeVideoUrl(catalog.videoUrl);
    final placeholder = url.isEmpty ||
        normalized == UrlUtil.normalizeVideoUrl(defaultWeek1VideoUrl) ||
        (normalized == 'https://youtu.be/Wnp7FbT_AZ0' &&
            normalized != catalogVideo);
    final hasProblem = week.problemLinks.any((link) => link.url.trim().isNotEmpty);
    final fillProblem = !hasProblem && catalog.problemUrl.trim().isNotEmpty;
    if (!placeholder && !fillProblem) return week;
    final placeholderTitle = week.title.trim().isEmpty ||
        week.title == '1회차 인강: 관사의 쓰임' ||
        week.title == '${week.weekNumber}회차 학습';
    return OnlineWeek(
      id: week.id,
      courseId: week.courseId,
      weekNumber: week.weekNumber,
      title: placeholder && placeholderTitle ? catalog.title : week.title,
      description: week.description.trim().isEmpty
          ? _catalogWeekDescription(
              week.courseId,
              catalog.title,
              hasVideo: catalog.videoUrl.trim().isNotEmpty,
            )
          : week.description,
      videoUrl: placeholder ? catalog.videoUrl : week.videoUrl,
      problemLinks: fillProblem ? _catalogProblemLinks(catalog) : week.problemLinks,
      checklistItems: week.checklistItems.isEmpty
          ? checklistForVideo(placeholder ? catalog.videoUrl : week.videoUrl)
          : week.checklistItems,
    );
  }

  /// 로그인한 회원이 결제(배정)한 과정 목록.
  static Future<List<OnlineCourse>> myCourses() async {
    final user = AuthService.currentUser;
    if (user == null) return [];

    try {
      final snapshot = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: user.uid)
          .get();

      final List<OnlineCourse> courses = [];

      for (final doc in snapshot.docs) {
        final data = doc.data();

        if (data['isActive'] == false) continue;

        final course =
            OnlineCourse.findById(data['courseId']?.toString() ?? '');
        if (course != null && !courses.contains(course)) {
          courses.add(course);
        }
      }

      courses.sort((a, b) => a.order.compareTo(b.order));
      return courses;
    } catch (e) {
      print('수강 정보 조회 오류: $e');
      return [];
    }
  }

  /// 로그인한 회원의 수강 배정 상세(남은 회차 등 포함).
  static Future<List<EnrollmentRecord>> myEnrollments() async {
    final user = AuthService.currentUser;
    if (user == null) return [];

    try {
      final snapshot = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: user.uid)
          .get();

      final List<EnrollmentRecord> records = [];
      final member = await AuthService.currentMemberDoc();

      for (final doc in snapshot.docs) {
        final data = Map<String, dynamic>.from(doc.data());
        if (data['isActive'] == false) continue;

        _applyAssignedTeacher(data, member);
        final uid = data['nativeTeacherUid']?.toString() ?? '';
        if (uid.isNotEmpty &&
            OnlineNativeTeacher.findAssigned(accountUid: uid) == null) {
          await AuthService.ensureTeacherCached(uid);
          _applyAssignedTeacher(data, member);
        }

        final record = EnrollmentRecord.fromMap(doc.id, data);
        if (record.course != null) records.add(record);
      }

      records.sort((a, b) {
        final aExpired = isEnrollmentExpired(a);
        final bExpired = isEnrollmentExpired(b);
        if (aExpired != bExpired) return aExpired ? 1 : -1;
        final ao = a.course?.order ?? 0;
        final bo = b.course?.order ?? 0;
        return ao.compareTo(bo);
      });
      return records;
    } catch (e) {
      print('내 수강 정보 조회 오류: $e');
      return [];
    }
  }

  /// 과정의 강의 영상 목록. 아직 업로드된 자료가 없으면 빈 목록.
  static Future<List<OnlineLesson>> lessons(String courseId) async {
    try {
      final snapshot = await _firestore
          .collection('online_lessons')
          .where('courseId', isEqualTo: courseId)
          .get();

      final lessons = snapshot.docs
          .map((doc) => OnlineLesson.fromMap(doc.id, doc.data()))
          .toList();

      return _withCatalogLessons(courseId, lessons);
    } catch (e) {
      print('강의 자료 조회 오류: $e');
      return _withCatalogLessons(courseId, []);
    }
  }

  static List<OnlineLesson> _withCatalogLessons(
    String courseId,
    List<OnlineLesson> lessons,
  ) {
    final level = catalogLevelLabel(courseId);
    for (final item in catalogLessons(courseId)) {
      final saved = lessons.any((lesson) =>
          lesson.order == item.order ||
          UrlUtil.normalizeVideoUrl(lesson.videoUrl) == item.videoUrl);
      if (saved) continue;
      lessons.add(OnlineLesson(
        id: defaultWeekId(courseId, item.order),
        title: item.title,
        description: level.isEmpty ? item.title : '$level ${item.title}',
        videoUrl: item.videoUrl,
        order: item.order,
      ));
    }
    lessons.sort((a, b) => a.order.compareTo(b.order));
    return lessons;
  }

  /// 과정의 화상수업 입장 주소.
  static Future<String> meetingUrl(String courseId) async {
    try {
      final doc =
          await _firestore.collection('online_courses').doc(courseId).get();

      if (doc.exists) {
        final url = doc.data()?['meetingUrl']?.toString();
        if (url != null && url.isNotEmpty) return url;
      }
    } catch (e) {
      print('화상수업 링크 조회 오류: $e');
    }

    return defaultMeetingUrl(courseId);
  }

  static String defaultMeetingUrl(String courseId) {
    final roomName = 'GleamIsland-$courseId';
    return '$_jitsiBaseUrl/$roomName';
  }

  static String meetingUrlForBooking({
    required String courseId,
    required String bookingId,
    String meetingBookingId = '',
  }) {
    final roomBookingId =
        meetingBookingId.trim().isNotEmpty ? meetingBookingId.trim() : bookingId;
    return '$_jitsiBaseUrl/GleamIsland-$courseId-$roomBookingId';
  }

  // ----- 회차별 화상수업 -----

  /// 과정의 화상수업 회차 목록 (회차 순).
  /// [userId]가 있으면 그 수강생 수업만 보여 준다.
  /// 예약(컨펌) 회차가 있으면 예전 수동 'N회차 화상수업' 자리는 숨긴다.
  static Future<List<OnlineSession>> sessions(
    String courseId, {
    String? userId,
  }) async {
    try {
      final snapshot = await _firestore
          .collection('online_sessions')
          .where('courseId', isEqualTo: courseId)
          .get();

      var list = snapshot.docs
          .map((doc) => OnlineSession.fromMap(doc.id, doc.data()))
          .toList();
      if (userId != null && userId.isNotEmpty) {
        list = list
            .where((session) =>
                session.userId.isEmpty || session.userId == userId)
            .toList();
        list = filterSessionsForStudent(list);
      }

      list.sort(_compareSessions);
      return list;
    } catch (e) {
      print('화상수업 회차 조회 오류: $e');
      return [];
    }
  }

  /// 강사가 수업을 시작하면 수강생 화면의 입장 버튼이 바로 바뀌도록 회차를 구독한다.
  static Stream<List<OnlineSession>> watchSessions(
    String courseId, {
    String? userId,
  }) {
    return _firestore
        .collection('online_sessions')
        .where('courseId', isEqualTo: courseId)
        .snapshots()
        .map((snapshot) {
      var list = snapshot.docs
          .map((doc) => OnlineSession.fromMap(doc.id, doc.data()))
          .toList();
      if (userId != null && userId.isNotEmpty) {
        list = list
            .where((session) =>
                session.userId.isEmpty || session.userId == userId)
            .toList();
        list = filterSessionsForStudent(list);
      }
      list.sort(_compareSessions);
      return list;
    });
  }

  /// 수강생 화면: 컨펌된 예약 회차만 노출. 수동으로 미리 만든 빈 회차는 숨김.
  /// 취소된 화상 회차는 수강생 화면에 넣지 않는다.
  static List<OnlineSession> filterSessionsForStudent(
      List<OnlineSession> sessions) {
    sessions = sessions.where((session) => !session.cancelled).toList();
    final booked =
        sessions.where((session) => session.bookingId.isNotEmpty).toList();
    if (booked.isNotEmpty) return booked;

    // 예약 회차가 하나도 없으면 예전 수동 회차 중 '종료/진행 중'만 보여 준다.
    return sessions
        .where((session) =>
            session.isFinished || session.isLiveNow || session.isStale)
        .toList();
  }

  /// UI 문구용: "1주차" → "1회차"
  static String normalizeSessionLabel(String text) {
    if (text.isEmpty) return text;
    return text.replaceAllMapped(
      RegExp(r'(\d+)\s*주차'),
      (match) => '${match.group(1)}회차',
    );
  }

  static Future<List<OnlineSession>> sessionsForTeacher(
      String teacherUid) async {
    if (teacherUid.isEmpty) return [];
    try {
      final snapshot = await _firestore
          .collection('online_sessions')
          .where('teacherId', isEqualTo: teacherUid)
          .get();
      final list = snapshot.docs
          .map((doc) => OnlineSession.fromMap(doc.id, doc.data()))
          .toList();
      list.sort(_compareSessions);
      return list;
    } catch (e) {
      print('강사 화상수업 조회 오류: $e');
      return [];
    }
  }

  static int _compareSessions(OnlineSession a, OnlineSession b) {
    final aAt = a.scheduledAt;
    final bAt = b.scheduledAt;
    if (aAt != null && bAt != null) {
      final byTime = aAt.compareTo(bAt);
      if (byTime != 0) return byTime;
    } else if (aAt != null) {
      return -1;
    } else if (bAt != null) {
      return 1;
    }
    return a.order.compareTo(b.order);
  }

  static String sessionDocIdForBooking(String bookingId) =>
      'booking_$bookingId';

  static Future<String?> ensureSessionForBooking({
    required String bookingId,
    required Map<String, dynamic> data,
    required String teacherUid,
    required DateTime day,
    required String time,
  }) async {
    final sessionId = sessionDocIdForBooking(bookingId);
    final ref = _firestore.collection('online_sessions').doc(sessionId);
    try {
      final existing = await ref.get();
      if (existing.exists) return sessionId;

      final scheduled = bookingDateTime(day, time);
      final courseId = data['courseId']?.toString() ?? '';
      final weekNumber = _intValue(data['weekNumber']);
      final memberName = data['memberName']?.toString().trim() ?? '';
      final weekTitle = normalizeSessionLabel(
          data['weekTitle']?.toString().trim() ?? '');
      final order = weekNumber > 0 ? weekNumber : 1;
      final titleParts = <String>[];
      if (memberName.isNotEmpty) titleParts.add(memberName);
      if (weekNumber > 0) titleParts.add('$weekNumber회차');
      if (weekTitle.isNotEmpty &&
          weekTitle != '$weekNumber주차' &&
          weekTitle != '$weekNumber회차') {
        titleParts.add(weekTitle);
      }
      titleParts.add('화상수업');

      await ref.set({
        'courseId': courseId,
        'title': titleParts.join(' · '),
        'order': order,
        'meetingUrl': meetingUrlForBooking(
          courseId: courseId,
          bookingId: bookingId,
          meetingBookingId: data['meetingBookingId']?.toString() ?? '',
        ),
        'isLive': false,
        if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
        'bookingId': bookingId,
        'userId': data['userId']?.toString() ?? '',
        'teacherId': teacherUid,
        'memberName': memberName,
        'weekNumber': weekNumber,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return sessionId;
    } catch (e) {
      print('예약 회차 생성 오류: $e');
      return null;
    }
  }

  /// 이미 컨펌됐지만 회차가 없는 예약을 화상수업 목록에 맞춰 만든다.
  static Future<void> backfillSessionsForTeacher(String teacherUid) async {
    if (teacherUid.isEmpty) return;
    try {
      final docs = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
      final queries = await Future.wait([
        _firestore
            .collection('week_bookings')
            .where('teacherId', isEqualTo: teacherUid)
            .get(),
        _firestore
            .collection('week_bookings')
            .where('nativeTeacherUid', isEqualTo: teacherUid)
            .get(),
      ]);
      for (final snapshot in queries) {
        for (final doc in snapshot.docs) {
          docs[doc.id] = doc;
        }
      }
      for (final doc in docs.values) {
        final data = doc.data();
        if (data['status']?.toString() != 'confirmed') continue;
        if ((data['sessionId']?.toString() ?? '').isNotEmpty) continue;
        DateTime? day;
        final dateRaw = data['date'];
        if (dateRaw is Timestamp) day = dateOnly(dateRaw.toDate());
        final time = data['time']?.toString() ?? '';
        if (day == null || time.isEmpty) continue;
        final sessionId = await ensureSessionForBooking(
          bookingId: doc.id,
          data: data,
          teacherUid: teacherUid,
          day: day,
          time: time,
        );
        if (sessionId == null) continue;
        final scheduled = bookingDateTime(day, time);
        await doc.reference.update({
          'sessionId': sessionId,
          if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
          if (data['reminderSent'] != true) 'reminderSent': false,
        });
      }
    } catch (e) {
      print('컨펌 회차 보정 오류: $e');
    }
  }

  /// 과정에 컨펌된 예약이 있는데 회차가 없으면 만들어 준다.
  static Future<void> backfillSessionsForCourse(String courseId) async {
    if (courseId.isEmpty) return;
    try {
      final snapshot = await _firestore
          .collection('week_bookings')
          .where('courseId', isEqualTo: courseId)
          .get();
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (data['status']?.toString() != 'confirmed') continue;
        if ((data['sessionId']?.toString() ?? '').isNotEmpty) continue;
        DateTime? day;
        final dateRaw = data['date'];
        if (dateRaw is Timestamp) day = dateOnly(dateRaw.toDate());
        final time = data['time']?.toString() ?? '';
        if (day == null || time.isEmpty) continue;
        final teacherUid = data['teacherId']?.toString() ??
            data['nativeTeacherUid']?.toString() ??
            '';
        final sessionId = await ensureSessionForBooking(
          bookingId: doc.id,
          data: data,
          teacherUid: teacherUid,
          day: day,
          time: time,
        );
        if (sessionId == null) continue;
        final scheduled = bookingDateTime(day, time);
        await doc.reference.update({
          'sessionId': sessionId,
          if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
          if (data['reminderSent'] != true) 'reminderSent': false,
        });
      }
    } catch (e) {
      print('과정 회차 보정 오류: $e');
    }
  }

  /// 화상수업 회차 생성. meetingUrl이 비어 있으면 과정별 기본 Jitsi 방을 회차별로 만든다.
  static Future<String?> addSession({
    required String courseId,
    required String title,
    required int order,
    String meetingUrl = '',
    DateTime? scheduledAt,
  }) async {
    try {
      if (title.trim().isEmpty) return '회차 제목을 입력해주세요.';
      if (order <= 0) return '회차 번호는 1 이상이어야 합니다.';

      final url = meetingUrl.trim().isEmpty
          ? '$_jitsiBaseUrl/GleamIsland-$courseId-$order'
          : meetingUrl.trim();

      await _firestore.collection('online_sessions').add({
        'courseId': courseId,
        'title': title.trim(),
        'order': order,
        'meetingUrl': url,
        'isLive': false,
        if (scheduledAt != null)
          'scheduledAt': Timestamp.fromDate(scheduledAt),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('화상수업 회차 생성 오류: $e');
      return '회차 생성에 실패했습니다.';
    }
  }

  /// 진행 중으로 표시된 모든 회차 (관리자 배너용).
  static Future<List<OnlineSession>> liveSessions() async {
    try {
      final snapshot = await _firestore
          .collection('online_sessions')
          .where('isLive', isEqualTo: true)
          .get();

      final list = snapshot.docs
          .map((doc) => OnlineSession.fromMap(doc.id, doc.data()))
          .toList();

      list.sort((a, b) => a.order.compareTo(b.order));
      return list;
    } catch (e) {
      print('진행 중 화상수업 조회 오류: $e');
      return [];
    }
  }

  /// 회차를 만들고 생성된 문서 id를 돌려준다.
  /// 실패 시 null을 반환한다.
  static Future<String?> createSessionReturningId({
    required String courseId,
    required String title,
    required int order,
    String meetingUrl = '',
    DateTime? scheduledAt,
  }) async {
    try {
      final url = meetingUrl.trim().isEmpty
          ? '$_jitsiBaseUrl/GleamIsland-$courseId-$order'
          : meetingUrl.trim();

      final ref = await _firestore.collection('online_sessions').add({
        'courseId': courseId,
        'title': title.trim(),
        'order': order,
        'meetingUrl': url,
        'isLive': false,
        if (scheduledAt != null)
          'scheduledAt': Timestamp.fromDate(scheduledAt),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return ref.id;
    } catch (e) {
      print('화상수업 회차 생성 오류: $e');
      return null;
    }
  }

  /// 수업 시작/종료. 시작 시 회원 화면의 입장 버튼이 활성화된다.
  ///
  /// Flutter Web에서는 map에 `null`을 넣으면 Firestore 쓰기가 실패하므로
  /// 종료 시각 초기화는 [FieldValue.delete]를 쓴다.
  ///
  /// [courseId]/[meetingUrl] 등을 넘기면, 세션 문서가 없거나 비어 있어도
  /// 수강생 watchSessions·입장 버튼이 바로 열리도록 채운다.
  static Future<String?> setSessionLive({
    required String sessionId,
    required bool isLive,
    String hostName = '',
    String courseId = '',
    String bookingId = '',
    String userId = '',
    String teacherId = '',
    String meetingUrl = '',
    String memberName = '',
    int weekNumber = 0,
  }) async {
    if (sessionId.trim().isEmpty) {
      return '수업 회차 정보가 없습니다. 새로고침 후 다시 시도해주세요.';
    }
    try {
      final ref = _firestore.collection('online_sessions').doc(sessionId);
      final existing = await ref.get();
      final existingData = existing.data() ?? <String, dynamic>{};
      final payload = <String, dynamic>{
        'isLive': isLive,
        'hostName': hostName,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (isLive) {
        payload['startedAt'] = FieldValue.serverTimestamp();
        // null 대신 delete — 웹에서 "수업 상태 변경에 실패"의 흔한 원인
        payload['endedAt'] = FieldValue.delete();

        final resolvedCourseId = courseId.trim().isNotEmpty
            ? courseId.trim()
            : (existingData['courseId']?.toString() ?? '');
        final resolvedBookingId = bookingId.trim().isNotEmpty
            ? bookingId.trim()
            : (existingData['bookingId']?.toString() ?? '');
        final resolvedMeetingUrl = meetingUrl.trim().isNotEmpty
            ? meetingUrl.trim()
            : (existingData['meetingUrl']?.toString() ?? '').trim().isNotEmpty
                ? (existingData['meetingUrl']?.toString() ?? '').trim()
                : (resolvedCourseId.isNotEmpty && resolvedBookingId.isNotEmpty
                    ? meetingUrlForBooking(
                        courseId: resolvedCourseId,
                        bookingId: resolvedBookingId,
                      )
                    : '');
        if (resolvedCourseId.isNotEmpty) payload['courseId'] = resolvedCourseId;
        if (resolvedBookingId.isNotEmpty) {
          payload['bookingId'] = resolvedBookingId;
        }
        if (resolvedMeetingUrl.isNotEmpty) {
          payload['meetingUrl'] = resolvedMeetingUrl;
        }
        if (userId.trim().isNotEmpty) payload['userId'] = userId.trim();
        if (teacherId.trim().isNotEmpty) {
          payload['teacherId'] = teacherId.trim();
        }
        if (memberName.trim().isNotEmpty) {
          payload['memberName'] = memberName.trim();
        }
        if (weekNumber > 0) {
          payload['weekNumber'] = weekNumber;
          payload['order'] = weekNumber;
        }
        if (!existing.exists &&
            (existingData['title']?.toString() ?? '').trim().isEmpty) {
          final titleParts = <String>[];
          if (memberName.trim().isNotEmpty) titleParts.add(memberName.trim());
          if (weekNumber > 0) titleParts.add('$weekNumber회차');
          titleParts.add('화상수업');
          payload['title'] = titleParts.join(' · ');
        }
      } else {
        payload['endedAt'] = FieldValue.serverTimestamp();
        // 종료 시에도 비어 있으면 채워 별점 게이트·강사 조회가 빠지지 않게 한다.
        if (teacherId.trim().isNotEmpty &&
            (existingData['teacherId']?.toString() ?? '').trim().isEmpty) {
          payload['teacherId'] = teacherId.trim();
        }
        if (bookingId.trim().isNotEmpty &&
            (existingData['bookingId']?.toString() ?? '').trim().isEmpty) {
          payload['bookingId'] = bookingId.trim();
        }
        if (userId.trim().isNotEmpty &&
            (existingData['userId']?.toString() ?? '').trim().isEmpty) {
          payload['userId'] = userId.trim();
        }
        if (courseId.trim().isNotEmpty &&
            (existingData['courseId']?.toString() ?? '').trim().isEmpty) {
          payload['courseId'] = courseId.trim();
        }
        if (memberName.trim().isNotEmpty &&
            (existingData['memberName']?.toString() ?? '').trim().isEmpty) {
          payload['memberName'] = memberName.trim();
        }
        if (weekNumber > 0 && _intValue(existingData['weekNumber']) <= 0) {
          payload['weekNumber'] = weekNumber;
        }
      }

      // update는 문서가 없으면 실패하므로, 없으면 merge set으로 보정
      if (existing.exists) {
        await ref.update(payload);
      } else {
        await ref.set(payload, SetOptions(merge: true));
      }

      // 종료 시 정산·다음 회차는 학생 별점이 끝난 뒤에 반영한다. 강사 피드백은 선택.
      if (!isLive) {
        final data = (await ref.get()).data() ?? existing.data() ?? {};
        await _openPayGateAfterSessionEnd(
          sessionId: sessionId,
          data: data,
        );
      }
      return null;
    } on FirebaseException catch (e) {
      print('화상수업 상태 변경 오류: ${e.code} ${e.message}');
      if (e.code == 'permission-denied') {
        return '수업 상태 변경 권한이 없습니다. 강사 계정으로 다시 로그인해 주세요.';
      }
      if (e.code == 'not-found') {
        return '수업 회차를 찾을 수 없습니다. 새로고침 후 다시 시도해주세요.';
      }
      return '수업 상태 변경에 실패했습니다. (${e.code})';
    } catch (e) {
      print('화상수업 상태 변경 오류: $e');
      return '수업 상태 변경에 실패했습니다.';
    }
  }

  /// 화상수업 종료 직후 수강생 별점 요청을 연다. 별점 제출 전에는 다음 회차를 열지 않는다.
  static Future<void> _openPayGateAfterSessionEnd({
    required String sessionId,
    required Map<String, dynamic> data,
  }) async {
    var bookingId = data['bookingId']?.toString() ?? '';
    if (bookingId.isEmpty && sessionId.startsWith('booking_')) {
      bookingId = sessionId.substring('booking_'.length);
    }
    if (bookingId.isEmpty) return;

    try {
      final ref = _firestore.collection('lesson_ratings').doc(bookingId);
      final existing = await ref.get();
      final current = existing.data() ?? {};
      final status = current['status']?.toString() ?? '';
      if (status == 'rated' || status == 'pending') return;

      Map<String, dynamic> booking = {};
      try {
        final snap =
            await _firestore.collection('week_bookings').doc(bookingId).get();
        booking = snap.data() ?? {};
      } catch (_) {}

      final resolvedTeacherId = (data['teacherId'] ??
              booking['rosterTeacherId'] ??
              booking['teacherId'] ??
              booking['nativeTeacherUid'] ??
              '')
          .toString()
          .trim();
      final resolvedUserId =
          (data['userId'] ?? booking['userId'] ?? '').toString().trim();
      // 수강생 uid가 비면 별점 제출 규칙(userId == auth.uid)이 막힌다.
      if (resolvedUserId.isEmpty) {
        print('수업 평가 게이트 생성 건너뜀: userId 없음 ($bookingId)');
        return;
      }
      await ref.set({
        'bookingId': bookingId,
        'teacherId': resolvedTeacherId,
        // 담당 강사 uid와 수업 teacherId가 달라도 조회·권한에 쓴다.
        'rosterTeacherId': (booking['rosterTeacherId'] ??
                booking['teacherId'] ??
                resolvedTeacherId)
            .toString(),
        'teacherName': (data['hostName'] ??
                booking['nativeTeacherName'] ??
                booking['assignedTeacherName'] ??
                '')
            .toString(),
        'userId': resolvedUserId,
        'memberName':
            (data['memberName'] ?? booking['memberName'] ?? '').toString(),
        'email': booking['email']?.toString() ?? '',
        'courseId': (data['courseId'] ?? booking['courseId'] ?? '').toString(),
        'weekId': booking['weekId']?.toString() ?? '',
        'weekNumber': _intValue(data['weekNumber'] ?? booking['weekNumber']),
        'weekTitle': normalizeSessionLabel(
            (data['title'] ?? booking['weekTitle'] ?? '').toString()),
        'date': booking['date'] ?? FieldValue.serverTimestamp(),
        'time': (data['time'] ?? booking['time'] ?? '').toString(),
        'sessionId': sessionId,
        'status': 'pending',
        if (!existing.exists) 'stars': 0,
        if (!existing.exists) 'review': '',
        'updatedAt': FieldValue.serverTimestamp(),
        if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      print('수업 평가 게이트 생성 오류: $e');
    }
  }

  static Future<String?> updateSession({
    required String sessionId,
    required String title,
    required int order,
    required String meetingUrl,
    DateTime? scheduledAt,
  }) async {
    try {
      if (title.trim().isEmpty) return '회차 제목을 입력해주세요.';
      if (order <= 0) return '회차 번호는 1 이상이어야 합니다.';

      await _firestore.collection('online_sessions').doc(sessionId).update({
        'title': title.trim(),
        'order': order,
        'meetingUrl': meetingUrl.trim(),
        'scheduledAt': scheduledAt == null
            ? FieldValue.delete()
            : Timestamp.fromDate(scheduledAt),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('화상수업 회차 수정 오류: $e');
      return '회차 수정에 실패했습니다.';
    }
  }

  static Future<String?> deleteSession(String sessionId) async {
    try {
      await _firestore.collection('online_sessions').doc(sessionId).delete();
      return null;
    } catch (e) {
      print('화상수업 회차 삭제 오류: $e');
      return '회차 삭제에 실패했습니다.';
    }
  }

  // ----- 관리자용 -----

  /// 전체 수강 배정 목록.
  /// [memberIds]가 있으면 해당 회원들의 배정만 반환한다 (강사용).
  static Future<List<EnrollmentRecord>> listEnrollments({
    List<String>? memberIds,
    String? teacherUid,
  }) async {
    try {
      final allowed = memberIds
          ?.map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      if (teacherUid == null && allowed != null && allowed.isEmpty) return [];

      final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
      final assignedUid = teacherUid?.trim() ?? '';
      if (assignedUid.isNotEmpty) {
        final byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
        final byTeacher = await _firestore
            .collection('enrollments')
            .where('teacherId', isEqualTo: assignedUid)
            .get();
        final byNative = await _firestore
            .collection('enrollments')
            .where('nativeTeacherUid', isEqualTo: assignedUid)
            .get();
        for (final doc in [...byTeacher.docs, ...byNative.docs]) {
          byId[doc.id] = doc;
        }
        final allowedIds = allowed?.toSet();
        for (final doc in byId.values) {
          final userId = doc.data()['userId']?.toString() ?? '';
          if (allowedIds != null && !allowedIds.contains(userId)) continue;
          docs.add(doc);
        }
      } else if (allowed == null) {
        docs.addAll((await _firestore.collection('enrollments').get()).docs);
      } else {
        for (var i = 0; i < allowed.length; i += 10) {
          final end = i + 10 > allowed.length ? allowed.length : i + 10;
          final chunk = allowed.sublist(i, end);
          final snapshot = await _firestore
              .collection('enrollments')
              .where('userId', whereIn: chunk)
              .get();
          docs.addAll(snapshot.docs);
        }
      }

      var list = docs
          .map((doc) => EnrollmentRecord.fromMap(doc.id, doc.data()))
          .toList();

      list.sort((a, b) {
        final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });
      return list;
    } catch (e) {
      print('수강 배정 목록 조회 오류: $e');
      return [];
    }
  }

  /// 이메일로 회원에게 과정 배정.
  /// [allowedMemberIds]가 있으면 해당 회원에게만 배정 가능하다 (강사용).
  static Future<String?> assignCourseByEmail({
    required String email,
    required String courseId,
    required int totalSessions,
    DateTime? expiresAt,
    List<String>? allowedMemberIds,
    bool isPaid = false,
    int paidAmount = 0,
    String paymentNote = '',
    int? lessonMinutes,
  }) async {
    try {
      if (totalSessions <= 0) {
        return '전체 수업 횟수는 1회 이상이어야 합니다.';
      }

      final member = await AuthService.findMemberByEmail(email);
      if (member == null) {
        return '해당 이메일의 회원을 찾을 수 없습니다. 먼저 회원가입이 필요합니다.';
      }

      final userId = member['uid']?.toString() ?? '';
      if (userId.isEmpty) return '회원 정보가 올바르지 않습니다.';

      if (allowedMemberIds != null && !allowedMemberIds.contains(userId)) {
        return '배정된 회원에게만 수업을 등록할 수 있습니다.';
      }

      if (OnlineCourse.findById(courseId) == null) {
        return '유효하지 않은 과정입니다.';
      }

      // 이미 활성 배정이 있으면 중복 생성하지 않음
      final existing = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: userId)
          .get();

      for (final doc in existing.docs) {
        if (doc.data()['courseId']?.toString() != courseId) continue;
        if (doc.data()['isActive'] == false) {
          final removed = await removeEnrollment(doc.id);
          if (removed != null) return removed;
          continue;
        }
        return '이미 배정된 과정입니다. 회원의 배정 목록에서 변경하거나 배정 취소한 뒤 다시 배정해 주세요.';
      }

      final minutes = resolveLessonMinutes(
        courseId: courseId,
        enrollmentMinutes: lessonMinutes,
      );

      final payload = <String, dynamic>{
        'userId': userId,
        'email': email.trim(),
        'memberName': AuthService.profileDisplayName(member),
        'courseId': courseId,
        'plan': OnlinePlan.resolve(courseId: courseId),
        'isActive': true,
        'totalSessions': totalSessions,
        'completedSessions': 0,
        'remainingSessions': totalSessions,
        'lessonMinutes': minutes,
        'isPaid': isPaid,
        'paidAmount': paidAmount,
        'paymentNote': paymentNote,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (isPaid) {
        payload['paidAt'] = FieldValue.serverTimestamp();
      }

      payload['expiresAt'] = Timestamp.fromDate(
        expiresAt ?? expiresAtFromStart(DateTime.now(), totalSessions),
      );

      payload['createdAt'] = FieldValue.serverTimestamp();
      _applyAssignedTeacher(payload, member);
      final level = JuniorLevel.fromMap(member);
      if (level != null && isJuniorCourse(courseId)) {
        payload.addAll(level.toMap());
      }
      await _firestore.collection('enrollments').add(payload);

      return null;
    } catch (e) {
      print('수강 배정 오류: $e');
      return '수강 배정 중 오류가 발생했습니다.';
    }
  }

  /// 결제 정보 수정 (메인 관리자용).
  static Future<String?> updatePaymentInfo({
    required String enrollmentId,
    required bool isPaid,
    required int paidAmount,
    String paymentNote = '',
  }) async {
    try {
      final payload = <String, dynamic>{
        'isPaid': isPaid,
        'paidAmount': paidAmount,
        'paymentNote': paymentNote,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (isPaid) {
        payload['paidAt'] = FieldValue.serverTimestamp();
      } else {
        payload['paidAt'] = null;
      }
      await _firestore
          .collection('enrollments')
          .doc(enrollmentId)
          .update(payload);
      return null;
    } catch (e) {
      print('결제 정보 수정 오류: $e');
      return '결제 정보 수정에 실패했습니다.';
    }
  }

  static Future<String?> setEnrollmentActive(
      String enrollmentId, bool isActive) async {
    try {
      await _firestore.collection('enrollments').doc(enrollmentId).update({
        'isActive': isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('수강 상태 변경 오류: $e');
      return '수강 상태 변경에 실패했습니다.';
    }
  }

  /// 배정 과정 또는 전체 회차를 변경한다.
  ///
  /// 과정이 바뀌면 새 과정으로 간주해 진행 회차를 0으로 초기화한다.
  /// 같은 과정의 전체 회차만 바꾸면 기존 진행 횟수를 유지한다.
  static Future<String?> updateEnrollment({
    required String enrollmentId,
    required String userId,
    required String currentCourseId,
    required String courseId,
    required int totalSessions,
  }) async {
    try {
      if (OnlineCourse.findById(courseId) == null) {
        return '유효하지 않은 과정입니다.';
      }
      final existingDoc =
          await _firestore.collection('enrollments').doc(enrollmentId).get();
      final existingPlan = OnlinePlan.resolve(
        stored: existingDoc.data()?['plan']?.toString(),
        courseId: existingDoc.data()?['courseId']?.toString() ?? currentCourseId,
      );
      if (totalSessions <= 0 && existingPlan != OnlinePlan.lecture) {
        return '전체 수업 횟수는 1회 이상이어야 합니다.';
      }

      if (currentCourseId != courseId) {
        final userEnrollments = await _firestore
            .collection('enrollments')
            .where('userId', isEqualTo: userId)
            .get();
        for (final doc in userEnrollments.docs) {
          if (doc.id == enrollmentId) continue;
          if (doc.data()['courseId']?.toString() != courseId) continue;
          if (doc.data()['isActive'] == false) {
            final removed = await removeEnrollment(doc.id);
            if (removed != null) return removed;
            continue;
          }
          return '해당 회원에게 이미 배정된 과정입니다.';
        }
      }

      final ref = _firestore.collection('enrollments').doc(enrollmentId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(ref);
        if (!snapshot.exists) {
          throw StateError('수강 배정 정보를 찾을 수 없습니다.');
        }

        final data = snapshot.data() as Map<String, dynamic>;
        final courseChanged = currentCourseId != courseId;
        final previousCompleted = _intValue(data['completedSessions']);
        final completed = courseChanged
            ? 0
            : previousCompleted.clamp(0, totalSessions).toInt();
        final createdRaw = data['createdAt'];
        final start = courseChanged
            ? DateTime.now()
            : (createdRaw is Timestamp
                ? createdRaw.toDate()
                : DateTime.now());
        final keepLectureAccess =
            existingPlan == OnlinePlan.lecture && totalSessions <= 0;

        transaction.update(ref, {
          'courseId': courseId,
          'totalSessions': totalSessions,
          'completedSessions': completed,
          'remainingSessions': (totalSessions - completed).clamp(0, 1 << 31),
          'isActive': true,
          if (courseChanged)
            'lessonMinutes': resolveLessonMinutes(courseId: courseId),
          if (!keepLectureAccess)
            'expiresAt': Timestamp.fromDate(
              expiresAtFromStart(start, totalSessions),
            ),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
      return null;
    } catch (e) {
      print('수강 배정 변경 오류: $e');
      return '수강 배정 변경에 실패했습니다.';
    }
  }

  /// 화상수업 완료 횟수를 증감하고 처리 이력을 남긴다.
  /// delta는 보통 1(완료) 또는 -1(되돌리기).
  ///
  /// [adminName]은 이력에 남길 처리자 이름이다.
  /// [sessionId]가 있으면 이력에 남겨 추적용으로 쓴다.
  static Future<SessionUpdateResult> adjustCompletedSessions(
      String enrollmentId, int delta,
      {String adminName = '', String sessionId = ''}) async {
    try {
      final ref = _firestore.collection('enrollments').doc(enrollmentId);
      final logRef = ref.collection('session_logs').doc();

      final result = await _firestore
          .runTransaction<SessionUpdateResult>((transaction) async {
        final snapshot = await transaction.get(ref);
        if (!snapshot.exists) {
          throw StateError('수강 배정 정보를 찾을 수 없습니다.');
        }

        final data = snapshot.data() as Map<String, dynamic>;
        final total = _intValue(data['totalSessions']);
        final current = _intValue(data['completedSessions']);
        final next = current + delta;

        if (total <= 0) {
          throw StateError('전체 수업 횟수를 먼저 설정해주세요.');
        }
        if (next < 0) {
          throw StateError('진행 횟수는 0회보다 작을 수 없습니다.');
        }
        if (next > total) {
          throw StateError('남은 수업 횟수가 없습니다.');
        }

        final enrollmentUpdate = <String, dynamic>{
          'completedSessions': next,
          'remainingSessions': total - next,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (delta > 0) {
          enrollmentUpdate['lastSessionAt'] = FieldValue.serverTimestamp();
        }
        transaction.update(ref, enrollmentUpdate);

        transaction.set(logRef, {
          'delta': delta,
          'completedAfter': next,
          'totalSessions': total,
          'adminName': adminName,
          if (sessionId.isNotEmpty) 'sessionId': sessionId,
          'createdAt': FieldValue.serverTimestamp(),
        });

        return SessionUpdateResult(
          completedSessions: next,
          totalSessions: total,
          allCompleted: delta > 0 && next >= total,
        );
      });
      return result;
    } on StateError catch (e) {
      return SessionUpdateResult(error: e.message);
    } catch (e) {
      print('수업 횟수 변경 오류: $e');
      return SessionUpdateResult(error: '수업 횟수 변경에 실패했습니다.');
    }
  }

  /// 피드백·별점이 멈춘 회차의 다음 회차만 연다. 수업 횟수는 빼지 않는다.
  static Future<String?> setAdminUnlockedThrough({
    required String enrollmentId,
    required int through,
    required String adminName,
    required int sessionNumber,
  }) async {
    try {
      if (!await AuthService.isAdmin()) {
        return '관리자만 다음 회차를 열 수 있습니다.';
      }
      if (through < 2) return '열 다음 회차가 없습니다.';
      await _firestore.collection('enrollments').doc(enrollmentId).update({
        'adminUnlockedThrough': through,
        'adminUnlockedAt': FieldValue.serverTimestamp(),
        'adminUnlockedBy': adminName,
        'adminUnlockedFromSession': sessionNumber,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('다음 회차 개방 오류: $e');
      return '다음 회차를 열지 못했습니다.';
    }
  }

  /// 특정 수강 배정의 화상수업 처리 이력(최신순).
  static Future<List<SessionLog>> sessionLogs(String enrollmentId) async {
    try {
      final snapshot = await _firestore
          .collection('enrollments')
          .doc(enrollmentId)
          .collection('session_logs')
          .get();

      final logs = snapshot.docs
          .map((doc) => SessionLog.fromMap(doc.id, doc.data()))
          .toList();

      logs.sort((a, b) {
        final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });
      return logs;
    } catch (e) {
      print('수업 이력 조회 오류: $e');
      return [];
    }
  }

  static Future<String?> deleteEnrollment(String enrollmentId) =>
      removeEnrollment(enrollmentId);

  /// 배정을 취소하면 수강 배정과 그 수업 기록을 모두 지운다.
  /// 결제 주문 기록은 남겨 둔다.
  static Future<String?> removeEnrollment(String enrollmentId) async {
    if (enrollmentId.trim().isEmpty) return '수강 배정 정보가 올바르지 않습니다.';
    if (!await AuthService.isAdmin()) {
      return '메인 관리자만 배정을 취소할 수 있습니다.';
    }
    try {
      final enrollmentRef =
          _firestore.collection('enrollments').doc(enrollmentId);
      final enrollment = await enrollmentRef.get();
      if (!enrollment.exists) return null;
      final data = enrollment.data() ?? {};
      final userId = data['userId']?.toString() ?? '';
      final courseId = data['courseId']?.toString() ?? '';
      if (userId.isEmpty || courseId.isEmpty) {
        await enrollmentRef.delete();
        return null;
      }

      final siblings = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: userId)
          .get();
      final otherActive = siblings.docs.any((doc) =>
          doc.id != enrollmentId &&
          doc.data()['courseId']?.toString() == courseId &&
          doc.data()['isActive'] != false);

      final doomed = <DocumentReference<Map<String, dynamic>>>[];
      final seen = <String>{};
      void mark(DocumentReference<Map<String, dynamic>> ref) {
        if (seen.add(ref.path)) doomed.add(ref);
      }

      for (final name in const [
        'session_logs',
        'week_progress',
        'assignment_photos',
      ]) {
        final children = await enrollmentRef.collection(name).get();
        for (final child in children.docs) {
          mark(child.reference);
        }
      }

      final bookingIds = <String>{};
      final sessionIds = <String>{};
      if (!otherActive) {
        final bookings = await _firestore
            .collection('week_bookings')
            .where('userId', isEqualTo: userId)
            .get();
        for (final doc in bookings.docs) {
          final booking = doc.data();
          final bookingCourse = booking['courseId']?.toString() ?? '';
          final bookingEnrollment = booking['enrollmentId']?.toString() ?? '';
          final belongs = bookingEnrollment.isNotEmpty
              ? bookingEnrollment == enrollmentId
              : bookingCourse == courseId;
          if (!belongs) continue;
          bookingIds.add(doc.id);
          final sessionId = booking['sessionId']?.toString() ?? '';
          if (sessionId.isNotEmpty) sessionIds.add(sessionId);
          mark(doc.reference);

          final teacherUids = <String>{
            booking['teacherId']?.toString() ?? '',
            booking['nativeTeacherUid']?.toString() ?? '',
            booking['assignedTeacherUid']?.toString() ?? '',
            booking['rosterTeacherId']?.toString() ?? '',
          }..remove('');
          final dateRaw = booking['date'];
          final time = booking['time']?.toString() ?? '';
          if (dateRaw is Timestamp && time.isNotEmpty) {
            final day = dateOnly(dateRaw.toDate());
            for (final teacherUid in teacherUids) {
              final slotRef = _firestore
                  .collection('teacher_occupied_slots')
                  .doc(TeacherScheduleService.docId(teacherUid, day, time));
              final slot = await slotRef.get();
              if (!slot.exists) continue;
              final slotBooking = slot.data()?['bookingId']?.toString() ?? '';
              if (slotBooking.isEmpty || slotBooking == doc.id) {
                mark(slotRef);
              }
            }
          }
        }

        final sessions = await _firestore
            .collection('online_sessions')
            .where('userId', isEqualTo: userId)
            .get();
        for (final doc in sessions.docs) {
          final session = doc.data();
          final sessionCourse = session['courseId']?.toString() ?? '';
          final sessionBooking = session['bookingId']?.toString() ?? '';
          final sessionEnrollment =
              session['enrollmentId']?.toString() ?? '';
          final belongs = sessionEnrollment.isNotEmpty
              ? sessionEnrollment == enrollmentId
              : (sessionCourse == courseId ||
                  (sessionBooking.isNotEmpty &&
                      bookingIds.contains(sessionBooking)));
          if (!belongs) continue;
          sessionIds.add(doc.id);
          mark(doc.reference);
        }
        for (final sessionId in sessionIds) {
          final ref = _firestore.collection('online_sessions').doc(sessionId);
          if (seen.contains(ref.path)) continue;
          final snap = await ref.get();
          if (!snap.exists) continue;
          final sessionUser = snap.data()?['userId']?.toString() ?? '';
          if (sessionUser.isNotEmpty && sessionUser != userId) continue;
          mark(ref);
        }

        for (final name in const ['lesson_ratings', 'lesson_feedbacks']) {
          final records = await _firestore
              .collection(name)
              .where('userId', isEqualTo: userId)
              .get();
          for (final doc in records.docs) {
            final item = doc.data();
            final itemCourse = item['courseId']?.toString() ?? '';
            final itemBooking = item['bookingId']?.toString() ?? '';
            final belongs = itemCourse == courseId ||
                bookingIds.contains(doc.id) ||
                (itemBooking.isNotEmpty && bookingIds.contains(itemBooking));
            if (belongs) mark(doc.reference);
          }
        }

        final materials = await _firestore
            .collection('lesson_materials')
            .where('enrollmentId', isEqualTo: enrollmentId)
            .get();
        for (final doc in materials.docs) {
          mark(doc.reference);
        }
        final userMaterials = await _firestore
            .collection('lesson_materials')
            .where('userId', isEqualTo: userId)
            .get();
        for (final doc in userMaterials.docs) {
          final item = doc.data();
          final itemEnrollment = item['enrollmentId']?.toString() ?? '';
          final itemBooking = item['bookingId']?.toString() ?? '';
          if (itemEnrollment == enrollmentId ||
              (itemEnrollment.isEmpty &&
                  itemBooking.isNotEmpty &&
                  bookingIds.contains(itemBooking))) {
            mark(doc.reference);
          }
        }

        final requests = await _firestore
            .collection('schedule_change_requests')
            .where('studentUid', isEqualTo: userId)
            .get();
        for (final doc in requests.docs) {
          final bookingId = doc.data()['bookingId']?.toString() ?? '';
          if (bookingId.isNotEmpty && bookingIds.contains(bookingId)) {
            mark(doc.reference);
          }
        }
      } else {
        final materials = await _firestore
            .collection('lesson_materials')
            .where('enrollmentId', isEqualTo: enrollmentId)
            .get();
        for (final doc in materials.docs) {
          mark(doc.reference);
        }
      }

      for (var i = 0; i < doomed.length; i += 400) {
        final end = i + 400 > doomed.length ? doomed.length : i + 400;
        final batch = _firestore.batch();
        for (final ref in doomed.sublist(i, end)) {
          batch.delete(ref);
        }
        await batch.commit();
      }
      await enrollmentRef.delete();
      return null;
    } catch (e) {
      print('수강 배정 삭제 오류: $e');
      return '배정을 지우지 못했습니다. 다시 시도해 주세요.';
    }
  }

  /// 예전에 배정 취소로 남아 있던 비활성 배정을 정리한다.
  static Future<void> purgeInactiveEnrollments(
    Iterable<EnrollmentRecord> records,
  ) async {
    if (!await AuthService.isAdmin()) return;
    for (final record in records) {
      if (record.isActive) continue;
      await removeEnrollment(record.id);
    }
  }

  static Future<String?> saveMeetingUrl(String courseId, String url) async {
    try {
      await _firestore.collection('online_courses').doc(courseId).set({
        'meetingUrl': url.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return null;
    } catch (e) {
      print('화상수업 링크 저장 오류: $e');
      return '화상수업 링크 저장에 실패했습니다.';
    }
  }

  static Future<String?> addLesson({
    required String courseId,
    required String title,
    String description = '',
    required String videoUrl,
    int order = 0,
  }) async {
    try {
      await _firestore.collection('online_lessons').add({
        'courseId': courseId,
        'title': title.trim(),
        'description': description.trim(),
        'videoUrl': UrlUtil.normalizeVideoUrl(videoUrl),
        'order': order,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('강의 추가 오류: $e');
      return '강의 자료 등록에 실패했습니다.';
    }
  }

  static Future<String?> deleteLesson(String lessonId) async {
    try {
      await _firestore.collection('online_lessons').doc(lessonId).delete();
      return null;
    } catch (e) {
      print('강의 삭제 오류: $e');
      return '강의 자료 삭제에 실패했습니다.';
    }
  }

  /// 수강 시작일 기준 현재 주차 (1주차부터). 회차 개방은 [unlockedSessionNumber]를 쓴다.
  static int currentWeekNumber(DateTime? startedAt, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final start = startedAt ?? today;
    final startDay = DateTime(start.year, start.month, start.day);
    final todayDay = DateTime(today.year, today.month, today.day);
    final days = todayDay.difference(startDay).inDays;
    if (days < 0) return 1;
    return (days ~/ 7) + 1;
  }

  /// 결제 회차당 수강 기한(주). 8회면 16주.
  static const int deadlineWeeksPerSession = 2;

  static int deadlineWeeks(int totalSessions) {
    if (totalSessions <= 0) return 0;
    return totalSessions * deadlineWeeksPerSession;
  }

  static DateTime expiresAtFromStart(DateTime start, int totalSessions) {
    return dateOnly(start)
        .add(Duration(days: deadlineWeeks(totalSessions) * 7));
  }

  static DateTime? effectiveExpiresAt(EnrollmentRecord enrollment) {
    if (enrollment.expiresAt != null) return enrollment.expiresAt;
    final start = enrollment.createdAt;
    if (start == null) return null;
    return expiresAtFromStart(start, enrollment.totalSessions);
  }

  static int remainingDeadlineWeeks(
    EnrollmentRecord enrollment, {
    DateTime? now,
  }) {
    final expires = effectiveExpiresAt(enrollment);
    if (expires == null) {
      return deadlineWeeks(enrollment.totalSessions);
    }
    final leftDays =
        dateOnly(expires).difference(dateOnly(now ?? DateTime.now())).inDays;
    if (leftDays < 0) return 0;
    return (leftDays + 6) ~/ 7;
  }

  /// 지금 열려 있는 회차. 이수한 다음 회차.
  /// 인강+화상은 체크리스트만 끝나도 다음 회차 인강·퀴즈가 열린다.
  /// 관리자가 정체된 회차 다음을 연 경우에는 그 회차까지 연다.
  static int unlockedSessionNumber(EnrollmentRecord enrollment) {
    if (enrollment.totalSessions > 0 &&
        enrollment.completedSessions >= enrollment.totalSessions) {
      return enrollment.totalSessions;
    }
    var next = enrollment.completedSessions + 1;
    // 체크리스트로 연 회차: N회 체크 완료 → N+1회 개방.
    final fromChecklist = enrollment.checklistUnlockedThrough + 1;
    if (fromChecklist > next) next = fromChecklist;
    if (enrollment.adminUnlockedThrough > next) {
      next = enrollment.adminUnlockedThrough;
    }
    if (enrollment.totalSessions <= 0) return next;
    return next.clamp(1, enrollment.totalSessions);
  }

  /// 인강+퀴즈+화상(일반 글리머). 주니어·재원생 화상은 별점 게이트를 유지한다.
  static bool checklistOpensNextLesson(EnrollmentRecord enrollment) {
    if (enrollment.plan != OnlinePlan.bundle) return false;
    if (isJuniorCourse(enrollment.courseId)) return false;
    if (requiresStudentRating(enrollment.courseId)) return false;
    return true;
  }

  /// 연장 결제가 더하는 기한. 남은 기한과 오늘 중 늦은 날부터 추가 회차만큼 잇는다.
  static DateTime extendedExpiresAt({
    required DateTime? currentExpires,
    required int addedSessions,
    DateTime? now,
    int? addedWeeks,
  }) {
    final clock = dateOnly(now ?? DateTime.now());
    final current = currentExpires == null ? null : dateOnly(currentExpires);
    final base =
        current != null && current.isAfter(clock) ? current : clock;
    final weeks = addedWeeks ?? deadlineWeeks(addedSessions);
    return base.add(Duration(days: weeks * 7));
  }

  /// 상품에 맞는 수강 종료일. 인강만은 회차와 상관없이 고정 기간이다.
  static DateTime expiresAtForPlan(
    DateTime start,
    String plan,
    int totalSessions,
  ) {
    if (OnlinePlan.normalize(plan) == OnlinePlan.lecture) {
      return dateOnly(start)
          .add(Duration(days: OnlinePlan.lectureAccessWeeks * 7));
    }
    return expiresAtFromStart(start, totalSessions);
  }

  /// 성인 인강+화상 패키지 업그레이드. 목표 회차로 올리고 차액만 누적한다.
  /// 진행 회차는 유지하고, 늘어난 회차만큼 수강 기한만 잇는다.
  static Map<String, dynamic> upgradeEnrollmentFields({
    required Map<String, dynamic> previous,
    required int targetSessions,
    required int amount,
    DateTime? now,
  }) {
    final completed = _intValue(previous['completedSessions']);
    final prevTotal = _intValue(previous['totalSessions']);
    final prevPaid = _intValue(previous['paidAmount']);
    final total = targetSessions > prevTotal ? targetSessions : prevTotal;
    final added = (total - prevTotal).clamp(0, total);
    DateTime? currentExpires;
    final raw = previous['expiresAt'];
    if (raw is Timestamp) currentExpires = raw.toDate();
    return {
      'plan': OnlinePlan.bundle,
      'totalSessions': total,
      'completedSessions': completed,
      'remainingSessions': (total - completed).clamp(0, total),
      'paidAmount': prevPaid + amount,
      'isActive': true,
      'isPaid': true,
      'paymentNote': '패키지 업그레이드 차액',
      'expiresAt': Timestamp.fromDate(extendedExpiresAt(
        currentExpires: currentExpires,
        addedSessions: added,
        now: now,
      )),
    };
  }

  /// 연장 결제가 기존 수강에 더하는 값. 진행 회차는 유지하고 횟수와 기한만 늘린다.
  /// 인강만 상품은 횟수를 더하지 않고 수강 기간만 잇는다.
  static Map<String, dynamic> extensionEnrollmentFields({
    required Map<String, dynamic> previous,
    required int addedSessions,
    required int amount,
    DateTime? now,
    String plan = OnlinePlan.bundle,
  }) {
    final completed = _intValue(previous['completedSessions']);
    final prevTotal = _intValue(previous['totalSessions']);
    final prevPaid = _intValue(previous['paidAmount']);
    DateTime? currentExpires;
    final raw = previous['expiresAt'];
    if (raw is Timestamp) currentExpires = raw.toDate();
    final kind = OnlinePlan.resolve(
      stored: plan,
      courseId: previous['courseId']?.toString(),
    );
    if (kind == OnlinePlan.lecture) {
      return {
        'plan': OnlinePlan.lecture,
        'totalSessions': prevTotal,
        'completedSessions': completed,
        'remainingSessions': (prevTotal - completed).clamp(0, 1 << 31),
        'paidAmount': prevPaid + amount,
        'isActive': true,
        'isPaid': true,
        'paymentNote': '수강 연장 결제',
        'expiresAt': Timestamp.fromDate(extendedExpiresAt(
          currentExpires: currentExpires,
          addedSessions: 0,
          addedWeeks: OnlinePlan.lectureAccessWeeks,
          now: now,
        )),
      };
    }
    final total = prevTotal + addedSessions;
    return {
      'plan': kind,
      'totalSessions': total,
      'completedSessions': completed,
      'remainingSessions': (total - completed).clamp(0, total),
      'paidAmount': prevPaid + amount,
      'isActive': true,
      'isPaid': true,
      'paymentNote': '수강 연장 결제',
      'expiresAt': Timestamp.fromDate(extendedExpiresAt(
        currentExpires: currentExpires,
        addedSessions: addedSessions,
        now: now,
      )),
    };
  }

  static bool isSessionUnlocked(
    EnrollmentRecord enrollment,
    int sessionNumber,
  ) {
    if (sessionNumber <= 0) return false;
    if (enrollment.plan == OnlinePlan.lecture) return true;
    // 주니어 순차 잠금 임시 해제: 배정된 회차까지 모두 연다.
    if (!juniorSequentialLockEnabled && isJuniorCourse(enrollment.courseId)) {
      if (enrollment.totalSessions <= 0) return true;
      return sessionNumber <= enrollment.totalSessions;
    }
    return sessionNumber <= unlockedSessionNumber(enrollment);
  }

  /// 회차 타일 잠금. [isSessionUnlocked]와 같다.
  static bool isLessonUnlocked(
    EnrollmentRecord enrollment,
    int sessionNumber,
  ) =>
      isSessionUnlocked(enrollment, sessionNumber);

  static bool isEnrollmentExpired(
    EnrollmentRecord enrollment, {
    DateTime? now,
  }) {
    final expires = enrollment.expiresAt;
    if (expires == null) return false;
    return dateOnly(expires).isBefore(dateOnly(now ?? DateTime.now()));
  }

  static Future<EnrollmentRecord?> myEnrollmentForCourse(String courseId) async {
    final records = await myEnrollments();
    for (final record in records) {
      if (record.courseId == courseId) return record;
    }
    return null;
  }

  static Future<List<OnlineWeek>> weeks(
    String courseId, {
    int ensureThrough = 1,
  }) async {
    try {
      final snapshot = await _firestore
          .collection('online_weeks')
          .where('courseId', isEqualTo: courseId)
          .get();

      final weeks = snapshot.docs
          .map((doc) => OnlineWeek.fromMap(doc.id, doc.data()))
          .map(withCatalogVideo)
          .toList();
      var through = ensureThrough < 1 ? 1 : ensureThrough;
      final catalogCount = catalogLessons(courseId).length;
      if (catalogCount > through) through = catalogCount;
      for (var n = 1; n <= through; n++) {
        if (!weeks.any((week) => week.weekNumber == n)) {
          weeks.add(defaultWeek(courseId, n));
        }
      }
      weeks.sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
      return weeks;
    } catch (e) {
      print('주간 커리큘럼 조회 오류: $e');
      return [defaultWeek1(courseId)];
    }
  }

  static Future<Map<String, List<String>>> weekProgress(
      String enrollmentId) async {
    final records = await weekProgressRecords(enrollmentId);
    return records.map((id, record) => MapEntry(id, record.checkedItemIds));
  }

  static Future<Map<String, WeekProgressRecord>> weekProgressRecords(
      String enrollmentId) async {
    try {
      final snapshot = await _firestore
          .collection('enrollments')
          .doc(enrollmentId)
          .collection('week_progress')
          .get();

      final Map<String, WeekProgressRecord> result = {};
      for (final doc in snapshot.docs) {
        result[doc.id] = WeekProgressRecord.fromMap(doc.id, doc.data());
      }
      return result;
    } catch (e) {
      print('주차 진도 조회 오류: $e');
      return {};
    }
  }

  /// 강사 화면에 보여줄 회차별 인강·문제 체크. 열린 회차와 체크 기록이 있는 회차만.
  static Future<Map<String, List<StudentWeekProgress>>> learningByEnrollment(
    Iterable<EnrollmentRecord> enrollments,
  ) async {
    final unique = <String, EnrollmentRecord>{};
    for (final enrollment in enrollments) {
      unique[enrollment.id] = enrollment;
    }
    if (unique.isEmpty) return {};

    final list = unique.values.toList();
    final throughByCourse = <String, int>{};
    for (final enrollment in list) {
      final fixed = enrollment.course?.fixedSpeakingPrice == true;
      final current = throughByCourse[enrollment.courseId] ?? 1;
      final opened = fixed
          ? enrollment.totalSessions
          : enrollment.plan == OnlinePlan.lecture
              ? catalogLessons(enrollment.courseId).length
              : enrollment.unlockedSessionNumber;
      final next = fixed
          ? opened
          : (opened > enrollment.unlockedSessionNumber
              ? opened
              : enrollment.unlockedSessionNumber);
      throughByCourse[enrollment.courseId] = next > current ? next : current;
    }

    final weeksByCourse = <String, List<OnlineWeek>>{};
    await Future.wait(throughByCourse.entries.map((entry) async {
      final course = OnlineCourse.findById(entry.key);
      if (course != null && course.fixedSpeakingPrice) {
        weeksByCourse[entry.key] = speakingSessionWeeks(course, entry.value);
        return;
      }
      weeksByCourse[entry.key] = await weeks(
        entry.key,
        ensureThrough: entry.value,
      );
    }));

    final result = <String, List<StudentWeekProgress>>{};
    await Future.wait(list.map((enrollment) async {
      final records = await weekProgressRecords(enrollment.id);
      final fixed = enrollment.course?.fixedSpeakingPrice == true;
      result[enrollment.id] = mergeLearningWeeks(
        weeks: weeksByCourse[enrollment.courseId] ?? const [],
        records: records,
        through: fixed
            ? enrollment.totalSessions
            : enrollment.unlockedSessionNumber,
      );
    }));
    return result;
  }

  static List<StudentWeekProgress> mergeLearningWeeks({
    required List<OnlineWeek> weeks,
    required Map<String, WeekProgressRecord> records,
    required int through,
  }) {
    final byNumber = <int, OnlineWeek>{};
    for (final week in weeks) {
      byNumber[week.weekNumber] = week;
    }
    final seen = <String>{};
    final result = <StudentWeekProgress>[];

    for (var n = 1; n <= through; n++) {
      final week = byNumber[n];
      if (week == null) continue;
      seen.add(week.id);
      result.add(StudentWeekProgress.from(week, records[week.id]));
    }

    final extras = records.entries
        .where((entry) => !seen.contains(entry.key))
        .toList()
      ..sort((a, b) => a.value.weekNumber.compareTo(b.value.weekNumber));
    for (final entry in extras) {
      OnlineWeek? week;
      for (final item in weeks) {
        if (item.id == entry.key) {
          week = item;
          break;
        }
      }
      result.add(StudentWeekProgress.from(
        week ?? _weekFromProgress(entry.key, entry.value),
        entry.value,
      ));
    }
    result.sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
    return result;
  }

  static OnlineWeek _weekFromProgress(String weekId, WeekProgressRecord record) {
    return OnlineWeek(
      id: weekId,
      courseId: '',
      weekNumber: record.weekNumber < 1 ? 1 : record.weekNumber,
      title: record.weekTitle,
      description: '',
      videoUrl: record.videoUrl,
      problemLinks: record.problemLinks,
      checklistItems: const [
        WeekChecklistItem(id: 'watch_video', label: '인강 시청하기'),
        WeekChecklistItem(id: 'solve_problems', label: '문제풀이 하기'),
      ],
    );
  }

  static Future<String?> setWeekChecklist({
    required String enrollmentId,
    required String weekId,
    required List<String> checkedItemIds,
    OnlineWeek? week,
    EnrollmentRecord? enrollment,
  }) async {
    try {
      final payload = <String, dynamic>{
        'checkedItemIds': checkedItemIds,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (week != null) {
        payload['weekNumber'] = week.weekNumber;
        payload['weekTitle'] = week.title;
        payload['videoUrl'] = week.videoUrl;
        payload['problemLinks'] = week.problemLinks
            .map((link) => {'title': link.title, 'url': link.url})
            .toList();
      }
      final enrollmentRef =
          _firestore.collection('enrollments').doc(enrollmentId);
      await enrollmentRef
          .collection('week_progress')
          .doc(weekId)
          .set(payload, SetOptions(merge: true));

      // 인강+화상: 이번 회차 체크가 끝나면 다음 회차 인강·퀴즈를 바로 연다.
      final record = enrollment;
      if (record != null &&
          week != null &&
          week.weekNumber > 0 &&
          checklistOpensNextLesson(record) &&
          isWeekReadyToBook(week, checkedItemIds) &&
          week.weekNumber > record.checklistUnlockedThrough) {
        final cap = record.totalSessions > 0
            ? record.totalSessions
            : week.weekNumber;
        final through =
            week.weekNumber > cap ? cap : week.weekNumber;
        if (through > record.checklistUnlockedThrough) {
          await enrollmentRef.set({
            'checklistUnlockedThrough': through,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      }
      return null;
    } catch (e) {
      print('체크리스트 저장 오류: $e');
      return '체크리스트 저장에 실패했습니다.';
    }
  }

  static Future<String?> saveAssignmentPhotos({
    required String enrollmentId,
    required String weekId,
    required List<String> photoUrls,
    OnlineWeek? week,
  }) async {
    try {
      final payload = <String, dynamic>{
        'photoUrls': photoUrls,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (week != null) {
        payload['weekNumber'] = week.weekNumber;
        payload['weekTitle'] = week.title;
      }
      await _firestore
          .collection('enrollments')
          .doc(enrollmentId)
          .collection('week_progress')
          .doc(weekId)
          .set(payload, SetOptions(merge: true));
      return null;
    } catch (e) {
      print('과제 사진 저장 오류: $e');
      return '과제 사진을 저장하지 못했습니다.';
    }
  }

  static Future<String?> uploadAssignmentPhoto({
    required EnrollmentRecord enrollment,
    required OnlineWeek week,
    required Uint8List bytes,
    required String fileName,
    required List<String> currentUrls,
  }) async {
    final user = AuthService.currentUser;
    if (user == null || user.uid != enrollment.userId) {
      return '본인 수강에서만 사진을 올릴 수 있습니다.';
    }
    if (currentUrls.length >= maxAssignmentPhotos) {
      return '사진은 회차마다 $maxAssignmentPhotos장까지 올릴 수 있습니다.';
    }
    final name = fileName.trim().isEmpty ? 'photo.jpg' : fileName.trim();
    final reason = NoticeImages.rejectionReason(
      fileName: name,
      byteLength: bytes.length,
    );
    if (reason != null) return reason;
    // 웹 Storage 업로드는 끝나지 않고 도는 경우가 있어, 줄인 사진을 Firestore에 둔다.
    PreparedNoticeImage prepared;
    try {
      prepared = await prepareNoticeImage(Uint8List.fromList(bytes), name);
    } catch (e) {
      final text = e.toString().replaceFirst('Exception: ', '');
      return text.isEmpty ? '사진을 줄이지 못했습니다.' : text;
    }
    if (prepared.bytes.length > NoticeImages.maxStoredBytes) {
      return '사진을 줄여도 용량이 큽니다. 더 작은 사진으로 다시 올려 주세요.';
    }
    try {
      final doc = _firestore
          .collection('enrollments')
          .doc(enrollment.id)
          .collection('assignment_photos')
          .doc();
      final dataUrl =
          'data:${prepared.mimeType};base64,${base64Encode(prepared.bytes)}';
      await doc.set({
        'weekId': week.id,
        'dataUrl': dataUrl,
        'mimeType': prepared.mimeType,
        'createdAt': FieldValue.serverTimestamp(),
        'expireAt': Timestamp.fromDate(
          DateTime.now().add(
            const Duration(days: assignmentPhotoRetentionDays),
          ),
        ),
      }).timeout(const Duration(seconds: 20));
      final ref = assignmentPhotoRef(enrollment.id, doc.id);
      _assignmentPhotoBytes[ref] = prepared.bytes;
      return saveAssignmentPhotos(
        enrollmentId: enrollment.id,
        weekId: week.id,
        photoUrls: [...currentUrls, ref],
        week: week,
      );
    } on TimeoutException {
      return '사진 저장 시간이 초과되었습니다. 다시 시도해 주세요.';
    } catch (e) {
      print('과제 사진 업로드 오류: $e');
      return '과제 사진을 올리지 못했습니다.';
    }
  }

  static String assignmentPhotoRef(String enrollmentId, String photoId) =>
      '$assignmentPhotoPrefix$enrollmentId/$photoId';

  static ({String enrollmentId, String photoId})? parseAssignmentPhotoRef(
    String ref,
  ) {
    if (!ref.startsWith(assignmentPhotoPrefix)) return null;
    final rest = ref.substring(assignmentPhotoPrefix.length);
    final slash = rest.indexOf('/');
    if (slash <= 0 || slash >= rest.length - 1) return null;
    return (
      enrollmentId: rest.substring(0, slash),
      photoId: rest.substring(slash + 1),
    );
  }

  static Future<Uint8List?> assignmentPhotoBytes(String ref) async {
    final cached = _assignmentPhotoBytes[ref];
    if (cached != null) return cached;
    final parsed = parseAssignmentPhotoRef(ref);
    if (parsed == null) return null;
    try {
      final doc = await _firestore
          .collection('enrollments')
          .doc(parsed.enrollmentId)
          .collection('assignment_photos')
          .doc(parsed.photoId)
          .get()
          .timeout(const Duration(seconds: 15));
      final dataUrl = doc.data()?['dataUrl']?.toString() ?? '';
      final bytes = _decodeDataUrl(dataUrl);
      if (bytes != null) _assignmentPhotoBytes[ref] = bytes;
      return bytes;
    } catch (e) {
      print('과제 사진 읽기 오류: $e');
      return null;
    }
  }

  static Uint8List? _decodeDataUrl(String dataUrl) {
    final comma = dataUrl.indexOf(',');
    if (!dataUrl.startsWith('data:image') || comma < 0) return null;
    try {
      return base64Decode(dataUrl.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  static Future<String?> removeAssignmentPhoto({
    required String enrollmentId,
    required String weekId,
    required String url,
    required List<String> currentUrls,
    OnlineWeek? week,
  }) async {
    final next = List<String>.from(currentUrls)..remove(url);
    final error = await saveAssignmentPhotos(
      enrollmentId: enrollmentId,
      weekId: weekId,
      photoUrls: next,
      week: week,
    );
    if (error != null) return error;
    final parsed = parseAssignmentPhotoRef(url);
    if (parsed == null) return null;
    try {
      await _firestore
          .collection('enrollments')
          .doc(parsed.enrollmentId)
          .collection('assignment_photos')
          .doc(parsed.photoId)
          .delete();
      _assignmentPhotoBytes.remove(url);
    } catch (e) {
      print('과제 사진 삭제 오류: $e');
    }
    return null;
  }

  /// 강사가 회차를 열 때 과제 체크와 사진을 읽는다.
  static Future<WeekProgressRecord?> progressForBooking(WeekBooking booking) async {
    if (booking.userId.isEmpty || booking.courseId.isEmpty) return null;
    final teacherUid = booking.nativeTeacherUid.trim().isNotEmpty
        ? booking.nativeTeacherUid.trim()
        : booking.teacherId.trim();
    if (teacherUid.isEmpty || booking.weekId.isEmpty) return null;
    final enrollments = await listEnrollments(teacherUid: teacherUid);
    EnrollmentRecord? match;
    for (final item in enrollments) {
      if (item.userId == booking.userId && item.courseId == booking.courseId) {
        match = item;
        break;
      }
    }
    if (match == null) return null;
    final records = await weekProgressRecords(match.id);
    return records[booking.weekId];
  }

  static Map<String, dynamic> _weekPayload({
    required String courseId,
    required int weekNumber,
    required String title,
    String description = '',
    required String videoUrl,
    required List<WeekProblemLink> problemLinks,
    required List<WeekChecklistItem> checklistItems,
  }) {
    return {
      'courseId': courseId,
      'weekNumber': weekNumber,
      'title': title.trim(),
      'description': description.trim(),
      'videoUrl': UrlUtil.normalizeVideoUrl(videoUrl),
      'problemLinks': problemLinks
          .where((e) => e.url.trim().isNotEmpty)
          .map((e) => {
                'title': e.title.trim().isEmpty ? '문제풀이' : e.title.trim(),
                'url': e.url.trim(),
              })
          .toList(),
      'checklistItems': checklistItems
          .where((e) => e.label.trim().isNotEmpty)
          .map((e) => {
                'id': e.id.trim().isEmpty
                    ? 'item_${e.label.hashCode.abs()}'
                    : e.id.trim(),
                'label': e.label.trim(),
              })
          .toList(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  static Future<String?> _weekNumberTaken({
    required String courseId,
    required int weekNumber,
    String? exceptWeekId,
  }) async {
    final existing = await weeks(courseId);
    final taken = existing.any(
        (week) => week.weekNumber == weekNumber && week.id != exceptWeekId);
    if (taken) return '이미 같은 회차 번호가 등록되어 있습니다.';
    return null;
  }

  static Future<String?> addWeek({
    required String courseId,
    required int weekNumber,
    required String title,
    String description = '',
    required String videoUrl,
    List<WeekProblemLink> problemLinks = const [],
    List<WeekChecklistItem> checklistItems = const [],
  }) async {
    if (weekNumber < 1) return '회차 번호는 1 이상이어야 합니다.';
    if (title.trim().isEmpty) return '회차 제목을 입력해주세요.';
    final duplicate = await _weekNumberTaken(
        courseId: courseId, weekNumber: weekNumber);
    if (duplicate != null) return duplicate;

    try {
      final payload = _weekPayload(
        courseId: courseId,
        weekNumber: weekNumber,
        title: title,
        description: description,
        videoUrl: videoUrl,
        problemLinks: problemLinks,
        checklistItems: checklistItems,
      );
      payload['createdAt'] = FieldValue.serverTimestamp();
      await _firestore.collection('online_weeks').add(payload);
      return null;
    } catch (e) {
      print('주차 등록 오류: $e');
      return '주간 학습 등록에 실패했습니다.';
    }
  }

  static Future<String?> updateWeek({
    required String weekId,
    required String courseId,
    required int weekNumber,
    required String title,
    String description = '',
    required String videoUrl,
    List<WeekProblemLink> problemLinks = const [],
    List<WeekChecklistItem> checklistItems = const [],
  }) async {
    if (weekNumber < 1) return '회차 번호는 1 이상이어야 합니다.';
    if (title.trim().isEmpty) return '회차 제목을 입력해주세요.';
    final duplicate = await _weekNumberTaken(
      courseId: courseId,
      weekNumber: weekNumber,
      exceptWeekId: weekId,
    );
    if (duplicate != null) return duplicate;

    try {
      await _firestore.collection('online_weeks').doc(weekId).set(
            _weekPayload(
              courseId: courseId,
              weekNumber: weekNumber,
              title: title,
              description: description,
              videoUrl: videoUrl,
              problemLinks: problemLinks,
              checklistItems: checklistItems,
            ),
            SetOptions(merge: true),
          );
      return null;
    } catch (e) {
      print('주차 수정 오류: $e');
      return '주간 학습 수정에 실패했습니다.';
    }
  }

  static Future<String?> deleteWeek(String weekId) async {
    try {
      await _firestore.collection('online_weeks').doc(weekId).delete();
      return null;
    } catch (e) {
      print('주차 삭제 오류: $e');
      return '주간 학습 삭제에 실패했습니다.';
    }
  }

  /// 예약 칸은 30분 간격. 오전 7시 30분부터 밤 11:00까지. 마지막 11:30은 두지 않는다.
  /// 실제 수업 길이는 예약의 [lessonMinutes](없으면 과정 기본)로 두고,
  /// 강사 정산은 그 분에 맞는 [TeacherFeeSchedule]로 책정한다.
  static List<String> get bookingTimeSlots => TeacherClassBands.timeSlots;

  /// 일반·재원생 기본 수업 길이.
  static const int lessonMinutes = 20;

  /// 주니어 화상은 30분. 재원생은 배정/예약에 20·30을 둘 수 있다.
  static const int juniorLessonMinutes = 30;

  static const List<int> lessonMinuteOptions = [lessonMinutes, juniorLessonMinutes];

  static bool isJuniorCourse(String courseId) =>
      courseId.startsWith('junior_');

  /// 재원생 프리토킹은 배정마다 20·30분을 고를 수 있다.
  static bool allowsSelectableLessonMinutes(String courseId) =>
      courseId == OnlineCourse.enrolledFreeTalk.id;

  /// 일시적으로 주니어 회차 순차 잠금을 끈다. 다시 켤 때 true로 돌린다.
  static const bool juniorSequentialLockEnabled = false;

  /// 주니어·재원생 화상은 수강생 별점이 있어야 수강 완료와 강사 수당이 확정된다.
  static bool requiresStudentRating(String courseId) =>
      isJuniorCourse(courseId) || courseId == OnlineCourse.enrolledFreeTalk.id;

  /// 한 결제분(배정된 전체 회차)을 모두 마친 수강.
  /// 개별 회차가 아니라 totalSessions까지 이수한 패키지 단위다.
  static bool isPackageFinished(EnrollmentRecord enrollment) {
    if (!enrollment.isActive) return false;
    if (enrollment.totalSessions <= 0) return false;
    return enrollment.remainingSessions <= 0;
  }

  static List<EnrollmentRecord> activePackages(
    Iterable<EnrollmentRecord> records,
  ) {
    return records
        .where((item) => item.isActive && !isPackageFinished(item))
        .toList();
  }

  static List<EnrollmentRecord> finishedPackages(
    Iterable<EnrollmentRecord> records,
  ) {
    return records.where(isPackageFinished).toList();
  }

  /// 수강생이 고르거나 레벨테스트로 받은 주니어 레벨을 회원 정보에 남긴다.
  /// 메인 관리자는 그 수강생의 주니어 배정에도 같은 레벨을 적는다.
  static Future<String?> saveJuniorLevel({
    required String userId,
    required JuniorLevel level,
  }) async {
    if (userId.isEmpty) return '회원 정보가 올바르지 않습니다.';
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    final owner = await AuthService.isAdmin();
    if (user.uid != userId && !owner) return '본인 레벨만 저장할 수 있습니다.';
    try {
      await _firestore.collection('members').doc(userId).set({
        ...level.toMap(),
        'juniorLevelUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (owner) {
        final docs = await _firestore
            .collection('enrollments')
            .where('userId', isEqualTo: userId)
            .get();
        for (final doc in docs.docs) {
          final courseId = doc.data()['courseId']?.toString() ?? '';
          if (!isJuniorCourse(courseId)) continue;
          await doc.reference.set({
            ...level.toMap(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      }
      return null;
    } catch (e) {
      print('주니어 레벨 저장 오류: $e');
      return '레벨을 저장하지 못했습니다.';
    }
  }

  /// 과정 기본 수업 길이. 주니어 30분, 그 외(일반·재원생 기본) 20분.
  static int lessonMinutesForCourse(String courseId) =>
      isJuniorCourse(courseId) ? juniorLessonMinutes : lessonMinutes;

  /// 예약·배정에 쓸 수업 분. 저장된 값이 있으면 20/30으로 맞추고, 없으면 과정 기본.
  static int resolveLessonMinutes({
    required String courseId,
    int? storedMinutes,
    int? enrollmentMinutes,
  }) {
    final raw = storedMinutes ?? enrollmentMinutes;
    if (raw != null && raw > 0) {
      return raw >= juniorLessonMinutes ? juniorLessonMinutes : lessonMinutes;
    }
    return lessonMinutesForCourse(courseId);
  }

  /// 20분 기본 수당. 레거시·표시용 별칭.
  static const int lessonPayWon = TeacherFeeSchedule.default20Won;

  /// 30분 기본 수당.
  static const int lessonPay30Won = TeacherFeeSchedule.default30Won;

  /// 수업 시작 이 시간 전까지는 수강생이 예약을 취소하거나 옮길 수 있다.
  static const Duration bookingChangeLead = Duration(hours: 3);

  /// 고정 수업은 하루 전까지만 대체 시간을 고를 수 있다.
  static const Duration fixedBookingChangeLead = FixedWeeklySchedule.changeLead;

  /// 강사 문서의 20분 회차 수당. 없으면 기본 10,000원.
  static int lessonFeeWonOf(Map<String, dynamic>? data) =>
      TeacherFeeSchedule.fromTeacher(data).fee20Won;

  /// 강사 문서의 30분 회차 수당. 없으면 기본 15,000원.
  static int lessonFee30WonOf(Map<String, dynamic>? data) =>
      TeacherFeeSchedule.fromTeacher(data).fee30Won;

  static TeacherFeeSchedule feeScheduleOf(Map<String, dynamic>? data) =>
      TeacherFeeSchedule.fromTeacher(data);

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 해당 날짜가 속한 주의 월요일.
  static DateTime weekStart(DateTime d) {
    final day = dateOnly(d);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  static String formatBookingDate(DateTime d) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final day = AppLanguage.instance.translate(weekdays[d.weekday - 1]);
    return '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')} ($day)';
  }

  static String formatBookingTime(String time) {
    final parts = time.split(':');
    final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final minute = parts.length > 1 ? parts[1].padLeft(2, '0') : '00';
    final period = hour >= 12 ? 'PM' : 'AM';
    var hour12 = hour % 12;
    if (hour12 == 0) hour12 = 12;
    return '$hour12:$minute $period';
  }

  static DateTime? bookingStart(WeekBooking booking) =>
      bookingDateTime(booking.date, booking.time);

  static int compareBookingStart(WeekBooking a, WeekBooking b) {
    final as = bookingStart(a) ?? a.date;
    final bs = bookingStart(b) ?? b.date;
    final byTime = as.compareTo(bs);
    if (byTime != 0) return byTime;
    final byWeek = a.weekNumber.compareTo(b.weekNumber);
    if (byWeek != 0) return byWeek;
    return a.id.compareTo(b.id);
  }

  /// 수업 시간이 지났거나 취소된 예약. 강사 목록에서는 완료 묶음으로 내린다.
  static bool bookingHasEnded(WeekBooking booking, {DateTime? now}) {
    if (booking.status == 'rejected' || booking.isCancelled) return true;
    if (!booking.isConfirmed) return false;
    final start = bookingStart(booking);
    if (start == null) return false;
    final clock = now ?? DateTime.now();
    return clock.isAfter(start.add(Duration(minutes: booking.lessonMinutes)));
  }

  static bool sessionHasEnded(OnlineSession? session) =>
      session != null && (session.isFinished || session.isStale);

  /// 수업 종료 처리가 끝난 예약.
  /// 별점 필수 과정(주니어·재원생): 수강생 별점이 있으면 완료.
  /// (강사가 수업일 전에 종료해도 별점만 끝나면 수강완료로 본다.)
  /// 강사 피드백은 선택. 그 외 과정은 세션 종료 또는 수업 시각 경과.
  /// 취소·거절은 게이트용으로 닫힌 것으로 보되, 완료 목록에는
  /// [bookingIsLessonComplete]를 쓴다.
  static bool bookingIsClosed(
    WeekBooking booking, {
    OnlineSession? session,
    bool rated = false,
    DateTime? now,
  }) {
    if (booking.status == 'rejected' || booking.isCancelled) return true;
    if (!booking.isConfirmed) return false;
    final endedBySession = sessionHasEnded(session);
    if (requiresStudentRating(booking.courseId)) {
      // 별점이 끝이면 완료. 미래 회차를 미리 종료한 뒤에도 수강완료칸으로 간다.
      return rated;
    }
    if (endedBySession) return true;
    return bookingHasEnded(booking, now: now);
  }

  /// 완료된 수업 목록용. 취소·거절은 완료가 아니다.
  /// 화상 종료 + 강사 피드백 + (별점 필수 과정은) 수강생 별점까지 있어야 한다.
  /// 별점은 종료 뒤에만 열리므로, 세션 문서가 없어도 별점이 있으면 종료로 본다.
  static bool bookingIsLessonComplete(
    WeekBooking booking, {
    OnlineSession? session,
    bool rated = false,
    bool feedbackWritten = false,
    DateTime? now,
  }) {
    if (booking.status == 'rejected' || booking.isCancelled) return false;
    if (!booking.isConfirmed) return false;
    if (!feedbackWritten) return false;
    final endedBySession = sessionHasEnded(session);
    if (requiresStudentRating(booking.courseId)) {
      if (!rated) return false;
      return endedBySession || rated;
    }
    if (endedBySession) return true;
    return bookingHasEnded(booking, now: now);
  }

  /// 강사가 종료했거나 별점 창이 열린 상태. 수강생 화면의 '진행 중' 대신 쓴다.
  static bool bookingAwaitingStudentRating(
    WeekBooking booking, {
    OnlineSession? session,
    bool rated = false,
    bool canStudentRate = false,
  }) {
    if (!requiresStudentRating(booking.courseId)) return false;
    if (!booking.isConfirmed) return false;
    if (rated) return false;
    if (canStudentRate) return true;
    return sessionHasEnded(session);
  }

  static bool canStudentChangeBooking(WeekBooking booking, {DateTime? now}) {
    if (booking.status != 'pending' && booking.status != 'confirmed') {
      return false;
    }
    final start = bookingDateTime(booking.date, booking.time);
    if (start == null) return false;
    final clock = now ?? DateTime.now();
    final lead =
        booking.fixedSchedule ? fixedBookingChangeLead : bookingChangeLead;
    return !clock.isAfter(start.subtract(lead));
  }

  /// 고정 수업은 대체 시간 없이 취소하지 못한다. 다른 수업은 이 제한이 없다.
  static String? fixedCancelWithoutReplacement(WeekBooking booking) {
    if (!booking.fixedSchedule) return null;
    return '대체 시간을 고르지 않으면 취소할 수 없습니다.';
  }

  static DateTime? bookingDateTime(DateTime date, String time) {
    final parts = time.trim().split(':');
    if (parts.isEmpty) return null;
    final hour = int.tryParse(parts[0]);
    if (hour == null) return null;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final day = dateOnly(date);
    return DateTime(day.year, day.month, day.day, hour, minute);
  }

  static String formatSessionCountdown(OnlineSession session) {
    if (session.isLiveNow) return '수업 중';
    if (session.isStale) return '시간 초과';
    if (session.isFinished) return '수업 종료';
    final at = session.scheduledAt;
    if (at == null) return '수업 예정';
    final diff = at.difference(DateTime.now());
    if (diff.inSeconds <= 0) {
      return diff.inMinutes.abs() <= lessonMinutes
          ? '시작 시각입니다'
          : '수업 예정';
    }
    if (diff.inMinutes < 60) return '${diff.inMinutes}분 후';
    if (diff.inHours < 24) {
      final hours = diff.inHours;
      final minutes = diff.inMinutes % 60;
      return minutes == 0 ? '$hours시간 후' : '$hours시간 $minutes분 후';
    }
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    return hours == 0 ? '$days일 후' : '$days일 $hours시간 후';
  }

  /// 열린 회차의 예약 가능일. 오늘부터 2주, 수강 기한을 넘기지 않는다.
  static List<DateTime> remainingBookingDates({
    required DateTime? enrollmentStart,
    required int weekNumber,
    DateTime? now,
    DateTime? expiresAt,
    int horizonDays = 13,
  }) {
    if (weekNumber < 1) return [];
    final today = dateOnly(now ?? DateTime.now());
    var first = today;
    if (enrollmentStart != null) {
      final start = dateOnly(enrollmentStart);
      if (start.isAfter(first)) first = start;
    }
    final span = horizonDays < 0 ? 0 : horizonDays;
    var last = today.add(Duration(days: span));
    if (expiresAt != null) {
      final exp = dateOnly(expiresAt);
      if (exp.isBefore(last)) last = exp;
    }
    if (last.isBefore(first)) return [];
    final dates = <DateTime>[];
    for (var d = first; !d.isAfter(last); d = d.add(const Duration(days: 1))) {
      dates.add(d);
    }
    return dates;
  }

  static List<String> remainingTimeSlots(DateTime date, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final day = dateOnly(date);
    if (day.isAfter(dateOnly(current))) return List.of(bookingTimeSlots);
    if (day.isBefore(dateOnly(current))) return [];
    final hm =
        '${current.hour.toString().padLeft(2, '0')}:${current.minute.toString().padLeft(2, '0')}';
    return bookingTimeSlots.where((slot) => slot.compareTo(hm) > 0).toList();
  }

  /// 지금 수업 알림을 띄울 확정 예약. 시작 5분 전 ~ 수업 종료까지.
  static List<WeekBooking> dueLessonAlerts(
    List<WeekBooking> bookings, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    return bookings.where((booking) {
      if (!booking.isConfirmed) return false;
      final at = bookingDateTime(booking.date, booking.time);
      if (at == null) return false;
      final from = at.subtract(const Duration(minutes: 5));
      final to = at.add(Duration(minutes: lessonMinutes));
      return !current.isBefore(from) && current.isBefore(to);
    }).toList();
  }

  static Future<List<WeekBooking>> weekBookingsForUser(String userId) async {
    if (userId.isEmpty) return [];
    try {
      final staffUid = await AuthService.currentStaffUid();
      final teacherView = staffUid.isNotEmpty &&
          staffUid != userId &&
          await AuthService.isStaff() &&
          !await AuthService.isAdmin();
      if (teacherView) {
        final byId = <String, WeekBooking>{};
        for (final field in const [
          'teacherId',
          'nativeTeacherUid',
          'rosterTeacherId',
        ]) {
          final snapshot = await _firestore
              .collection('week_bookings')
              .where(field, isEqualTo: staffUid)
              .get();
          for (final doc in snapshot.docs) {
            final booking = WeekBooking.fromMap(doc.id, doc.data());
            if (booking.userId == userId) byId[booking.id] = booking;
          }
        }
        final list = byId.values.toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      }
      final snapshot = await _firestore
          .collection('week_bookings')
          .where('userId', isEqualTo: userId)
          .get();
      final list = snapshot.docs
          .map((doc) => WeekBooking.fromMap(doc.id, doc.data()))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (e) {
      print('회원 예약 조회 오류: $e');
      return [];
    }
  }

  static Future<List<WeekBooking>> myAllWeekBookings() async {
    final user = AuthService.currentUser;
    if (user == null) return [];
    return weekBookingsForUser(user.uid);
  }

  static Future<List<WeekBooking>> myWeekBookings({
    required String courseId,
  }) async {
    final user = AuthService.currentUser;
    if (user == null) return [];
    try {
      final snapshot = await _firestore
          .collection('week_bookings')
          .where('userId', isEqualTo: user.uid)
          .where('courseId', isEqualTo: courseId)
          .get();
      final list = snapshot.docs
          .map((doc) => WeekBooking.fromMap(doc.id, doc.data()))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (e) {
      print('내 예약 조회 오류: $e');
      return [];
    }
  }

  static Future<List<WeekBooking>> staffWeekBookings(
      {bool mineOnly = false}) async {
    try {
      QuerySnapshot snapshot;
      final uid = await AuthService.currentStaffUid();
      if (!mineOnly && await AuthService.isAdmin()) {
        snapshot = await _firestore.collection('week_bookings').get();
      } else {
        if (uid.isEmpty) return [];
        final byId = <String, QueryDocumentSnapshot>{};
        void add(QuerySnapshot snap) {
          for (final doc in snap.docs) {
            byId[doc.id] = doc;
          }
        }

        add(await _firestore
            .collection('week_bookings')
            .where('teacherId', isEqualTo: uid)
            .get());
        add(await _firestore
            .collection('week_bookings')
            .where('nativeTeacherUid', isEqualTo: uid)
            .get());
        add(await _firestore
            .collection('week_bookings')
            .where('rosterTeacherId', isEqualTo: uid)
            .get());
        final list = byId.values
            .map((doc) => WeekBooking.fromMap(
                doc.id, doc.data() as Map<String, dynamic>))
            .toList();
        list.sort((a, b) {
          if (a.status == 'pending' && b.status != 'pending') return -1;
          if (a.status != 'pending' && b.status == 'pending') return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        return list;
      }
      final list = snapshot.docs
          .map((doc) =>
              WeekBooking.fromMap(doc.id, doc.data() as Map<String, dynamic>))
          .toList();
      list.sort((a, b) {
        if (a.status == 'pending' && b.status != 'pending') return -1;
        if (a.status != 'pending' && b.status == 'pending') return 1;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    } catch (e) {
      print('예약 목록 조회 오류: $e');
      return [];
    }
  }

  static Future<List<WeekBooking>> weekBookingsForTeacher(
      String teacherUid) async {
    if (teacherUid.isEmpty) return [];
    try {
      final byId = <String, WeekBooking>{};
      void addDocs(QuerySnapshot snapshot) {
        for (final doc in snapshot.docs) {
          final booking = WeekBooking.fromMap(
              doc.id, doc.data() as Map<String, dynamic>);
          if (booking.teacherId == teacherUid ||
              booking.nativeTeacherUid == teacherUid ||
              booking.rosterTeacherId == teacherUid) {
            byId[booking.id] = booking;
          }
        }
      }

      if (await AuthService.isAdmin()) {
        addDocs(await _firestore.collection('week_bookings').get());
      } else {
        addDocs(await _firestore
            .collection('week_bookings')
            .where('teacherId', isEqualTo: teacherUid)
            .get());
        addDocs(await _firestore
            .collection('week_bookings')
            .where('nativeTeacherUid', isEqualTo: teacherUid)
            .get());
        addDocs(await _firestore
            .collection('week_bookings')
            .where('rosterTeacherId', isEqualTo: teacherUid)
            .get());
      }
      final list = byId.values.toList();
      list.sort((a, b) => b.date.compareTo(a.date));
      return list;
    } catch (e) {
      print('강사 수업 이력 조회 오류: $e');
      return [];
    }
  }

  /// 이미 넣은 주니어 시간을 수강 문서에 적어, 운영자 화면에서도 회차 날짜가 보이게 한다.
  static Future<void> publishFixedSessionPlans(String teacherUid) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'asia-northeast3')
          .httpsCallable('publishFixedSessionPlans');
      await callable.call({'teacherUid': teacherUid});
    } catch (e) {
      print('고정 수업 일정 공개 생략: $e');
    }
  }

  static Future<void> sweepExpiredFixedHolds(String teacherUid) async {
    if (teacherUid.isEmpty) return;
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'asia-northeast3')
          .httpsCallable('sweepExpiredFixedHolds');
      await callable.call({'teacherUid': teacherUid});
    } catch (e) {
      print('만료된 고정 시간 정리 생략: $e');
    }
  }

  /// 연장 결제 때 새 4주(또는 12주)가 시작되는 날. 마지막 수업 다음 날.
  static Future<DateTime?> fixedExtensionStart(String courseId) async {
    final existing = await myWeekBookings(courseId: courseId);
    DateTime? latest;
    for (final booking in existing) {
      if (booking.isCancelled || booking.status == 'rejected') continue;
      final day = dateOnly(booking.date);
      if (latest == null || day.isAfter(latest)) latest = day;
    }
    if (latest == null) return null;
    return latest.add(const Duration(days: 1));
  }

  static Future<int> _nextFixedWeekNumber(String courseId) async {
    final existing = await myWeekBookings(courseId: courseId);
    var maxWeek = 0;
    for (final booking in existing) {
      if (booking.isCancelled || booking.status == 'rejected') continue;
      if (booking.weekNumber > maxWeek) maxWeek = booking.weekNumber;
    }
    return maxWeek + 1;
  }

  static Future<String?> confirmFixedSchedule(String orderId) async {
    if (orderId.isEmpty) return '주문을 찾을 수 없습니다.';
    try {
      final snap = await _firestore
          .collection('week_bookings')
          .where('orderId', isEqualTo: orderId)
          .get();
      for (final doc in snap.docs) {
        final data = doc.data();
        if (data['fixedSchedule'] != true) continue;
        if (data['status']?.toString() != 'pending') continue;
        await doc.reference.update({
          'status': 'confirmed',
          'confirmedAt': FieldValue.serverTimestamp(),
          'confirmedBy': '결제',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      return null;
    } catch (e) {
      print('고정 스케줄 확정 오류: $e');
      return '고정 시간을 확정하지 못했습니다.';
    }
  }

  /// 결제되지 않은 고정 시간 점유를 다시 연다.
  static Future<String?> releaseUnpaidFixedHold(String orderId) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    if (orderId.isEmpty) return null;
    try {
      final payment =
          await _firestore.collection('payments').doc(orderId).get();
      final status = payment.data()?['status']?.toString() ?? '';
      if (status == 'paid' || status == 'authorized') return null;
      final bookings = await myAllWeekBookings();
      for (final booking in bookings) {
        if (booking.orderId != orderId || !booking.fixedSchedule) continue;
        if (!booking.isPending) continue;
        await _releaseOneFixedHold(booking);
      }
      return null;
    } catch (e) {
      print('고정 시간 점유 해제 오류: $e');
      return '잡아 둔 시간을 비우지 못했습니다.';
    }
  }

  static Future<void> _releaseOneFixedHold(WeekBooking booking) async {
    final ref = _firestore.collection('week_bookings').doc(booking.id);
    await _firestore.runTransaction((transaction) async {
      final snap = await transaction.get(ref);
      if (!snap.exists) return;
      final data = snap.data() ?? {};
      if (data['status']?.toString() != 'pending') return;
      if (data['fixedSchedule'] != true) return;
      final teacherUid = data['teacherId']?.toString() ??
          data['nativeTeacherUid']?.toString() ??
          '';
      final time = data['time']?.toString() ?? '';
      DateTime? day;
      final dateRaw = data['date'];
      if (dateRaw is Timestamp) day = dateOnly(dateRaw.toDate());
      DocumentReference<Map<String, dynamic>>? occRef;
      DocumentSnapshot<Map<String, dynamic>>? occ;
      if (teacherUid.isNotEmpty && day != null && time.isNotEmpty) {
        occRef = TeacherScheduleService.occupiedRef(teacherUid, day, time);
        occ = await transaction.get(occRef);
      }
      transaction.update(ref, {
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancelledBy': 'student',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (occRef != null && occ != null && occ.exists) {
        final occBooking = occ.data()?['bookingId']?.toString() ?? '';
        if (occBooking.isEmpty || occBooking == ref.id) {
          transaction.delete(occRef);
        }
      }
    });
  }

  /// 결제 전에 고른 매주 시간을, 결제한 주 수만큼 선생님 스케줄에 넣어 둔다.
  static Future<String?> holdFixedSchedule({
    required String orderId,
    required OnlineCourse course,
    required OnlineNativeTeacher teacher,
    required List<WeeklySlot> slots,
    required bool extension,
    DateTime? startsOn,
  }) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    final shape = FixedWeeklySchedule.shapeFor(course);
    if (shape == null) return '고정 시간을 정하는 수업이 아닙니다.';
    if (slots.length != shape.slotsPerWeek) {
      return '매주 시간을 ${shape.slotsPerWeek}개 고른 뒤에 결제할 수 있습니다.';
    }
    if (!FixedWeeklySchedule.sameClockTime(slots)) {
      return '결제한 회차는 모두 같은 시간이어야 합니다.';
    }
    final member = await AuthService.currentMemberDoc();
    final phone = member?['phone']?.toString() ?? '';
    if (!PhoneUtil.isValid(phone)) {
      return '예약 확정 문자를 받으려면 내 강의실에서 휴대폰 번호를 먼저 등록해 주세요.';
    }
    final teacherUid = await TeacherScheduleService.resolveTeacherUid(
      nativeTeacherUid: teacher.accountUid,
      nativeTeacherId: teacher.id,
    );
    if (teacherUid.isEmpty) return '선택한 강사 계정으로 예약할 수 없습니다.';

    await sweepExpiredFixedHolds(teacherUid);
    final previous = await myWeekBookings(courseId: course.id);
    for (final booking in previous) {
      if (!booking.fixedSchedule || !booking.isPending) continue;
      if (booking.orderId.isEmpty || booking.orderId == orderId) continue;
      final payment = await _firestore
          .collection('payments')
          .doc(booking.orderId)
          .get();
      final status = payment.data()?['status']?.toString() ?? '';
      if (status == 'paid' || status == 'authorized') continue;
      await _releaseOneFixedHold(booking);
    }

    final notBefore =
        extension ? await fixedExtensionStart(course.id) : null;
    final weekNumber = extension ? await _nextFixedWeekNumber(course.id) : 1;
    final now = DateTime.now();
    if (startsOn != null &&
        FixedWeeklySchedule.dateOnly(startsOn)
            .isBefore(FixedWeeklySchedule.dateOnly(now))) {
      return '시작일은 오늘 이후로 정해 주세요.';
    }
    final availability = await TeacherScheduleService.load(teacherUid);
    if (!FixedWeeklySchedule.patternFits(
      availability: availability,
      slots: slots,
      weeks: shape.weeks,
      now: now,
      notBefore: notBefore,
      startsOn: startsOn,
    )) {
      return '고른 시간 중 이미 예약되었거나 선생님이 닫아 둔 날이 있습니다. 다른 시간을 선택해 주세요.';
    }
    final lessons = FixedWeeklySchedule.lessons(
      slots: slots,
      weeks: shape.weeks,
      now: now,
      notBefore: notBefore,
      startsOn: startsOn,
    );
    if (lessons.length != shape.sessions) {
      return '고정 시간을 만들지 못했습니다. 다시 선택해 주세요.';
    }

    try {
      final bookingRefs = [
        for (var i = 0; i < lessons.length; i++)
          _firestore.collection('week_bookings').doc(),
      ];
      final occRefs = [
        for (final lesson in lessons)
          TeacherScheduleService.occupiedRef(
            teacherUid,
            lesson.date,
            lesson.time,
          ),
      ];
      final closedRefs = [
        for (final lesson in lessons)
          _firestore.collection('teacher_closed_slots').doc(
                TeacherScheduleService.docId(
                  teacherUid,
                  lesson.date,
                  lesson.time,
                ),
              ),
      ];
      final holdUntil = Timestamp.fromDate(now.add(FixedWeeklySchedule.holdFor));
      final displayName = AuthService.profileDisplayName(
        member,
        fallback: user.displayName ?? '',
      );
      await _firestore.runTransaction((transaction) async {
        final occSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
        final closedSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (var i = 0; i < lessons.length; i++) {
          occSnaps.add(await transaction.get(occRefs[i]));
          closedSnaps.add(await transaction.get(closedRefs[i]));
        }
        for (var i = 0; i < lessons.length; i++) {
          if (closedSnaps[i].exists) {
            throw StateError(
              '선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.',
            );
          }
          if (occSnaps[i].exists) {
            throw StateError('이미 예약된 시간입니다. 다른 시간을 선택해 주세요.');
          }
        }
        for (var i = 0; i < lessons.length; i++) {
          final lesson = lessons[i];
          final number = weekNumber + i;
          final scheduled = bookingDateTime(lesson.date, lesson.time);
          transaction.set(bookingRefs[i], {
            'userId': user.uid,
            'memberName': displayName,
            'email': user.email ?? '',
            'phone': PhoneUtil.normalize(phone),
            'courseId': course.id,
            'weekId': 'native_speaking_session_$number',
            'weekNumber': number,
            'weekTitle': '$number회 회화',
            'date': Timestamp.fromDate(dateOnly(lesson.date)),
            'time': lesson.time,
            'dateKey': TeacherScheduleService.dateKey(lesson.date),
            if (scheduled != null)
              'scheduledAt': Timestamp.fromDate(scheduled),
            'lessonMinutes': lessonMinutesForCourse(course.id),
            'status': 'pending',
            'teacherId': teacherUid,
            'nativeTeacherId': teacher.id,
            'nativeTeacherName': teacher.name,
            'nativeTeacherUid': teacherUid,
            'assignedTeacherUid': teacherUid,
            'assignedTeacherName': teacher.name,
            'isSubstitute': false,
            'fixedSchedule': true,
            'orderId': orderId,
            'holdUntil': holdUntil,
            'createdAt': FieldValue.serverTimestamp(),
          });
          transaction.set(occRefs[i], {
            ...TeacherScheduleService.occupiedPayload(
              teacherUid: teacherUid,
              date: lesson.date,
              time: lesson.time,
              bookingId: bookingRefs[i].id,
              userId: user.uid,
            ),
            'holdUntil': holdUntil,
          });
        }
      });
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('고정 시간 반영 오류: $e');
      return '선생님 스케줄에 시간을 넣지 못했습니다. 다른 시간을 선택해 주세요.';
    }
  }

  /// 결제 없이 배정된 주니어·재원생 화상의 매주 시간을 메인 관리자가 넣는다.
  ///
  /// 선생님의 수업 가능 시간과 상관없이 요일과 시각을 고른다.
  /// 그 시각에 이미 다른 수업이 있으면 넣지 않는다.
  static Future<String?> placeAdminFixedSchedule({
    required String userId,
    required String email,
    required String memberName,
    required String phone,
    required String courseId,
    required int totalSessions,
    required OnlineNativeTeacher teacher,
    required List<WeeklySlot> slots,
    DateTime? startsOn,
  }) async {
    if (!await AuthService.isAdmin()) {
      return '메인 관리자만 수업 시간을 정할 수 있습니다.';
    }
    if (userId.isEmpty) return '회원 정보가 올바르지 않습니다.';
    final course = OnlineCourse.findById(courseId);
    if (course == null || !course.fixedSpeakingPrice) {
      return '고정 시간을 정하는 수업이 아닙니다.';
    }
    final shape = FixedWeeklySchedule.shapeFor(course);
    if (shape == null) return '이 과정의 매주 횟수를 알 수 없습니다.';
    if (totalSessions <= 0 || totalSessions % shape.slotsPerWeek != 0) {
      return '전체 회차는 주 ${shape.slotsPerWeek}회의 배수여야 합니다.';
    }
    final weeks = totalSessions ~/ shape.slotsPerWeek;
    if (slots.length != shape.slotsPerWeek ||
        !FixedWeeklySchedule.sameClockTime(slots)) {
      return '요일을 ${shape.slotsPerWeek}개 고르고, 같은 시간을 정해 주세요.';
    }
    if (!TeacherClassBands.timeSlots.contains(slots.first.time)) {
      return '선택할 수 없는 시간입니다.';
    }
    var teacherUid = teacher.accountUid.trim();
    if (teacherUid.isEmpty) {
      teacherUid = await TeacherScheduleService.resolveTeacherUid(
        nativeTeacherUid: teacher.accountUid,
        nativeTeacherId: teacher.id,
      );
    }
    if (teacherUid.isEmpty &&
        teacher.id == OnlineNativeTeacher.ownerProfileId) {
      teacherUid = await AuthService.resolveOwnerUid();
    }
    if (teacherUid.isEmpty) return '선택한 강사 계정으로 예약할 수 없습니다.';

    await sweepExpiredFixedHolds(teacherUid);

    // 기존 확정·대기 예약은 트랜잭션 안에서만 취소한다.
    // 밖에서 먼저 지우고 생성이 실패하면 스케줄이 비는 상태가 된다.
    final replaceDocs =
        <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    try {
      final existing = await _firestore
          .collection('week_bookings')
          .where('userId', isEqualTo: userId)
          .where('courseId', isEqualTo: courseId)
          .get();
      for (final doc in existing.docs) {
        final status = doc.data()['status']?.toString() ?? '';
        if (status == 'pending' || status == 'confirmed') {
          replaceDocs.add(doc);
        }
      }
    } catch (e) {
      print('기존 고정 시간 확인 오류: $e');
      return '기존 수업 시간을 확인하지 못했습니다.';
    }
    final replaceIds = {for (final doc in replaceDocs) doc.id};

    final now = DateTime.now();
    if (startsOn != null &&
        FixedWeeklySchedule.dateOnly(startsOn)
            .isBefore(FixedWeeklySchedule.dateOnly(now))) {
      return '시작일은 오늘 이후로 정해 주세요.';
    }
    final lessons = FixedWeeklySchedule.lessons(
      slots: slots,
      weeks: weeks,
      now: now,
      startsOn: startsOn,
    );
    if (lessons.length != totalSessions) {
      return '수업 시간을 만들지 못했습니다. 요일과 시간을 다시 선택해 주세요.';
    }

    DocumentReference<Map<String, dynamic>>? enrollmentRef;
    var enrollmentLessonMinutes = 0;
    try {
      final enrollmentDocs = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: userId)
          .get();
      for (final doc in enrollmentDocs.docs) {
        if (doc.data()['courseId']?.toString() != courseId) continue;
        enrollmentRef = doc.reference;
        enrollmentLessonMinutes = _intValue(doc.data()['lessonMinutes']);
        break;
      }
    } catch (e) {
      print('수강 배정 조회 오류: $e');
    }
    final rosterTeacherId = teacherUid;
    final bookingLessonMinutes = resolveLessonMinutes(
      courseId: course.id,
      enrollmentMinutes:
          enrollmentLessonMinutes > 0 ? enrollmentLessonMinutes : null,
    );

    final bookingRefs = [
      for (var i = 0; i < lessons.length; i++)
        _firestore.collection('week_bookings').doc(),
    ];
    final occRefs = [
      for (final lesson in lessons)
        TeacherScheduleService.occupiedRef(
          teacherUid,
          lesson.date,
          lesson.time,
        ),
    ];
    final oldOccRefs = <DocumentReference<Map<String, dynamic>>?>[];
    for (final doc in replaceDocs) {
      final data = doc.data();
      final oldTeacher =
          (data['teacherId']?.toString().trim().isNotEmpty == true)
              ? data['teacherId'].toString()
              : (data['nativeTeacherUid']?.toString() ?? '');
      final oldTime = data['time']?.toString() ?? '';
      DateTime? oldDay;
      final oldDateRaw = data['date'];
      if (oldDateRaw is Timestamp) oldDay = dateOnly(oldDateRaw.toDate());
      if (oldTeacher.isEmpty || oldDay == null || oldTime.isEmpty) {
        oldOccRefs.add(null);
      } else {
        oldOccRefs.add(
          TeacherScheduleService.occupiedRef(oldTeacher, oldDay, oldTime),
        );
      }
    }
    final normalizedPhone =
        PhoneUtil.isValid(phone) ? PhoneUtil.normalize(phone) : '';
    final memberRef = _firestore.collection('members').doc(userId);

    try {
      await _firestore.runTransaction((transaction) async {
        // 모든 읽기 → 그다음 쓰기.
        final replaceSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final doc in replaceDocs) {
          replaceSnaps.add(await transaction.get(doc.reference));
        }
        final oldOccSnaps = <DocumentSnapshot<Map<String, dynamic>>?>[];
        for (final ref in oldOccRefs) {
          if (ref == null) {
            oldOccSnaps.add(null);
          } else {
            oldOccSnaps.add(await transaction.get(ref));
          }
        }
        final occSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final ref in occRefs) {
          occSnaps.add(await transaction.get(ref));
        }
        DocumentSnapshot<Map<String, dynamic>>? enrollmentSnap;
        if (enrollmentRef != null) {
          enrollmentSnap = await transaction.get(enrollmentRef);
        }
        await transaction.get(memberRef);

        for (var i = 0; i < lessons.length; i++) {
          if (!occSnaps[i].exists) continue;
          final bookingId =
              occSnaps[i].data()?['bookingId']?.toString() ?? '';
          if (replaceIds.contains(bookingId)) continue;
          final lesson = lessons[i];
          throw StateError(
            '${formatBookingDate(lesson.date)} ${formatBookingTime(lesson.time)}은 이미 예약되어 있습니다.',
          );
        }

        for (var i = 0; i < replaceDocs.length; i++) {
          final snap = replaceSnaps[i];
          if (!snap.exists) continue;
          final status = snap.data()?['status']?.toString() ?? '';
          if (status != 'pending' && status != 'confirmed') continue;
          transaction.set(
            snap.reference,
            {
              'status': 'cancelled',
              'cancelledAt': FieldValue.serverTimestamp(),
              'cancelledBy': 'admin',
              'cancelReason': '관리자 고정 시간 재설정',
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
          final oldOcc = oldOccSnaps[i];
          final oldRef = oldOccRefs[i];
          if (oldOcc != null &&
              oldRef != null &&
              oldOcc.exists &&
              (oldOcc.data()?['bookingId']?.toString() ?? '') ==
                  replaceDocs[i].id) {
            transaction.delete(oldRef);
          }
        }

        for (var i = 0; i < lessons.length; i++) {
          final lesson = lessons[i];
          final number = i + 1;
          final scheduled = bookingDateTime(lesson.date, lesson.time);
          final bookingId = bookingRefs[i].id;
          final sessionId = 'booking_$bookingId';
          transaction.set(bookingRefs[i], {
            'userId': userId,
            'memberName': memberName,
            'email': email.trim(),
            if (normalizedPhone.isNotEmpty) 'phone': normalizedPhone,
            'courseId': course.id,
            'weekId': 'native_speaking_session_$number',
            'weekNumber': number,
            'weekTitle': '$number회 회화',
            'date': Timestamp.fromDate(dateOnly(lesson.date)),
            'time': lesson.time,
            'dateKey': TeacherScheduleService.dateKey(lesson.date),
            if (scheduled != null)
              'scheduledAt': Timestamp.fromDate(scheduled),
            'lessonMinutes': bookingLessonMinutes,
            'status': 'confirmed',
            'confirmedAt': FieldValue.serverTimestamp(),
            'confirmedBy': '관리자',
            'teacherId': teacherUid,
            'nativeTeacherId': teacher.id,
            'nativeTeacherName': teacher.name,
            'nativeTeacherUid': teacherUid,
            'assignedTeacherUid': teacherUid,
            'assignedTeacherName': teacher.name,
            'rosterTeacherId': rosterTeacherId,
            'isSubstitute': false,
            'fixedSchedule': true,
            'sessionId': sessionId,
            'createdAt': FieldValue.serverTimestamp(),
          });
          transaction.set(occRefs[i], {
            ...TeacherScheduleService.occupiedPayload(
              teacherUid: teacherUid,
              date: lesson.date,
              time: lesson.time,
              bookingId: bookingId,
              userId: userId,
            ),
            'courseId': course.id,
            if (isJuniorCourse(course.id)) 'junior': true,
          });
          transaction.set(
            _firestore.collection('online_sessions').doc(sessionId),
            {
              'courseId': course.id,
              'title': [
                if (memberName.trim().isNotEmpty) memberName.trim(),
                '$number회차',
                '화상수업',
              ].join(' · '),
              'order': number,
              'meetingUrl': meetingUrlForBooking(
                courseId: course.id,
                bookingId: bookingId,
              ),
              'isLive': false,
              if (scheduled != null)
                'scheduledAt': Timestamp.fromDate(scheduled),
              'bookingId': bookingId,
              'userId': userId,
              'teacherId': teacherUid,
              'memberName': memberName,
              'weekNumber': number,
              'createdAt': FieldValue.serverTimestamp(),
            },
          );
        }
        if (enrollmentRef != null &&
            enrollmentSnap != null &&
            enrollmentSnap.exists) {
          transaction.set(
            enrollmentRef,
            {
              'sessionPlan': [
                for (var i = 0; i < lessons.length; i++)
                  {
                    'weekNumber': i + 1,
                    'date': Timestamp.fromDate(dateOnly(lessons[i].date)),
                    'time': lessons[i].time,
                  },
              ],
              'teacherId': teacherUid,
              'nativeTeacherId': teacher.id,
              'nativeTeacherName': teacher.name,
              'nativeTeacherUid': teacherUid,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        transaction.set(
          memberRef,
          {
            'teacherId': teacherUid,
            'nativeTeacherId': teacher.id,
            'nativeTeacherName': teacher.name,
            'nativeTeacherUid': teacherUid,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      });
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('관리자 고정 시간 반영 오류: $e');
      return '수업 시간을 넣지 못했습니다. 다시 선택해 주세요.';
    }

    // 저장 직후 해당 강사 스케줄에 실제로 붙었는지 확인한다.
    try {
      final placed = await weekBookingsForTeacher(teacherUid);
      final mine = placed
          .where((item) =>
              item.userId == userId &&
              item.courseId == courseId &&
              item.isConfirmed &&
              item.fixedSchedule)
          .length;
      if (mine < totalSessions) {
        return '저장에 실패했습니다. 강사 스케줄에 시간이 보이지 않습니다. 다시 넣어 주세요.';
      }
    } catch (e) {
      print('고정 시간 저장 확인 오류: $e');
    }
    return null;
  }

  /// 고정 수업의 매주 요일·시각 한 줄. booking 또는 sessionPlan에서 만든다.
  static String fixedSchedulePatternLabel({
    EnrollmentRecord? enrollment,
    List<WeekBooking> bookings = const [],
  }) {
    final dates = <DateTime>[];
    final times = <String>{};
    for (final booking in bookings) {
      if (enrollment != null &&
          (booking.userId != enrollment.userId ||
              booking.courseId != enrollment.courseId)) {
        continue;
      }
      if (!booking.isPending && !booking.isConfirmed) continue;
      if (booking.isCancelled) continue;
      dates.add(dateOnly(booking.date));
      if (booking.time.trim().isNotEmpty) times.add(booking.time.trim());
    }
    if (dates.isEmpty && enrollment != null) {
      for (final session in enrollment.sessionPlan) {
        dates.add(dateOnly(session.date));
        if (session.time.trim().isNotEmpty) times.add(session.time.trim());
      }
    }
    if (dates.isEmpty || times.isEmpty) return '';
    final weekdays = dates.map((d) => d.weekday).toSet().toList()..sort();
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    final dayLabel = weekdays
        .map((day) => AppLanguage.instance.translate(names[day - 1]))
        .join('·');
    final timeLabel = times.length == 1
        ? formatBookingTime(times.first)
        : times.map(formatBookingTime).join(', ');
    return '$dayLabel $timeLabel';
  }

  /// 메인 관리자가 확정·대기 예약을 새 날짜·시간으로 옮긴다. 하루 전 제한 없음.
  static Future<String?> adminRescheduleBooking({
    required WeekBooking current,
    required DateTime date,
    required String time,
  }) async {
    if (!await AuthService.isAdmin()) {
      return '메인 관리자만 바로 시간을 바꿀 수 있습니다.';
    }
    if (!current.isConfirmed && !current.isPending) {
      return '확정·대기 중인 수업만 옮길 수 있습니다.';
    }
    final day = dateOnly(date);
    final slot = time.trim();
    if (!bookingTimeSlots.contains(slot)) {
      return '선택할 수 없는 시간입니다.';
    }
    if (dateOnly(current.date) == day && current.time == slot) {
      return '같은 시간입니다. 다른 시간을 선택해 주세요.';
    }
    final teacherUid = current.teacherId.isNotEmpty
        ? current.teacherId
        : current.nativeTeacherUid;
    if (teacherUid.isEmpty) return '강사 정보가 없습니다.';
    try {
      return await _relocateBooking(
        current: current,
        day: day,
        time: slot,
        teacherUid: teacherUid,
        confirmedBy: '관리자',
        cancelledBy: 'admin',
        allowClosedSlot: true,
        clearTeacherChangeProposal: true,
      );
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('관리자 시간 변경 오류: $e');
      return '수업 시간을 바꾸지 못했습니다.';
    }
  }

  /// 수강생이 강사 시간 변경 요청의 제안 시간을 수락한다. 하루 전 제한 없음.
  static Future<String?> applyTeacherScheduleChange({
    required WeekBooking current,
    required DateTime toDate,
    required String toTime,
    required String requestId,
  }) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    if (current.userId != user.uid) return '본인 예약만 수락할 수 있습니다.';
    if (requestId.isEmpty) return '요청 정보가 없습니다.';
    if ((current.teacherChangeRequestId).isNotEmpty &&
        current.teacherChangeRequestId != requestId) {
      return '다른 요청이 이 수업에 연결되어 있습니다.';
    }
    final day = dateOnly(toDate);
    final slot = toTime.trim();
    final teacherUid = current.teacherId.isNotEmpty
        ? current.teacherId
        : current.nativeTeacherUid;
    if (teacherUid.isEmpty) return '강사 정보가 없습니다.';
    try {
      return await _relocateBooking(
        current: current,
        day: day,
        time: slot,
        teacherUid: teacherUid,
        confirmedBy: '강사요청수락',
        cancelledBy: 'student',
        allowClosedSlot: false,
        clearTeacherChangeProposal: true,
        teacherChangeRequestId: requestId,
      );
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('강사 요청 수락 오류: $e');
      return '시간 변경을 반영하지 못했습니다.';
    }
  }

  static Future<String?> _relocateBooking({
    required WeekBooking current,
    required DateTime day,
    required String time,
    required String teacherUid,
    required String confirmedBy,
    required String cancelledBy,
    required bool allowClosedSlot,
    required bool clearTeacherChangeProposal,
    String teacherChangeRequestId = '',
  }) async {
    final currentRef = _firestore.collection('week_bookings').doc(current.id);
    final bookingRef = _firestore.collection('week_bookings').doc();
    await _firestore.runTransaction((transaction) async {
      final snap = await transaction.get(currentRef);
      if (!snap.exists) throw StateError('예약을 찾을 수 없습니다.');
      final data = snap.data() ?? {};
      final status = data['status']?.toString() ?? '';
      if (status != 'confirmed' && status != 'pending') {
        throw StateError('이미 끝난 수업은 옮길 수 없습니다.');
      }
      final newOcc = TeacherScheduleService.occupiedRef(teacherUid, day, time);
      final occ = await transaction.get(newOcc);
      if (occ.exists) {
        throw StateError('이미 예약된 시간입니다. 다른 시간을 선택해 주세요.');
      }
      if (!allowClosedSlot) {
        final closedRef = _firestore
            .collection('teacher_closed_slots')
            .doc(TeacherScheduleService.docId(teacherUid, day, time));
        final closed = await transaction.get(closedRef);
        if (closed.exists) {
          throw StateError('선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.');
        }
      }
      final oldTeacher = data['teacherId']?.toString() ??
          data['nativeTeacherUid']?.toString() ??
          '';
      final oldTime = data['time']?.toString() ?? '';
      DateTime? oldDay;
      final oldDateRaw = data['date'];
      if (oldDateRaw is Timestamp) oldDay = dateOnly(oldDateRaw.toDate());
      DocumentReference<Map<String, dynamic>>? oldOccRef;
      DocumentSnapshot<Map<String, dynamic>>? oldOcc;
      if (oldTeacher.isNotEmpty && oldDay != null && oldTime.isNotEmpty) {
        oldOccRef =
            TeacherScheduleService.occupiedRef(oldTeacher, oldDay, oldTime);
        oldOcc = await transaction.get(oldOccRef);
      }
      final scheduled = bookingDateTime(day, time);
      final payload = <String, dynamic>{
        'userId': data['userId']?.toString() ?? current.userId,
        'memberName': data['memberName']?.toString() ?? current.memberName,
        'email': data['email']?.toString() ?? current.email,
        'phone': data['phone']?.toString() ?? current.phone,
        'courseId': data['courseId']?.toString() ?? current.courseId,
        'weekId': data['weekId']?.toString() ?? current.weekId,
        'weekNumber': data['weekNumber'] ?? current.weekNumber,
        'weekTitle': data['weekTitle']?.toString() ?? current.weekTitle,
        'date': Timestamp.fromDate(day),
        'time': time,
        'dateKey': TeacherScheduleService.dateKey(day),
        if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
        'lessonMinutes': current.lessonMinutes,
        'status': 'confirmed',
        'teacherId': teacherUid,
        'nativeTeacherId':
            data['nativeTeacherId']?.toString() ?? current.nativeTeacherId,
        'nativeTeacherName': data['nativeTeacherName']?.toString() ??
            current.nativeTeacherName,
        'nativeTeacherUid': teacherUid,
        'assignedTeacherUid': data['assignedTeacherUid']?.toString() ??
            current.assignedTeacherUid,
        'assignedTeacherName': data['assignedTeacherName']?.toString() ??
            current.assignedTeacherName,
        'isSubstitute': data['isSubstitute'] == true,
        'fixedSchedule': data['fixedSchedule'] == true,
        'orderId': data['orderId']?.toString() ?? current.orderId,
        'rosterTeacherId':
            data['rosterTeacherId']?.toString() ?? current.rosterTeacherId,
        'replacesBookingId': currentRef.id,
        'meetingBookingId': (data['meetingBookingId']?.toString() ?? '').isNotEmpty
            ? data['meetingBookingId'].toString()
            : currentRef.id,
        if (teacherChangeRequestId.isNotEmpty)
          'fromTeacherChangeRequestId': teacherChangeRequestId,
        'confirmedAt': FieldValue.serverTimestamp(),
        'confirmedBy': confirmedBy,
        'createdAt': FieldValue.serverTimestamp(),
      };
      transaction.set(bookingRef, payload);
      final cancelUpdate = <String, dynamic>{
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancelledBy': cancelledBy,
        'updatedAt': FieldValue.serverTimestamp(),
        'replacedBy': bookingRef.id,
      };
      if (clearTeacherChangeProposal) {
        cancelUpdate['teacherChangeRequestId'] = FieldValue.delete();
        cancelUpdate['teacherChangeProposedDate'] = FieldValue.delete();
        cancelUpdate['teacherChangeProposedTime'] = FieldValue.delete();
        cancelUpdate['teacherChangeReason'] = FieldValue.delete();
      }
      transaction.update(currentRef, cancelUpdate);
      if (oldOccRef != null && oldOcc != null && oldOcc.exists) {
        final occBooking = oldOcc.data()?['bookingId']?.toString() ?? '';
        if (occBooking.isEmpty || occBooking == currentRef.id) {
          transaction.delete(oldOccRef);
        }
      }
      transaction.set(
        newOcc,
        TeacherScheduleService.occupiedPayload(
          teacherUid: teacherUid,
          date: day,
          time: time,
          bookingId: bookingRef.id,
          userId: data['userId']?.toString() ?? current.userId,
        ),
      );
    });
    return null;
  }

  /// 하루 전 변경은 그 회차만 옮긴다.
  /// 고정 시각이 아니어도 되고, 그 선생님 스케줄에 남은 시간이면 요일과 시각을 가리지 않는다.
  /// 대체 시간을 고르지 않으면 취소되지 않는다.
  static Future<String?> replaceFixedBooking({
    required WeekBooking current,
    required DateTime date,
    required String time,
    DateTime? expiresAt,
  }) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    if (current.userId != user.uid) return '본인 예약만 바꿀 수 있습니다.';
    if (!current.fixedSchedule) {
      return '이 예약은 고정 수업이 아닙니다.';
    }
    if (time.trim().isEmpty) {
      return '대체 시간을 고르지 않으면 취소할 수 없습니다.';
    }
    if (!canStudentChangeBooking(current)) {
      return '수업 하루 전까지만 대체 시간을 고를 수 있습니다.';
    }
    final day = dateOnly(date);
    if (dateOnly(current.date) == day && current.time == time) {
      return '같은 시간입니다. 다른 시간을 선택해 주세요.';
    }
    if (!bookingTimeSlots.contains(time)) {
      return '선택할 수 없는 시간입니다.';
    }
    if (!remainingTimeSlots(day).contains(time)) {
      return '선택할 수 없는 시간입니다.';
    }
    final targetStart = bookingDateTime(day, time);
    if (targetStart != null &&
        !DateTime.now().isBefore(targetStart.subtract(fixedBookingChangeLead))) {
      return '옮기려는 시간이 하루 안으로 다가와 바꿀 수 없습니다. 선생님께 문의해 주세요.';
    }
    final horizon = remainingBookingDates(
      enrollmentStart: DateTime.now(),
      weekNumber: current.weekNumber,
      expiresAt: expiresAt,
      horizonDays: 84,
    );
    if (!horizon.any((item) => item == day)) {
      return '수강 기간 안의 날짜만 고를 수 있습니다.';
    }
    final teacherUid = current.teacherId.isNotEmpty
        ? current.teacherId
        : current.nativeTeacherUid;
    if (teacherUid.isEmpty) return '선택한 강사 계정으로 예약할 수 없습니다.';
    if (current.studentTimeChangeRequest) {
      return '시간 변경 요청이 강사 확인을 기다리고 있습니다.';
    }
    try {
      if (await _hasPendingStudentTimeChange(current.id, user.uid)) {
        return '이미 시간 변경 요청이 강사 확인을 기다리고 있습니다.';
      }
      final availability = await TeacherScheduleService.load(teacherUid);
      if (availability.isClosed(day, time)) {
        return '선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.';
      }
      if (availability.isOccupied(day, time)) {
        return '이미 예약된 시간입니다. 다른 시간을 선택해 주세요.';
      }
      final currentRef = _firestore.collection('week_bookings').doc(current.id);
      final bookingRef = _firestore.collection('week_bookings').doc();
      await _firestore.runTransaction((transaction) async {
        final snap = await transaction.get(currentRef);
        if (!snap.exists) throw StateError('예약을 찾을 수 없습니다.');
        final data = snap.data() ?? {};
        if (data['userId']?.toString() != user.uid) {
          throw StateError('본인 예약만 바꿀 수 있습니다.');
        }
        if (data['fixedSchedule'] != true) {
          throw StateError('이 예약은 고정 수업이 아닙니다.');
        }
        final booking = WeekBooking.fromMap(currentRef.id, data);
        if (!canStudentChangeBooking(booking)) {
          throw StateError('수업 하루 전까지만 대체 시간을 고를 수 있습니다.');
        }
        final status = data['status']?.toString() ?? '';
        if (status != 'confirmed' && status != 'pending') {
          throw StateError('이미 끝난 수업은 옮길 수 없습니다.');
        }
        final newOcc = TeacherScheduleService.occupiedRef(teacherUid, day, time);
        final occ = await transaction.get(newOcc);
        if (occ.exists) {
          throw StateError('이미 예약된 시간입니다. 다른 시간을 선택해 주세요.');
        }
        final closedRef = _firestore
            .collection('teacher_closed_slots')
            .doc(TeacherScheduleService.docId(teacherUid, day, time));
        final closed = await transaction.get(closedRef);
        if (closed.exists) {
          throw StateError('선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.');
        }
        final scheduled = bookingDateTime(day, time);
        // 원래 수업은 그대로 두고, 요청한 시간만 강사 확인 대기로 잡는다.
        transaction.set(bookingRef, {
          'userId': user.uid,
          'memberName': data['memberName']?.toString() ?? current.memberName,
          'email': data['email']?.toString() ?? current.email,
          'phone': data['phone']?.toString() ?? current.phone,
          'courseId': data['courseId']?.toString() ?? current.courseId,
          'weekId': data['weekId']?.toString() ?? current.weekId,
          'weekNumber': data['weekNumber'] ?? current.weekNumber,
          'weekTitle': data['weekTitle']?.toString() ?? current.weekTitle,
          'date': Timestamp.fromDate(day),
          'time': time,
          'dateKey': TeacherScheduleService.dateKey(day),
          if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
          'lessonMinutes': current.lessonMinutes,
          'status': 'pending',
          'teacherId': teacherUid,
          'nativeTeacherId':
              data['nativeTeacherId']?.toString() ?? current.nativeTeacherId,
          'nativeTeacherName': data['nativeTeacherName']?.toString() ??
              current.nativeTeacherName,
          'nativeTeacherUid': teacherUid,
          'assignedTeacherUid': data['assignedTeacherUid']?.toString() ??
              current.assignedTeacherUid,
          'assignedTeacherName': data['assignedTeacherName']?.toString() ??
              current.assignedTeacherName,
          'isSubstitute': false,
          'fixedSchedule': true,
          'orderId': data['orderId']?.toString() ?? current.orderId,
          'replacesBookingId': currentRef.id,
          'studentTimeChangeRequest': true,
          'changeFromDate': data['date'],
          'changeFromTime': data['time']?.toString() ?? current.time,
          'meetingBookingId': (data['meetingBookingId']?.toString() ?? '').isNotEmpty
              ? data['meetingBookingId'].toString()
              : currentRef.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
        transaction.set(
          newOcc,
          TeacherScheduleService.occupiedPayload(
            teacherUid: teacherUid,
            date: day,
            time: time,
            bookingId: bookingRef.id,
            userId: user.uid,
          ),
        );
      });
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('대체 시간 반영 오류: $e');
      return '대체 시간을 반영하지 못했습니다.';
    }
  }

  static Future<String?> requestWeekBooking({
    required EnrollmentRecord enrollment,
    required OnlineWeek week,
    required DateTime date,
    required String time,
    OnlineNativeTeacher? teacher,
  }) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    if (OnlineCourse.findById(enrollment.courseId)?.fixedSpeakingPrice ==
        true) {
      return '이 수업은 결제할 때 정한 시간으로 진행됩니다. 바꾸려면 하루 전까지 대체 시간을 고르세요.';
    }
    final day = dateOnly(date);
    final allowed = remainingBookingDates(
      enrollmentStart: enrollment.createdAt,
      weekNumber: week.weekNumber,
      expiresAt: enrollment.expiresAt,
    );
    if (isEnrollmentExpired(enrollment)) {
      return '수강 기한이 끝났습니다. 내 강의실에서 연장 결제 후 다시 예약해 주세요.';
    }
    if (enrollment.remainingSessions <= 0) {
      return '남은 화상수업 횟수가 없습니다.';
    }
    if (!isSessionUnlocked(enrollment, week.weekNumber)) {
      return checklistOpensNextLesson(enrollment)
          ? '이전 회차 인강·문제풀이 체크를 마치면 이 회차를 예약할 수 있습니다.'
          : '이전 회차 화상수업을 마치면 이 회차를 예약할 수 있습니다.';
    }
    final checked = (await weekProgress(enrollment.id))[week.id] ?? const [];
    if (!isWeekReadyToBook(week, checked)) {
      final items = requiredChecklistItems(week);
      final needsVideo = items.any(isVideoChecklistItem);
      final needsProblem = items.any(isProblemChecklistItem);
      if (needsVideo && needsProblem) {
        return '인강 시청과 문제풀이를 모두 체크한 뒤에 예약할 수 있습니다.';
      }
      if (needsProblem) return '문제풀이를 체크한 뒤에 예약할 수 있습니다.';
      if (needsVideo) return '인강 시청을 체크한 뒤에 예약할 수 있습니다.';
      return '이 회차 준비를 마친 뒤에 예약할 수 있습니다.';
    }
    if (!allowed.any((d) => d == day)) {
      return '선택할 수 없는 날짜입니다.';
    }
    if (!remainingTimeSlots(day).contains(time)) {
      return '선택할 수 없는 시간입니다.';
    }

    try {
      final member = await AuthService.currentMemberDoc();
      final assignedUid = enrollment.nativeTeacherUid.isNotEmpty
          ? enrollment.nativeTeacherUid
          : (member?['nativeTeacherUid']?.toString() ??
              member?['teacherId']?.toString() ??
              '');
      final teacherUid = await TeacherScheduleService.resolveTeacherUid(
        nativeTeacherUid: teacher?.accountUid.isNotEmpty == true
            ? teacher!.accountUid
            : assignedUid,
        nativeTeacherId: teacher?.id.isNotEmpty == true
            ? teacher!.id
            : enrollment.nativeTeacherId,
      );
      if (teacher != null && teacherUid.isEmpty) {
        return '선택한 강사 계정으로 예약할 수 없습니다.';
      }
      if (teacherUid.isNotEmpty) {
        final availability = await TeacherScheduleService.load(teacherUid);
        if (availability.isClosed(day, time)) {
          return '선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.';
        }
        if (availability.isOccupied(day, time)) {
          return '이미 예약된 시간입니다. 다른 시간을 선택해 주세요.';
        }
      }

      final existing = await myWeekBookings(courseId: enrollment.courseId);
      final open = existing.where((b) =>
          b.weekId == week.id &&
          (b.status == 'pending' || b.status == 'confirmed'));
      if (open.isNotEmpty) {
        return '이미 이 회차 예약이 있습니다. 강사 확인을 기다려 주세요.';
      }

      final phone = member?['phone']?.toString() ?? '';
      if (!PhoneUtil.isValid(phone)) {
        return '예약 확정 문자를 받으려면 내 강의실에서 휴대폰 번호를 먼저 등록해 주세요.';
      }

      final bookingRef = _firestore.collection('week_bookings').doc();
      final assigned = enrollment.nativeTeacher;
      final nativeTeacherId = teacher?.id.isNotEmpty == true
          ? teacher!.id
          : (enrollment.nativeTeacherId.isNotEmpty
              ? enrollment.nativeTeacherId
              : (assigned?.id ?? member?['nativeTeacherId']?.toString() ?? ''));
      final nativeTeacherName = teacher?.name.trim().isNotEmpty == true
          ? teacher!.name.trim()
          : (enrollment.nativeTeacherName.isNotEmpty
              ? enrollment.nativeTeacherName
              : (assigned?.name ??
                  member?['nativeTeacherName']?.toString() ??
                  ''));
      final isSubstitute =
          teacherUid.isNotEmpty && assignedUid.isNotEmpty && teacherUid != assignedUid;
      if (isSubstitute &&
          !await AuthService.teacherAcceptsCoTeaching(teacherUid)) {
        return '이 선생님은 지금은 코티칭 예약을 받지 않습니다.';
      }

      await _firestore.runTransaction((transaction) async {
        if (teacherUid.isNotEmpty) {
          final occRef =
              TeacherScheduleService.occupiedRef(teacherUid, day, time);
          final closedRef = _firestore
              .collection('teacher_closed_slots')
              .doc(TeacherScheduleService.docId(teacherUid, day, time));
          final occ = await transaction.get(occRef);
          if (occ.exists) {
            throw StateError('이미 예약된 시간입니다. 다른 시간을 선택해 주세요.');
          }
          final closed = await transaction.get(closedRef);
          if (closed.exists) {
            throw StateError('선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.');
          }
          transaction.set(
            occRef,
            TeacherScheduleService.occupiedPayload(
              teacherUid: teacherUid,
              date: day,
              time: time,
              bookingId: bookingRef.id,
              userId: user.uid,
            ),
          );
        }

        final scheduled = bookingDateTime(day, time);
        transaction.set(bookingRef, {
          'userId': user.uid,
          'memberName': AuthService.profileDisplayName(
            member,
            fallback: enrollment.memberName,
          ),
          'email': enrollment.email,
          'phone': PhoneUtil.normalize(member?['phone']?.toString() ?? ''),
          'courseId': enrollment.courseId,
          'weekId': week.id,
          'weekNumber': week.weekNumber,
          'weekTitle': week.title,
          'date': Timestamp.fromDate(day),
          'time': time,
          if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
          'lessonMinutes': enrollment.resolvedLessonMinutes,
          'status': 'pending',
          'teacherId': teacherUid,
          'dateKey': TeacherScheduleService.dateKey(day),
          'nativeTeacherId': nativeTeacherId,
          'nativeTeacherName': nativeTeacherName,
          'nativeTeacherUid': teacherUid,
          'assignedTeacherUid': assignedUid,
          'assignedTeacherName': enrollment.nativeTeacherLabel,
          'isSubstitute': isSubstitute,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('예약 신청 오류: $e');
      return '예약 신청에 실패했습니다.';
    }
  }

  static Future<bool> _hasPendingStudentTimeChange(
    String originalBookingId,
    String userId,
  ) async {
    final snap = await _firestore
        .collection('week_bookings')
        .where('userId', isEqualTo: userId)
        .where('replacesBookingId', isEqualTo: originalBookingId)
        .get();
    return snap.docs.any((doc) {
      final data = doc.data();
      return data['studentTimeChangeRequest'] == true &&
          data['status']?.toString() == 'pending';
    });
  }

  /// 수강생의 시간 변경 요청을 강사가 확인하면 원래 예약의 시간만 바꾼다.
  /// 원래 예약 번호와 화상방은 유지한다.
  static Future<String?> _approveStudentTimeChange({
    required String requestId,
    required Map<String, dynamic> request,
    required String confirmedBy,
  }) async {
    final originalId = request['replacesBookingId']?.toString() ?? '';
    if (originalId.isEmpty) return '원래 수업을 찾을 수 없습니다.';
    final requestRef = _firestore.collection('week_bookings').doc(requestId);
    final originalRef = _firestore.collection('week_bookings').doc(originalId);

    DateTime? requestedDay;
    final requestedDate = request['date'];
    if (requestedDate is Timestamp) requestedDay = dateOnly(requestedDate.toDate());
    final requestedTime = request['time']?.toString() ?? '';
    if (requestedDay == null || requestedTime.isEmpty) {
      return '변경할 시간을 찾을 수 없습니다.';
    }

    final originalSnap = await originalRef.get();
    if (!originalSnap.exists) return '원래 수업을 찾을 수 없습니다.';
    final original = originalSnap.data() ?? {};
    final originalStatus = original['status']?.toString() ?? '';
    if (originalStatus != 'confirmed' && originalStatus != 'pending') {
      return '원래 수업이 이미 취소되어 시간 변경을 확정할 수 없습니다.';
    }

    final fromTime = request['changeFromTime']?.toString() ?? '';
    DateTime? fromDay;
    final fromDate = request['changeFromDate'];
    if (fromDate is Timestamp) fromDay = dateOnly(fromDate.toDate());
    DateTime? originalDay;
    final originalDate = original['date'];
    if (originalDate is Timestamp) originalDay = dateOnly(originalDate.toDate());
    if (fromDay != null &&
        originalDay != null &&
        (fromDay != originalDay ||
            (fromTime.isNotEmpty &&
                fromTime != (original['time']?.toString() ?? '')))) {
      return '원래 수업 시간이 그 사이에 바뀌었습니다. 요청을 다시 확인해 주세요.';
    }

    final teacherUid = request['teacherId']?.toString().isNotEmpty == true
        ? request['teacherId'].toString()
        : (request['nativeTeacherUid']?.toString() ?? '');
    final oldTeacher = original['teacherId']?.toString().isNotEmpty == true
        ? original['teacherId'].toString()
        : (original['nativeTeacherUid']?.toString() ?? '');
    final oldTime = original['time']?.toString() ?? '';

    final sessionId = (original['sessionId']?.toString() ?? '').isNotEmpty
        ? original['sessionId'].toString()
        : sessionDocIdForBooking(originalId);
    final sessionRef = _firestore.collection('online_sessions').doc(sessionId);
    final sessionSnap = await sessionRef.get();

    final newOcc = teacherUid.isEmpty
        ? null
        : TeacherScheduleService.occupiedRef(teacherUid, requestedDay, requestedTime);
    final oldOcc = oldTeacher.isEmpty || originalDay == null || oldTime.isEmpty
        ? null
        : TeacherScheduleService.occupiedRef(oldTeacher, originalDay, oldTime);

    final enrollmentQuery = await _firestore
        .collection('enrollments')
        .where('userId', isEqualTo: original['userId']?.toString() ?? '')
        .where('courseId', isEqualTo: original['courseId']?.toString() ?? '')
        .get();
    final canUpdatePlan = await AuthService.isAdmin();

    await _firestore.runTransaction((transaction) async {
      final latestRequest = await transaction.get(requestRef);
      final latestOriginal = await transaction.get(originalRef);
      final newOccSnap = newOcc == null ? null : await transaction.get(newOcc);
      final oldOccSnap = oldOcc == null ? null : await transaction.get(oldOcc);
      final enrollmentSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      if (canUpdatePlan) {
        for (final doc in enrollmentQuery.docs) {
          enrollmentSnaps.add(await transaction.get(doc.reference));
        }
      }

      final requestData = latestRequest.data() ?? {};
      if (requestData['status']?.toString() != 'pending') {
        throw StateError('이미 처리된 시간 변경 요청입니다.');
      }
      final originalData = latestOriginal.data() ?? {};
      final status = originalData['status']?.toString() ?? '';
      if (status != 'confirmed' && status != 'pending') {
        throw StateError('원래 수업이 이미 취소되어 시간 변경을 확정할 수 없습니다.');
      }
      if (newOccSnap != null && newOccSnap.exists) {
        final heldBy = newOccSnap.data()?['bookingId']?.toString() ?? '';
        if (heldBy.isNotEmpty && heldBy != requestId && heldBy != originalId) {
          throw StateError('요청한 시간이 다른 예약으로 찼습니다.');
        }
      }

      final scheduled = bookingDateTime(requestedDay!, requestedTime);
      transaction.update(originalRef, {
        'date': Timestamp.fromDate(requestedDay),
        'time': requestedTime,
        'dateKey': TeacherScheduleService.dateKey(requestedDay),
        if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
        'reminderSent': false,
        'reminderSentAt': FieldValue.delete(),
        'rescheduledAt': FieldValue.serverTimestamp(),
        'rescheduleNote': '수강생 시간 변경 요청을 강사가 확정',
        'confirmedBy': confirmedBy,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.update(requestRef, {
        'status': 'applied',
        'appliedAt': FieldValue.serverTimestamp(),
        'appliedToBookingId': originalId,
        'confirmedBy': confirmedBy,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (oldOcc != null &&
          oldOccSnap != null &&
          oldOccSnap.exists &&
          oldOcc.path != newOcc?.path) {
        final heldBy = oldOccSnap.data()?['bookingId']?.toString() ?? '';
        if (heldBy.isEmpty || heldBy == originalId) {
          transaction.delete(oldOcc);
        }
      }
      if (newOcc != null && teacherUid.isNotEmpty) {
        transaction.set(
          newOcc,
          TeacherScheduleService.occupiedPayload(
            teacherUid: teacherUid,
            date: requestedDay,
            time: requestedTime,
            bookingId: originalId,
            userId: originalData['userId']?.toString() ?? '',
          ),
        );
      }
      if (sessionSnap.exists && scheduled != null) {
        transaction.set(
          sessionRef,
          {
            'scheduledAt': Timestamp.fromDate(scheduled),
            'bookingId': originalId,
            'cancelled': false,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      final weekNumber = _intValue(originalData['weekNumber']);
      for (final enrollment in enrollmentSnaps) {
        final plan = enrollment.data()?['sessionPlan'];
        if (plan is! List || weekNumber <= 0) continue;
        var changed = false;
        final next = <dynamic>[];
        for (final item in plan) {
          if (item is Map && _intValue(item['weekNumber']) == weekNumber) {
            next.add({
              ...Map<String, dynamic>.from(item),
              'date': Timestamp.fromDate(requestedDay),
              'time': requestedTime,
            });
            changed = true;
          } else {
            next.add(item);
          }
        }
        if (changed) {
          transaction.update(enrollment.reference, {
            'sessionPlan': next,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }
    });
    return null;
  }

  static Future<String?> confirmWeekBooking(String bookingId) async {
    try {
      final name = AuthService.currentUser?.displayName ??
          AuthService.currentUser?.email ??
          '강사';
      final staffUid = await AuthService.currentStaffUid();
      final ref = _firestore.collection('week_bookings').doc(bookingId);
      final snap = await ref.get();
      final data = snap.data() ?? {};
      if (data['studentTimeChangeRequest'] == true &&
          data['status']?.toString() == 'pending') {
        return await _approveStudentTimeChange(
          requestId: bookingId,
          request: data,
          confirmedBy: name,
        );
      }
      var teacherUid = data['teacherId']?.toString() ??
          data['nativeTeacherUid']?.toString() ??
          '';
      if (teacherUid.isEmpty) teacherUid = staffUid;

      DateTime? day;
      final dateRaw = data['date'];
      if (dateRaw is Timestamp) day = dateOnly(dateRaw.toDate());
      final time = data['time']?.toString() ?? '';

      final update = <String, dynamic>{
        'status': 'confirmed',
        'confirmedAt': FieldValue.serverTimestamp(),
        'confirmedBy': name,
      };
      if (teacherUid.isNotEmpty) {
        update['teacherId'] = teacherUid;
        update['nativeTeacherUid'] = teacherUid;
      }
      if (day != null && time.isNotEmpty) {
        final scheduled = bookingDateTime(day, time);
        if (scheduled != null) {
          update['scheduledAt'] = Timestamp.fromDate(scheduled);
        }
        update['reminderSent'] = false;
        final sessionId = await ensureSessionForBooking(
          bookingId: bookingId,
          data: data,
          teacherUid: teacherUid,
          day: day,
          time: time,
        );
        if (sessionId != null) update['sessionId'] = sessionId;
      }
      await ref.update(update);

      if (teacherUid.isNotEmpty && day != null && time.isNotEmpty) {
        await TeacherScheduleService.occupiedRef(teacherUid, day, time).set(
          TeacherScheduleService.occupiedPayload(
            teacherUid: teacherUid,
            date: day,
            time: time,
            bookingId: bookingId,
          ),
          SetOptions(merge: true),
        );
      }
      return null;
    } catch (e) {
      print('예약 확인 오류: $e');
      return '예약 확인에 실패했습니다.';
    }
  }

  static Future<void> _cancelBookingInTransaction(
    Transaction transaction, {
    required DocumentSnapshot<Map<String, dynamic>> snap,
    required DocumentReference<Map<String, dynamic>> ref,
  }) async {
    final data = snap.data() ?? {};
    final status = data['status']?.toString() ?? '';
    if (status != 'pending' && status != 'confirmed') {
      throw StateError('이미 취소되었거나 변경할 수 없는 예약입니다.');
    }
    final booking = WeekBooking.fromMap(ref.id, data);
    if (booking.fixedSchedule) {
      throw StateError('대체 시간을 고르지 않으면 취소할 수 없습니다.');
    }
    if (!canStudentChangeBooking(booking)) {
      throw StateError('수업 3시간 전까지만 취소하거나 옮길 수 있습니다.');
    }
    final teacherUid = data['teacherId']?.toString() ??
        data['nativeTeacherUid']?.toString() ??
        '';
    final time = data['time']?.toString() ?? '';
    DateTime? day;
    final dateRaw = data['date'];
    if (dateRaw is Timestamp) day = dateOnly(dateRaw.toDate());
    DocumentSnapshot<Map<String, dynamic>>? occ;
    DocumentReference? occRef;
    if (teacherUid.isNotEmpty && day != null && time.isNotEmpty) {
      occRef = TeacherScheduleService.occupiedRef(teacherUid, day, time);
      occ = await transaction.get(
        occRef as DocumentReference<Map<String, dynamic>>,
      );
    }
    transaction.update(ref, {
      'status': 'cancelled',
      'cancelledAt': FieldValue.serverTimestamp(),
      'cancelledBy': 'student',
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (occRef == null || occ == null || !occ.exists) return;
    final occBooking = occ.data()?['bookingId']?.toString() ?? '';
    if (occBooking.isEmpty || occBooking == ref.id) {
      transaction.delete(occRef);
    }
  }

  /// 수업 3시간 전까지 수강생이 예약을 취소하고 강사 시간을 바로 비운다.
  static Future<String?> cancelWeekBooking(WeekBooking current) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    if (current.userId != user.uid) return '본인 예약만 취소할 수 있습니다.';
    final fixedBlock = fixedCancelWithoutReplacement(current);
    if (fixedBlock != null) return fixedBlock;
    if (!canStudentChangeBooking(current)) {
      return '수업 3시간 전까지만 취소하거나 옮길 수 있습니다.';
    }
    try {
      final ref = _firestore.collection('week_bookings').doc(current.id);
      await _firestore.runTransaction((transaction) async {
        final snap = await transaction.get(ref);
        if (!snap.exists) {
          throw StateError('예약을 찾을 수 없습니다.');
        }
        if (snap.data()?['userId']?.toString() != user.uid) {
          throw StateError('본인 예약만 취소할 수 있습니다.');
        }
        await _cancelBookingInTransaction(
          transaction,
          snap: snap,
          ref: ref,
        );
      });
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('예약 취소 오류: $e');
      return '예약 취소에 실패했습니다.';
    }
  }

  /// 기존 예약을 취소하고 같은 회차를 다른 시간으로 다시 신청한다.
  static Future<String?> moveWeekBooking({
    required EnrollmentRecord enrollment,
    required OnlineWeek week,
    required WeekBooking current,
    required DateTime date,
    required String time,
  }) async {
    final user = AuthService.currentUser;
    if (user == null) return '로그인이 필요합니다.';
    if (current.userId != user.uid) return '본인 예약만 옮길 수 있습니다.';
    if (current.fixedSchedule) {
      return '대체 시간을 고르지 않으면 취소할 수 없습니다.';
    }
    if (!canStudentChangeBooking(current)) {
      return '수업 3시간 전까지만 취소하거나 옮길 수 있습니다.';
    }
    if (isEnrollmentExpired(enrollment)) {
      return '수강 기한이 끝났습니다. 내 강의실에서 연장 결제 후 다시 예약해 주세요.';
    }
    final day = dateOnly(date);
    if (dateOnly(current.date) == day && current.time == time) {
      return '같은 시간입니다. 다른 시간을 선택해 주세요.';
    }
    final allowed = remainingBookingDates(
      enrollmentStart: enrollment.createdAt,
      weekNumber: week.weekNumber,
      expiresAt: enrollment.expiresAt,
    );
    if (!allowed.any((d) => d == day)) {
      return '선택할 수 없는 날짜입니다.';
    }
    if (!remainingTimeSlots(day).contains(time)) {
      return '선택할 수 없는 시간입니다.';
    }
    final targetStart = bookingDateTime(day, time);
    if (targetStart != null &&
        !DateTime.now().isBefore(targetStart.subtract(bookingChangeLead))) {
      return '옮기려는 시간이 3시간 안으로 다가와 바꿀 수 없습니다.';
    }
    final teacherUid = current.teacherId.isNotEmpty
        ? current.teacherId
        : current.nativeTeacherUid;
    if (current.studentTimeChangeRequest) {
      return '시간 변경 요청이 강사 확인을 기다리고 있습니다.';
    }
    try {
      if (await _hasPendingStudentTimeChange(current.id, user.uid)) {
        return '이미 시간 변경 요청이 강사 확인을 기다리고 있습니다.';
      }
      if (teacherUid.isNotEmpty) {
        final availability = await TeacherScheduleService.load(teacherUid);
        if (availability.isClosed(day, time)) {
          return '선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.';
        }
        if (availability.isOccupied(day, time) &&
            !(dateOnly(current.date) == day && current.time == time)) {
          return '이미 예약된 시간입니다. 다른 시간을 선택해 주세요.';
        }
      }
      final bookingRef = _firestore.collection('week_bookings').doc();
      final currentRef = _firestore.collection('week_bookings').doc(current.id);
      await _firestore.runTransaction((transaction) async {
        final snap = await transaction.get(currentRef);
        if (!snap.exists) throw StateError('예약을 찾을 수 없습니다.');
        final data = snap.data() ?? {};
        if (data['userId']?.toString() != user.uid) {
          throw StateError('본인 예약만 옮길 수 있습니다.');
        }
        final oldTeacher = data['teacherId']?.toString() ??
            data['nativeTeacherUid']?.toString() ??
            '';
        final oldTime = data['time']?.toString() ?? '';
        DateTime? oldDay;
        final oldDateRaw = data['date'];
        if (oldDateRaw is Timestamp) oldDay = dateOnly(oldDateRaw.toDate());
        DocumentReference? newOcc;
        if (teacherUid.isNotEmpty) {
          newOcc = TeacherScheduleService.occupiedRef(teacherUid, day, time);
          final occ = await transaction.get(
            newOcc as DocumentReference<Map<String, dynamic>>,
          );
          final sameSlot = oldTeacher == teacherUid &&
              oldDay == day &&
              oldTime == time;
          if (occ.exists && !sameSlot) {
            throw StateError('이미 예약된 시간입니다. 다른 시간을 선택해 주세요.');
          }
          final closedRef = _firestore
              .collection('teacher_closed_slots')
              .doc(TeacherScheduleService.docId(teacherUid, day, time));
          final closed = await transaction.get(closedRef);
          if (closed.exists) {
            throw StateError('선생님이 닫아 둔 시간입니다. 다른 시간을 선택해 주세요.');
          }
        }
        final currentStatus = data['status']?.toString() ?? '';
        if (currentStatus != 'pending' && currentStatus != 'confirmed') {
          throw StateError('이미 취소되었거나 변경할 수 없는 예약입니다.');
        }
        if (data['userId']?.toString() != user.uid) {
          throw StateError('본인 예약만 옮길 수 있습니다.');
        }
        if (newOcc != null) {
          transaction.set(
            newOcc,
            TeacherScheduleService.occupiedPayload(
              teacherUid: teacherUid,
              date: day,
              time: time,
              bookingId: bookingRef.id,
              userId: user.uid,
            ),
          );
        }
        final scheduled = bookingDateTime(day, time);
        transaction.set(bookingRef, {
          'userId': user.uid,
          'memberName': data['memberName']?.toString() ?? current.memberName,
          'email': data['email']?.toString() ?? current.email,
          'phone': data['phone']?.toString() ?? current.phone,
          'courseId': enrollment.courseId,
          'weekId': week.id,
          'weekNumber': week.weekNumber,
          'weekTitle': week.title,
          'date': Timestamp.fromDate(day),
          'time': time,
          if (scheduled != null) 'scheduledAt': Timestamp.fromDate(scheduled),
          'lessonMinutes': current.storedLessonMinutes ??
              enrollment.resolvedLessonMinutes,
          'status': 'pending',
          'teacherId': teacherUid,
          'nativeTeacherId': data['nativeTeacherId']?.toString() ??
              current.nativeTeacherId,
          'nativeTeacherName': data['nativeTeacherName']?.toString() ??
              current.nativeTeacherName,
          'nativeTeacherUid': teacherUid,
          'assignedTeacherUid': data['assignedTeacherUid']?.toString() ??
              current.assignedTeacherUid,
          'assignedTeacherName': data['assignedTeacherName']?.toString() ??
              current.assignedTeacherName,
          'isSubstitute': data['isSubstitute'] == true,
          'replacesBookingId': currentRef.id,
          'studentTimeChangeRequest': true,
          'changeFromDate': data['date'],
          'changeFromTime': data['time']?.toString() ?? current.time,
          'fixedSchedule': data['fixedSchedule'] == true,
          'meetingBookingId': (data['meetingBookingId']?.toString() ?? '').isNotEmpty
              ? data['meetingBookingId'].toString()
              : currentRef.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      print('예약 이동 오류: $e');
      return '예약 시간을 옮기지 못했습니다.';
    }
  }

  static Future<String?> rejectWeekBooking(String bookingId) async {
    try {
      final ref = _firestore.collection('week_bookings').doc(bookingId);
      final snap = await ref.get();
      final data = snap.data() ?? {};
      final teacherUid = data['teacherId']?.toString() ??
          data['nativeTeacherUid']?.toString() ??
          '';
      final time = data['time']?.toString() ?? '';
      DateTime? day;
      final dateRaw = data['date'];
      if (dateRaw is Timestamp) day = dateOnly(dateRaw.toDate());

      await ref.update({
        'status': 'rejected',
        'confirmedAt': FieldValue.serverTimestamp(),
        if (data['studentTimeChangeRequest'] == true)
          'changeRequestRejected': true,
      });
      if (teacherUid.isNotEmpty && day != null && time.isNotEmpty) {
        final occRef = TeacherScheduleService.occupiedRef(teacherUid, day, time);
        final occ = await occRef.get();
        final heldBy = occ.data()?['bookingId']?.toString() ?? '';
        if (occ.exists && (heldBy.isEmpty || heldBy == bookingId)) {
          await occRef.delete();
        }
      }
      return null;
    } catch (e) {
      print('예약 거절 오류: $e');
      return '예약 거절에 실패했습니다.';
    }
  }

  /// 영상 파일을 Storage에 업로드하고 다운로드 URL을 반환한다.
  static Future<String?> uploadLessonVideo({
    required String courseId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      final safeName = fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_');
      final path =
          'online_lessons/$courseId/${DateTime.now().millisecondsSinceEpoch}_$safeName';
      final ref = _storage.ref().child(path);
      final metadata =
          SettableMetadata(contentType: _guessContentType(fileName));
      await ref.putData(bytes, metadata);
      return await ref.getDownloadURL();
    } catch (e) {
      print('영상 업로드 오류: $e');
      return null;
    }
  }

  static String _guessContentType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    return 'application/octet-stream';
  }

  static int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

/// 화상수업 횟수 증감 처리 결과.
class SessionUpdateResult {
  final String? error;
  final bool allCompleted;
  final int completedSessions;
  final int totalSessions;

  SessionUpdateResult({
    this.error,
    this.allCompleted = false,
    this.completedSessions = 0,
    this.totalSessions = 0,
  });

  bool get success => error == null;
}

/// 화상수업 처리 이력 한 건.
class SessionLog {
  final String id;
  final int delta;
  final int completedAfter;
  final int totalSessions;
  final String adminName;
  final DateTime? createdAt;

  SessionLog({
    required this.id,
    required this.delta,
    required this.completedAfter,
    required this.totalSessions,
    required this.adminName,
    this.createdAt,
  });

  factory SessionLog.fromMap(String id, Map<String, dynamic> data) {
    DateTime? createdAt;
    final createdRaw = data['createdAt'];
    if (createdRaw is Timestamp) createdAt = createdRaw.toDate();

    return SessionLog(
      id: id,
      delta: EnrollmentService._intValue(data['delta']),
      completedAfter: EnrollmentService._intValue(data['completedAfter']),
      totalSessions: EnrollmentService._intValue(data['totalSessions']),
      adminName: data['adminName']?.toString() ?? '',
      createdAt: createdAt,
    );
  }
}

/// 회차별 화상수업 (예: 1회차 화상수업).
class OnlineSession {
  final String id;
  final String courseId;
  final String title;
  final int order;
  final String meetingUrl;
  final bool isLive;
  final String hostName;
  final DateTime? scheduledAt;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final String bookingId;
  final String userId;
  final String teacherId;
  final String memberName;
  final int weekNumber;
  final bool cancelled;

  OnlineSession({
    required this.id,
    required this.courseId,
    required this.title,
    required this.order,
    required this.meetingUrl,
    required this.isLive,
    this.hostName = '',
    this.scheduledAt,
    this.startedAt,
    this.endedAt,
    this.bookingId = '',
    this.userId = '',
    this.teacherId = '',
    this.memberName = '',
    this.weekNumber = 0,
    this.cancelled = false,
  });

  /// 한 번이라도 진행되고 종료된 회차.
  bool get isFinished => !isLive && endedAt != null;

  /// 종료 버튼을 누르지 않고 창만 닫는 경우를 대비한 자동 만료 시간.
  static const Duration autoExpiry = Duration(hours: 3);

  /// 실제로 지금 입장 가능한 상태인지.
  /// isLive가 true여도 시작 후 [autoExpiry]가 지나면 종료된 것으로 본다.
  bool get isLiveNow {
    if (!isLive) return false;
    final started = startedAt;
    if (started == null) return true;
    return DateTime.now().difference(started) < autoExpiry;
  }

  /// isLive는 true지만 자동 만료 시간이 지난 상태.
  bool get isStale => isLive && !isLiveNow;

  /// 강사가 시작을 눌러 수업 중일 때만 입장할 수 있다.
  bool get canStudentJoin {
    if (cancelled || isFinished || isStale) return false;
    if (meetingUrl.trim().isEmpty) return false;
    return isLiveNow;
  }

  /// 일정은 있으나 강사가 아직 시작하지 않음. 입장 버튼은 회색으로 둔다.
  bool get isWaitingForStart {
    if (cancelled || meetingUrl.trim().isEmpty) return false;
    if (isFinished || isStale || isLiveNow) return false;
    return true;
  }

  factory OnlineSession.fromMap(String id, Map<String, dynamic> data) {
    DateTime? toDate(dynamic raw) => raw is Timestamp ? raw.toDate() : null;

    return OnlineSession(
      id: id,
      courseId: data['courseId']?.toString() ?? '',
      title: data['title']?.toString() ?? '',
      order: EnrollmentService._intValue(data['order']),
      meetingUrl: data['meetingUrl']?.toString() ?? '',
      isLive: data['isLive'] == true,
      hostName: data['hostName']?.toString() ?? '',
      scheduledAt: toDate(data['scheduledAt']),
      startedAt: toDate(data['startedAt']),
      endedAt: toDate(data['endedAt']),
      bookingId: data['bookingId']?.toString() ?? '',
      userId: data['userId']?.toString() ?? '',
      teacherId: data['teacherId']?.toString() ?? '',
      memberName: data['memberName']?.toString() ?? '',
      weekNumber: EnrollmentService._intValue(data['weekNumber']),
      cancelled: data['cancelled'] == true,
    );
  }
}

class WeekProgressRecord {
  final String weekId;
  final List<String> checkedItemIds;
  final int weekNumber;
  final String weekTitle;
  final String videoUrl;
  final List<WeekProblemLink> problemLinks;
  final List<String> photoUrls;

  WeekProgressRecord({
    required this.weekId,
    required this.checkedItemIds,
    this.weekNumber = 0,
    this.weekTitle = '',
    this.videoUrl = '',
    this.problemLinks = const [],
    this.photoUrls = const [],
  });

  factory WeekProgressRecord.fromMap(String id, Map<String, dynamic> data) {
    final raw = data['checkedItemIds'];
    final checked = raw is List
        ? raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    final links = <WeekProblemLink>[];
    final rawLinks = data['problemLinks'];
    if (rawLinks is List) {
      for (final item in rawLinks) {
        if (item is Map) {
          links.add(WeekProblemLink(
            title: item['title']?.toString() ?? '문제풀이',
            url: item['url']?.toString() ?? '',
          ));
        }
      }
    }
    final rawPhotos = data['photoUrls'];
    final photos = rawPhotos is List
        ? rawPhotos.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    return WeekProgressRecord(
      weekId: id,
      checkedItemIds: checked,
      weekNumber: EnrollmentService._intValue(data['weekNumber']),
      weekTitle: data['weekTitle']?.toString() ?? '',
      videoUrl: data['videoUrl']?.toString() ?? '',
      problemLinks: links,
      photoUrls: photos,
    );
  }
}

/// 강사가 수강생 카드에서 보는 회차별 인강·문제 진도.
class StudentWeekProgress {
  final String weekId;
  final int weekNumber;
  final String weekTitle;
  final String videoUrl;
  final List<WeekProblemLink> problemLinks;
  final bool videoChecked;
  final bool problemsChecked;
  final bool readyToBook;
  final bool tracksAssignment;
  final bool onlineProblemChecked;
  final bool workbookChecked;
  final List<String> photoUrls;

  StudentWeekProgress({
    required this.weekId,
    required this.weekNumber,
    required this.weekTitle,
    required this.videoUrl,
    required this.problemLinks,
    required this.videoChecked,
    required this.problemsChecked,
    required this.readyToBook,
    this.tracksAssignment = false,
    this.onlineProblemChecked = false,
    this.workbookChecked = false,
    this.photoUrls = const [],
  });

  String get videoLabel {
    if (weekTitle.trim().isNotEmpty) return weekTitle.trim();
    if (videoUrl.trim().isNotEmpty) return videoUrl.trim();
    return AppLanguage.instance.translate('인강');
  }

  factory StudentWeekProgress.from(
    OnlineWeek week,
    WeekProgressRecord? record,
  ) {
    final checked = record?.checkedItemIds ?? const <String>[];
    final videoUrl = (record != null && record.videoUrl.trim().isNotEmpty)
        ? record.videoUrl
        : week.videoUrl;
    final title = week.title.trim().isNotEmpty
        ? week.title
        : (record?.weekTitle ?? '');
    final problems = (record != null && record.problemLinks.isNotEmpty)
        ? record.problemLinks
        : week.problemLinks;
    final videoItems = week.checklistItems
        .where(EnrollmentService.isVideoChecklistItem)
        .toList();
    final problemItems = week.checklistItems
        .where(EnrollmentService.isProblemChecklistItem)
        .toList();
    final tracksAssignment =
        week.checklistItems.any(EnrollmentService.isAssignmentChecklistItem);
    return StudentWeekProgress(
      weekId: week.id,
      weekNumber: week.weekNumber > 0
          ? week.weekNumber
          : (record?.weekNumber ?? 0),
      weekTitle: title,
      videoUrl: videoUrl,
      problemLinks: problems,
      videoChecked: videoUrl.trim().isEmpty
          ? true
          : (videoItems.isEmpty
              ? checked.contains('watch_video')
              : videoItems.every((item) => checked.contains(item.id))),
      problemsChecked: problemItems.isEmpty
          ? checked.contains('solve_problems')
          : problemItems.every((item) => checked.contains(item.id)),
      readyToBook: EnrollmentService.isWeekReadyToBook(week, checked),
      tracksAssignment: tracksAssignment,
      onlineProblemChecked:
          checked.contains(EnrollmentService.onlineProblemChecklist.id),
      workbookChecked: checked.contains(EnrollmentService.workbookChecklist.id),
      photoUrls: record?.photoUrls ?? const [],
    );
  }
}

class WeekProblemLink {
  final String title;
  final String url;

  const WeekProblemLink({required this.title, required this.url});
}

class WeekChecklistItem {
  final String id;
  final String label;

  const WeekChecklistItem({required this.id, required this.label});
}

/// 강사 메인 목록에 올릴 가까운 수업과, 따로 모아 둘 완료 수업.
///
/// 미리 시간이 잡힌 수업은 수강생·과정마다 가장 가까운 회차만 올라온다.
/// 그 회차가 끝나면 다음 회차가 나타난다.
class TeacherBookingBoard {
  final List<WeekBooking> upcoming;
  final List<WeekBooking> finished;

  const TeacherBookingBoard({
    required this.upcoming,
    required this.finished,
  });

  bool get isEmpty => upcoming.isEmpty && finished.isEmpty;

  bool isOnDeck(WeekBooking booking) {
    for (final item in upcoming) {
      if (item.id == booking.id) return true;
    }
    return false;
  }

  static TeacherBookingBoard from(
    List<WeekBooking> bookings, {
    DateTime? now,
    bool Function(WeekBooking booking)? isCompleted,
  }) {
    final finished = <WeekBooking>[];
    final open = <WeekBooking>[];
    for (final booking in bookings) {
      // 취소·거절은 완료로 세지 않고 목록에서도 뺀다.
      if (booking.isCancelled || booking.status == 'rejected') continue;
      final done = isCompleted != null
          ? isCompleted(booking)
          : EnrollmentService.bookingHasEnded(booking, now: now);
      if (done) {
        finished.add(booking);
      } else {
        open.add(booking);
      }
    }
    finished.sort((a, b) => EnrollmentService.compareBookingStart(b, a));

    final nextByStudent = <String, WeekBooking>{};
    for (final booking in open) {
      if (booking.isPending) continue;
      final key = '${booking.userId}|${booking.courseId}';
      final current = nextByStudent[key];
      if (current == null ||
          EnrollmentService.compareBookingStart(booking, current) < 0) {
        nextByStudent[key] = booking;
      }
    }

    final upcoming = <WeekBooking>[];
    for (final booking in open) {
      if (booking.isPending) {
        upcoming.add(booking);
        continue;
      }
      final fixed = booking.fixedSchedule || booking.isJunior;
      final key = '${booking.userId}|${booking.courseId}';
      final next = nextByStudent[key];
      // 종료·피드백·별점이 안 끝난 지난 회차는 상단에 남겨 이어서 처리한다.
      final awaitingClose =
          EnrollmentService.bookingHasEnded(booking, now: now);
      // 고정·주니어는 진행/다음 1건만 상단에 두고, 나머지는 완료·이후로 묶는다.
      if (fixed) {
        if (awaitingClose ||
            (next != null && next.id == booking.id)) {
          upcoming.add(booking);
        }
        continue;
      }
      if (awaitingClose || (next != null && next.id == booking.id)) {
        upcoming.add(booking);
      }
    }
    upcoming.sort(EnrollmentService.compareBookingStart);
    return TeacherBookingBoard(upcoming: upcoming, finished: finished);
  }
}

/// 강사 수업 수당. 완료 수업 분에 따라 20분·30분 단가를 쓴다.
class TeacherFeeSchedule {
  static const int default20Won = 10000;
  static const int default30Won = 15000;

  final int fee20Won;
  final int fee30Won;

  const TeacherFeeSchedule({
    this.fee20Won = default20Won,
    this.fee30Won = default30Won,
  });

  int forMinutes(int minutes) =>
      minutes >= EnrollmentService.juniorLessonMinutes ? fee30Won : fee20Won;

  static int _nonNeg(dynamic raw, int fallback) {
    if (raw is int && raw >= 0) return raw;
    if (raw is num && raw >= 0) return raw.round();
    final parsed = int.tryParse('${raw ?? ''}'.replaceAll(',', '').trim());
    if (parsed != null && parsed >= 0) return parsed;
    return fallback;
  }

  /// 강사 문서. `lessonFee20Won`·`lessonFee30Won`을 쓰고,
  /// 예전 `lessonFeeWon`은 20분 단가로 본다.
  static TeacherFeeSchedule fromTeacher(Map<String, dynamic>? data) {
    final fee20 = _nonNeg(
      data?['lessonFee20Won'] ?? data?['lessonFeeWon'],
      default20Won,
    );
    final fee30 = _nonNeg(data?['lessonFee30Won'], default30Won);
    return TeacherFeeSchedule(fee20Won: fee20, fee30Won: fee30);
  }
}

class WeekBooking {
  final String id;
  final String userId;
  final String memberName;
  final String email;
  final String phone;
  final String courseId;
  final String weekId;
  final int weekNumber;
  final String weekTitle;
  final DateTime date;
  final String time;
  final String status;
  final String teacherId;
  final String nativeTeacherId;
  final String nativeTeacherName;
  final String nativeTeacherUid;
  final String assignedTeacherUid;
  final String assignedTeacherName;
  final bool isSubstitute;
  final String sessionId;
  final DateTime createdAt;
  final DateTime? confirmedAt;
  final String confirmedBy;
  final bool fixedSchedule;
  final String orderId;
  final String rosterTeacherId;
  /// Firestore에 저장된 수업 분. 없으면 과정 기본으로 해석한다.
  final int? storedLessonMinutes;
  final String teacherChangeRequestId;
  final String teacherChangeProposedTime;
  final String teacherChangeReason;

  /// 시간을 옮겨 새 예약이 생겨도 원래 화상방 번호를 유지한다.
  final String meetingBookingId;

  /// 수강생이 올린 시간 변경 요청. 강사가 확인하기 전에는 원래 수업이 유지된다.
  final bool studentTimeChangeRequest;
  final String replacesBookingId;
  final DateTime? changeFromDate;
  final String changeFromTime;

  WeekBooking({
    required this.id,
    required this.userId,
    required this.memberName,
    required this.email,
    this.phone = '',
    required this.courseId,
    required this.weekId,
    required this.weekNumber,
    required this.weekTitle,
    required this.date,
    required this.time,
    required this.status,
    required this.teacherId,
    this.nativeTeacherId = '',
    this.nativeTeacherName = '',
    this.nativeTeacherUid = '',
    this.assignedTeacherUid = '',
    this.assignedTeacherName = '',
    this.isSubstitute = false,
    this.sessionId = '',
    required this.createdAt,
    this.confirmedAt,
    this.confirmedBy = '',
    this.fixedSchedule = false,
    this.orderId = '',
    this.rosterTeacherId = '',
    this.storedLessonMinutes,
    this.teacherChangeRequestId = '',
    this.teacherChangeProposedTime = '',
    this.teacherChangeReason = '',
    this.meetingBookingId = '',
    this.studentTimeChangeRequest = false,
    this.replacesBookingId = '',
    this.changeFromDate,
    this.changeFromTime = '',
  });

  bool get isAppliedChangeRequest => status == 'applied';

  bool get isPendingStudentTimeChange =>
      studentTimeChangeRequest && status == 'pending';

  String get roomBookingId =>
      meetingBookingId.trim().isNotEmpty ? meetingBookingId.trim() : id;

  bool get isJunior => EnrollmentService.isJuniorCourse(courseId);

  bool get hasTeacherChangeRequest => teacherChangeRequestId.isNotEmpty;

  int get lessonMinutes => EnrollmentService.resolveLessonMinutes(
        courseId: courseId,
        storedMinutes: storedLessonMinutes,
      );

  bool get isPending => status == 'pending';
  bool get isConfirmed => status == 'confirmed';
  bool get isCancelled => status == 'cancelled';

  bool isGuestFor(String teacherUid) {
    if (teacherUid.isEmpty) return false;
    if (assignedTeacherUid.isNotEmpty) return assignedTeacherUid != teacherUid;
    return isSubstitute;
  }

  String get calendarLabel {
    if (isPending) return AppLanguage.instance.translate('대기');
    final name = memberName.trim();
    if (name.isEmpty) return AppLanguage.instance.translate('확정');
    return scheduleStudentName(name);
  }

  static String scheduleStudentName(String name) {
    final chars = name.runes.toList();
    return chars.length > 8 ? String.fromCharCodes(chars.take(8)) : name;
  }

  String get statusLabel {
    switch (status) {
      case 'confirmed':
        return AppLanguage.instance.translate('강사 확인 완료');
      case 'rejected':
        return AppLanguage.instance.translate('거절됨');
      case 'cancelled':
        return AppLanguage.instance.translate('취소됨');
      default:
        return AppLanguage.instance.translate('강사 확인 대기');
    }
  }

  factory WeekBooking.fromMap(String id, Map<String, dynamic> data) {
    DateTime toDate(dynamic raw) {
      if (raw is Timestamp) return EnrollmentService.dateOnly(raw.toDate());
      return EnrollmentService.dateOnly(DateTime.now());
    }

    DateTime? toDateTime(dynamic raw) =>
        raw is Timestamp ? raw.toDate() : null;

    return WeekBooking(
      id: id,
      userId: data['userId']?.toString() ?? '',
      memberName: data['memberName']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      phone: data['phone']?.toString() ?? '',
      courseId: data['courseId']?.toString() ?? '',
      weekId: data['weekId']?.toString() ?? '',
      weekNumber: EnrollmentService._intValue(data['weekNumber']),
      weekTitle: data['weekTitle']?.toString() ?? '',
      date: toDate(data['date']),
      time: data['time']?.toString() ?? '',
      status: data['status']?.toString() ?? 'pending',
      teacherId: data['teacherId']?.toString() ?? '',
      nativeTeacherId: data['nativeTeacherId']?.toString() ?? '',
      nativeTeacherName: data['nativeTeacherName']?.toString() ?? '',
      nativeTeacherUid: data['nativeTeacherUid']?.toString() ?? '',
      assignedTeacherUid: data['assignedTeacherUid']?.toString() ?? '',
      assignedTeacherName: data['assignedTeacherName']?.toString() ?? '',
      isSubstitute: data['isSubstitute'] == true,
      sessionId: data['sessionId']?.toString() ?? '',
      createdAt: toDateTime(data['createdAt']) ?? DateTime.now(),
      confirmedAt: toDateTime(data['confirmedAt']),
      confirmedBy: data['confirmedBy']?.toString() ?? '',
      fixedSchedule: data['fixedSchedule'] == true,
      rosterTeacherId: data['rosterTeacherId']?.toString() ?? '',
      orderId: data['orderId']?.toString() ?? '',
      storedLessonMinutes: () {
        final raw = data['lessonMinutes'];
        if (raw is int && raw > 0) return raw;
        if (raw is num && raw > 0) return raw.round();
        return int.tryParse('${raw ?? ''}'.trim());
      }(),
      meetingBookingId: data['meetingBookingId']?.toString() ?? '',
      studentTimeChangeRequest: data['studentTimeChangeRequest'] == true,
      replacesBookingId: data['replacesBookingId']?.toString() ?? '',
      changeFromDate: data['changeFromDate'] is Timestamp
          ? EnrollmentService.dateOnly((data['changeFromDate'] as Timestamp).toDate())
          : null,
      changeFromTime: data['changeFromTime']?.toString() ?? '',
      teacherChangeRequestId:
          data['teacherChangeRequestId']?.toString() ?? '',
      teacherChangeProposedTime:
          data['teacherChangeProposedTime']?.toString() ?? '',
      teacherChangeReason: data['teacherChangeReason']?.toString() ?? '',
    );
  }
}

/// 강사 스케줄의 이번 달 진행·취소·수입.
class TeacherMonthStats {
  final int year;
  final int month;
  final int completedCount;
  final int cancelledCount;
  final int awaitingCount;
  final int ratedCount;
  final int starSum;
  final TeacherFeeSchedule fees;
  final int incomeWon;

  TeacherMonthStats({
    required this.year,
    required this.month,
    required this.completedCount,
    required this.cancelledCount,
    this.awaitingCount = 0,
    this.ratedCount = 0,
    this.starSum = 0,
    TeacherFeeSchedule? fees,
    int? incomeWon,
    @Deprecated('Use fees.fee20Won') int? lessonFeeWon,
  })  : fees = fees ??
            TeacherFeeSchedule(
              fee20Won: lessonFeeWon ?? EnrollmentService.lessonPayWon,
            ),
        incomeWon = incomeWon ??
            (completedCount *
                (fees ??
                        TeacherFeeSchedule(
                          fee20Won:
                              lessonFeeWon ?? EnrollmentService.lessonPayWon,
                        ))
                    .fee20Won);

  int get lessonFeeWon => fees.fee20Won;

  String get monthLabel =>
      AppLanguage.instance.fill('{p0}년 {p1}월', {'p0': year, 'p1': month});

  double? get averageStars =>
      ratedCount <= 0 ? null : starSum / ratedCount;

  String get averageStarsLabel {
    final avg = averageStars;
    if (avg == null) return '-';
    return AppLanguage.instance
        .fill('{p0}점', {'p0': avg.toStringAsFixed(1)});
  }

  String get incomeLabel {
    final digits = incomeWon.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return AppLanguage.instance.fill('{p0}원', {'p0': buffer.toString()});
  }

  static bool taughtBy(WeekBooking booking, String teacherUid) {
    if (teacherUid.isEmpty) return false;
    return booking.teacherId == teacherUid ||
        booking.nativeTeacherUid == teacherUid;
  }

  static TeacherMonthStats fromBookings({
    required List<WeekBooking> bookings,
    required String teacherUid,
    required bool Function(WeekBooking booking) isCompleted,
    bool Function(WeekBooking booking)? isAwaitingPay,
    int ratedCount = 0,
    int starSum = 0,
    DateTime? now,
    TeacherFeeSchedule? fees,
    @Deprecated('Use fees') int? lessonFeeWon,
  }) {
    final schedule = fees ??
        TeacherFeeSchedule(
          fee20Won: lessonFeeWon ?? EnrollmentService.lessonPayWon,
        );
    final current = now ?? DateTime.now();
    var completed = 0;
    var cancelled = 0;
    var awaiting = 0;
    var income = 0;
    for (final booking in bookings) {
      if (!taughtBy(booking, teacherUid)) continue;
      if (booking.date.year != current.year ||
          booking.date.month != current.month) {
        continue;
      }
      if (booking.status == 'rejected' || booking.status == 'cancelled') {
        cancelled += 1;
      } else if (booking.isConfirmed && isCompleted(booking)) {
        completed += 1;
        income += schedule.forMinutes(booking.lessonMinutes);
      } else if (booking.isConfirmed &&
          (isAwaitingPay?.call(booking) ?? false)) {
        awaiting += 1;
      }
    }
    return TeacherMonthStats(
      year: current.year,
      month: current.month,
      completedCount: completed,
      cancelledCount: cancelled,
      awaitingCount: awaiting,
      ratedCount: ratedCount,
      starSum: starSum,
      fees: schedule,
      incomeWon: income,
    );
  }
}

class OnlineWeek {
  final String id;
  final String courseId;
  final int weekNumber;
  final String title;
  final String description;
  final String videoUrl;
  final List<WeekProblemLink> problemLinks;
  final List<WeekChecklistItem> checklistItems;

  OnlineWeek({
    required this.id,
    required this.courseId,
    required this.weekNumber,
    required this.title,
    required this.description,
    required this.videoUrl,
    this.problemLinks = const [],
    this.checklistItems = const [],
  });

  int checkedCount(List<String> checkedIds) {
    if (checklistItems.isEmpty) return 0;
    return checklistItems.where((item) => checkedIds.contains(item.id)).length;
  }

  factory OnlineWeek.fromMap(String id, Map<String, dynamic> data) {
    final links = <WeekProblemLink>[];
    final rawLinks = data['problemLinks'];
    if (rawLinks is List) {
      for (final item in rawLinks) {
        if (item is Map) {
          final url = item['url']?.toString() ?? '';
          if (url.isEmpty) continue;
          links.add(WeekProblemLink(
            title: item['title']?.toString() ?? '문제풀이',
            url: url,
          ));
        }
      }
    }

    final checks = <WeekChecklistItem>[];
    final rawChecks = data['checklistItems'];
    if (rawChecks is List) {
      for (var i = 0; i < rawChecks.length; i++) {
        final item = rawChecks[i];
        if (item is Map) {
          final label = item['label']?.toString() ?? '';
          if (label.isEmpty) continue;
          final itemId = item['id']?.toString().trim();
          checks.add(WeekChecklistItem(
            id: (itemId == null || itemId.isEmpty) ? 'item_$i' : itemId,
            label: label,
          ));
        } else if (item != null) {
          checks.add(WeekChecklistItem(id: 'item_$i', label: item.toString()));
        }
      }
    }

    return OnlineWeek(
      id: id,
      courseId: data['courseId']?.toString() ?? '',
      weekNumber: EnrollmentService._intValue(data['weekNumber']),
      title: data['title']?.toString() ?? '',
      description: data['description']?.toString() ?? '',
      videoUrl: UrlUtil.normalizeVideoUrl(data['videoUrl']?.toString() ?? ''),
      problemLinks: links,
      checklistItems: checks,
    );
  }
}

class CatalogLesson {
  final int order;
  final String title;
  final String videoUrl;
  final String problemTitle;
  final String problemUrl;

  const CatalogLesson({
    required this.order,
    required this.title,
    required this.videoUrl,
    this.problemTitle = '리뷰 및 문제풀이',
    this.problemUrl = '',
  });
}

class OnlineLesson {
  final String id;
  final String title;
  final String description;
  final String videoUrl;
  final int order;

  OnlineLesson({
    required this.id,
    required this.title,
    required this.description,
    required this.videoUrl,
    required this.order,
  });

  factory OnlineLesson.fromMap(String id, Map<String, dynamic> data) {
    return OnlineLesson(
      id: id,
      title: data['title']?.toString() ?? '',
      description: data['description']?.toString() ?? '',
      videoUrl: data['videoUrl']?.toString() ?? '',
      order: (data['order'] is int) ? data['order'] as int : 0,
    );
  }
}

class FixedSession {
  final int weekNumber;
  final DateTime date;
  final String time;

  const FixedSession({
    required this.weekNumber,
    required this.date,
    required this.time,
  });

  static FixedSession? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final weekNumber = EnrollmentService._intValue(raw['weekNumber']);
    final time = raw['time']?.toString() ?? '';
    final dateRaw = raw['date'];
    if (weekNumber <= 0 || dateRaw is! Timestamp || time.isEmpty) return null;
    return FixedSession(
      weekNumber: weekNumber,
      date: EnrollmentService.dateOnly(dateRaw.toDate()),
      time: time,
    );
  }
}

class EnrollmentRecord {
  final String id;
  final String userId;
  final String email;
  final String memberName;
  final String courseId;
  final bool isActive;
  final int totalSessions;
  final int completedSessions;
  final int remainingSessions;
  final bool isPaid;
  final int paidAmount;
  final String paymentNote;
  final DateTime? paidAt;
  final String nativeTeacherId;
  final String nativeTeacherName;
  final String nativeTeacherUid;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final DateTime? lastSessionAt;
  final int adminUnlockedThrough;
  /// 체크리스트를 마친 마지막 회차. 인강+화상에서 다음 회차 개방용.
  final int checklistUnlockedThrough;
  final String plan;
  final List<FixedSession> sessionPlan;
  final int juniorLevel;
  final String juniorLevelBand;
  /// 배정에 저장된 수업 분. 재원생 20/30 선택용. 0이면 과정 기본.
  final int lessonMinutes;

  EnrollmentRecord({
    required this.id,
    required this.userId,
    required this.email,
    required this.memberName,
    required this.courseId,
    required this.isActive,
    required this.totalSessions,
    required this.completedSessions,
    required this.remainingSessions,
    this.isPaid = false,
    this.paidAmount = 0,
    this.paymentNote = '',
    this.paidAt,
    this.nativeTeacherId = '',
    this.nativeTeacherName = '',
    this.nativeTeacherUid = '',
    this.expiresAt,
    this.createdAt,
    this.lastSessionAt,
    this.adminUnlockedThrough = 0,
    this.checklistUnlockedThrough = 0,
    this.plan = OnlinePlan.bundle,
    this.sessionPlan = const [],
    this.juniorLevel = 0,
    this.juniorLevelBand = '',
    this.lessonMinutes = 0,
  });

  /// 이 배정의 실제 수업 분(재원생 선택분 포함).
  int get resolvedLessonMinutes => EnrollmentService.resolveLessonMinutes(
        courseId: courseId,
        enrollmentMinutes: lessonMinutes > 0 ? lessonMinutes : null,
      );

  JuniorLevel? get juniorLevelInfo => JuniorLevel.parse(
        band: juniorLevelBand,
        level: juniorLevel,
      );

  FixedSession? sessionAt(int weekNumber) {
    for (final session in sessionPlan) {
      if (session.weekNumber == weekNumber) return session;
    }
    return null;
  }

  OnlineCourse? get course => OnlineCourse.findById(courseId);

  bool get includesLessons => plan != OnlinePlan.speaking;

  bool get includesSpeaking => plan != OnlinePlan.lecture;

  OnlineNativeTeacher? get nativeTeacher => OnlineNativeTeacher.findAssigned(
        profileId: nativeTeacherId,
        accountUid: nativeTeacherUid,
      );

  String get nativeTeacherLabel {
    final teacher = nativeTeacher;
    if (teacher != null) return teacher.name;
    return nativeTeacherName;
  }

  int get unlockedSessionNumber =>
      EnrollmentService.unlockedSessionNumber(this);

  int get remainingDeadlineWeeks =>
      EnrollmentService.remainingDeadlineWeeks(this);

  DateTime? get effectiveExpiresAt =>
      EnrollmentService.effectiveExpiresAt(this);

  factory EnrollmentRecord.fromMap(String id, Map<String, dynamic> data) {
    DateTime? expiresAt;
    final expiresRaw = data['expiresAt'];
    if (expiresRaw is Timestamp) expiresAt = expiresRaw.toDate();

    DateTime? createdAt;
    final createdRaw = data['createdAt'];
    if (createdRaw is Timestamp) createdAt = createdRaw.toDate();

    DateTime? lastSessionAt;
    final lastRaw = data['lastSessionAt'];
    if (lastRaw is Timestamp) lastSessionAt = lastRaw.toDate();

    DateTime? paidAt;
    final paidRaw = data['paidAt'];
    if (paidRaw is Timestamp) paidAt = paidRaw.toDate();

    final courseId = data['courseId']?.toString() ?? '';
    final storedPlan = OnlinePlan.resolve(
      stored: data['plan']?.toString(),
      courseId: courseId,
    );
    final plan = OnlineCourse.findById(courseId)?.fixedSpeakingPrice == true
        ? OnlinePlan.speaking
        : storedPlan;
    final sessionPlan = <FixedSession>[];
    final rawPlan = data['sessionPlan'];
    if (rawPlan is List) {
      for (final item in rawPlan) {
        final session = FixedSession.fromMap(item);
        if (session != null) sessionPlan.add(session);
      }
      sessionPlan.sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
    }

    return EnrollmentRecord(
      id: id,
      userId: data['userId']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      memberName: data['memberName']?.toString() ?? '',
      courseId: courseId,
      isActive: data['isActive'] != false,
      totalSessions: EnrollmentService._intValue(data['totalSessions']),
      completedSessions: EnrollmentService._intValue(data['completedSessions']),
      remainingSessions: data.containsKey('remainingSessions')
          ? EnrollmentService._intValue(data['remainingSessions'])
          : (EnrollmentService._intValue(data['totalSessions']) -
                  EnrollmentService._intValue(data['completedSessions']))
              .clamp(0, 1 << 31)
              .toInt(),
      isPaid: data['isPaid'] == true,
      paidAmount: EnrollmentService._intValue(data['paidAmount']),
      paymentNote: data['paymentNote']?.toString() ?? '',
      paidAt: paidAt,
      nativeTeacherId: data['nativeTeacherId']?.toString() ?? '',
      nativeTeacherName: data['nativeTeacherName']?.toString() ?? '',
      nativeTeacherUid: data['nativeTeacherUid']?.toString() ?? '',
      expiresAt: expiresAt,
      createdAt: createdAt,
      lastSessionAt: lastSessionAt,
      adminUnlockedThrough:
          EnrollmentService._intValue(data['adminUnlockedThrough']),
      checklistUnlockedThrough:
          EnrollmentService._intValue(data['checklistUnlockedThrough']),
      plan: plan,
      sessionPlan: sessionPlan,
      juniorLevel: EnrollmentService._intValue(data['juniorLevel']),
      juniorLevelBand: data['juniorLevelBand']?.toString() ?? '',
      lessonMinutes: EnrollmentService._intValue(data['lessonMinutes']),
    );
  }
}
