import 'package:flutter/material.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/util/AppRoutes.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/MenuUtil.dart';
import 'package:gi_english_website/widget/ClassPlacementDialog.dart';

class SiteNavItem {
  final String label;
  final String path;

  const SiteNavItem(this.label, this.path);
}

class SiteNavGroup {
  final String title;
  final List<SiteNavItem> items;

  const SiteNavGroup(this.title, this.items);
}

/// 온라인 우선 헤더에서 쓰는 목적지. 학원 페이지는 「글림아일랜드 어학원」 아래로 모은다.
class SiteNav {
  static final List<SiteNavGroup> academyGroups = [
    SiteNavGroup('소개', [
      SiteNavItem('학원 홈', AppRoutes.home),
      SiteNavItem('교원/운영시스템 소개', AppRoutes.teachers),
      SiteNavItem('상담/오시는 길', AppRoutes.map),
    ]),
    SiteNavGroup('프로그램', [
      SiteNavItem('정규프로그램', AppRoutes.program),
      SiteNavItem('선택프로그램', AppRoutes.coding),
      SiteNavItem('뉴질랜드프로그램', AppRoutes.nz),
    ]),
    SiteNavGroup('커리큘럼', [
      SiteNavItem('정규 초등부', AppRoutes.curriculumEle),
      SiteNavItem('정규 중등부', AppRoutes.curriculumMiddle),
      SiteNavItem('정규 고등부', AppRoutes.curriculumHigh),
    ]),
    SiteNavGroup('커뮤니티', [
      SiteNavItem('공지사항', AppRoutes.notices),
      SiteNavItem('갤러리', AppRoutes.gallery),
      SiteNavItem('FAQ', AppRoutes.faq),
    ]),
  ];

  static bool get isMemberLoggedIn => AuthService.currentUser != null;

  static void goHome(BuildContext context) {
    MenuUtil.go(context, AppRoutes.home);
  }

  /// 로그인 상태의 좌측 상단 로고. 온라인 메인으로 간다.
  static void goLogo(BuildContext context) {
    if (isMemberLoggedIn) {
      MenuUtil.go(context, AppRoutes.online);
      return;
    }
    goHome(context);
  }

  static void goCourses(BuildContext context, {String? courseId}) {
    if (courseId != null && courseId.isNotEmpty) {
      MenuUtil.go(context, AppRoutes.course(courseId));
      return;
    }
    MenuUtil.go(context, AppRoutes.courses);
  }

  static void goCourse(BuildContext context, OnlineCourse course) {
    goCourses(context, courseId: course.id);
  }

  static void goClassroom(BuildContext context) {
    if (!isMemberLoggedIn) return;
    MenuUtil.go(context, AppRoutes.classroom);
  }

  static void goLetsTalk(BuildContext context) {
    MenuUtil.go(context, AppRoutes.letsTalk);
  }

  static void goAcademy(BuildContext context) {
    MenuUtil.go(context, AppRoutes.home);
  }

  static void goAcademyProgram(BuildContext context) {
    MenuUtil.go(context, AppRoutes.program);
  }

  static void goConsultation(BuildContext context) {
    MenuUtil.go(context, AppRoutes.map);
  }

  static void goLogin(BuildContext context) {
    MenuUtil.go(context, AppRoutes.login);
  }

  static void goAdminHub(BuildContext context) {
    MenuUtil.go(context, AppRoutes.admin);
  }

  static Future<void> goAdminLogin(BuildContext context) {
    return MenuUtil.push(context, AppRoutes.adminLogin);
  }

  static void openJuniorLevelTest(BuildContext context) {
    if (!isMemberLoggedIn) return;
    MenuUtil.go(context, AppRoutes.levelTest);
  }

  static void openPlacement(BuildContext context) {
    if (!isMemberLoggedIn) return;
    ClassPlacementDialog.show(
      context,
      onViewCourse: (course) {
        Navigator.of(context).pop();
        goCourse(context, course);
      },
    );
  }

  static void openPage(BuildContext context, SiteNavItem item) {
    MenuUtil.go(context, item.path);
  }
}
