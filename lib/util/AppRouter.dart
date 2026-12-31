import 'package:flutter/material.dart';
import 'package:gi_english_website/admin/page/AdminLoginPage.dart';
import 'package:gi_english_website/class/JuniorLevel.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/class/OnlinePlan.dart';
import 'package:gi_english_website/pages/AdminOnlineHubPage.dart';
import 'package:gi_english_website/pages/AdminTeacherScheduleTab.dart';
import 'package:gi_english_website/pages/JuniorLevelTestPage.dart';
import 'package:gi_english_website/pages/MemberLoginPage.dart';
import 'package:gi_english_website/pages/MemberRegisterPage.dart';
import 'package:gi_english_website/pages/NoticeDetailPage.dart';
import 'package:gi_english_website/pages/OnlineCheckoutPage.dart';
import 'package:gi_english_website/pages/OnlineCourseDetailPage.dart';
import 'package:gi_english_website/pages/OnlineTeacherSelectPage.dart';
import 'package:gi_english_website/pages/PaymentResultPage.dart';
import 'package:gi_english_website/pages/SchoolAboutPage.dart';
import 'package:gi_english_website/pages/SchoolAllDayPage.dart';
import 'package:gi_english_website/pages/SchoolCampPage.dart';
import 'package:gi_english_website/pages/SchoolCodingPage.dart';
import 'package:gi_english_website/pages/SchoolCommunityBoardPage.dart';
import 'package:gi_english_website/pages/SchoolCommunityFAQPage.dart';
import 'package:gi_english_website/pages/SchoolCommunityNoticePage.dart';
import 'package:gi_english_website/pages/SchoolCurriculumElePage.dart';
import 'package:gi_english_website/pages/SchoolCurriculumHighSchoolPage.dart';
import 'package:gi_english_website/pages/SchoolCurriculumMiddleSchoolPage.dart';
import 'package:gi_english_website/pages/SchoolGalleryPage.dart';
import 'package:gi_english_website/pages/SchoolLetsTalkPage.dart';
import 'package:gi_english_website/pages/SchoolMainPage.dart';
import 'package:gi_english_website/pages/SchoolMapPage.dart';
import 'package:gi_english_website/pages/SchoolNZPage.dart';
import 'package:gi_english_website/pages/SchoolOnlineClassroomPage.dart';
import 'package:gi_english_website/pages/SchoolOnlineCurriculumPage.dart';
import 'package:gi_english_website/pages/SchoolOnlineJuniorCurriculumPage.dart';
import 'package:gi_english_website/pages/SchoolProgramPage.dart';
import 'package:gi_english_website/pages/SchoolTeachersPage.dart';
import 'package:gi_english_website/pages/SitePolicyPage.dart';
import 'package:gi_english_website/pages/WorkingAdminLoginPage.dart';
import 'package:gi_english_website/util/AppRoutes.dart';
import 'package:go_router/go_router.dart';

class AppRouter {
  AppRouter._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static final GoRouter router = GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: AppRoutes.home,
    redirect: _redirectLegacyViews,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (_, __) => const SchoolMainPage(),
      ),
      GoRoute(
        path: AppRoutes.online,
        redirect: (_, __) => AppRoutes.home,
      ),
      GoRoute(
        path: AppRoutes.academy,
        builder: (_, __) => const SchoolAboutPage(),
      ),
      GoRoute(
        path: AppRoutes.courses,
        builder: (_, state) => SchoolOnlineCurriculumPage(
          initialCourseId: state.uri.queryParameters['courseId'],
          initialPlan: state.uri.queryParameters['plan'],
        ),
        routes: [
          GoRoute(
            path: ':courseId',
            builder: (_, state) => SchoolOnlineCurriculumPage(
              initialCourseId: state.pathParameters['courseId'],
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.junior,
        builder: (_, __) => const SchoolOnlineJuniorCurriculumPage(),
      ),
      GoRoute(
        path: AppRoutes.classroom,
        builder: (_, __) => const SchoolOnlineClassroomPage(),
        routes: [
          GoRoute(
            path: 'course/:courseId',
            builder: (_, state) {
              final id = state.pathParameters['courseId'] ?? '';
              final course = OnlineCourse.findById(id);
              if (course == null) {
                return const _MissingCoursePage();
              }
              return OnlineCourseDetailPage(course: course);
            },
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.checkout,
        builder: (_, state) {
          final q = state.uri.queryParameters;
          return OnlineCheckoutPage(
            initialCourseId: q['courseId'],
            initialPlan: q['plan'],
            initialSessions: int.tryParse(q['sessions'] ?? ''),
            extendEnrollment: q['extend'] == '1',
          );
        },
      ),
      GoRoute(
        path: AppRoutes.teacherSelect,
        builder: (_, state) {
          final q = state.uri.queryParameters;
          final courseId = q['courseId'] ?? '';
          final course = OnlineCourse.findById(courseId);
          if (course == null) {
            return const _MissingCoursePage();
          }
          final juniorRaw = q['juniorLevel'] ?? '';
          return OnlineTeacherSelectPage(
            course: course,
            plan: q['plan'] ?? OnlinePlan.bundle,
            sessionCount: int.tryParse(q['sessions'] ?? '') ?? 0,
            extendEnrollment: q['extend'] == '1',
            juniorLevel:
                juniorRaw.isEmpty ? null : JuniorLevel.tryParse(juniorRaw),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.letsTalk,
        builder: (_, __) => const SchoolLetsTalkPage(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (_, __) => const MemberLoginPage(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, __) => const MemberRegisterPage(),
      ),
      GoRoute(
        path: AppRoutes.teachers,
        builder: (_, __) => const SchoolTeachersPage(),
      ),
      GoRoute(
        path: AppRoutes.map,
        builder: (_, __) => const SchoolMapPage(),
      ),
      GoRoute(
        path: AppRoutes.consultation,
        redirect: (_, __) => AppRoutes.map,
      ),
      GoRoute(
        path: AppRoutes.program,
        builder: (_, __) => const SchoolProgramPage(),
      ),
      GoRoute(
        path: AppRoutes.coding,
        builder: (_, __) => const SchoolCodingPage(),
      ),
      GoRoute(
        path: AppRoutes.nz,
        builder: (_, __) => const SchoolNZPage(),
      ),
      GoRoute(
        path: AppRoutes.camp,
        builder: (_, __) => const SchoolCampPage(),
      ),
      GoRoute(
        path: AppRoutes.allDay,
        builder: (_, __) => const SchoolAllDayPage(),
      ),
      GoRoute(
        path: AppRoutes.curriculumEle,
        builder: (_, __) => const SchoolCurriculumElePage(),
      ),
      GoRoute(
        path: AppRoutes.curriculumMiddle,
        builder: (_, __) => const SchoolCurriculumMiddleSchoolPage(),
      ),
      GoRoute(
        path: AppRoutes.curriculumHigh,
        builder: (_, __) => const SchoolCurriculumHighSchoolPage(),
      ),
      GoRoute(
        path: AppRoutes.notices,
        builder: (_, __) => const SchoolCommunityNoticePage(),
        routes: [
          GoRoute(
            path: ':noticeId',
            builder: (_, state) => NoticeDetailPage(
              noticeId: state.pathParameters['noticeId'] ?? '',
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.gallery,
        builder: (_, __) => const SchoolGalleryPage(),
      ),
      GoRoute(
        path: AppRoutes.faq,
        builder: (_, __) => const SchoolCommunityFAQPage(),
      ),
      GoRoute(
        path: AppRoutes.terms,
        builder: (_, __) => const SitePolicyPage(kind: SitePolicyKind.terms),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        builder: (_, __) => const SitePolicyPage(kind: SitePolicyKind.privacy),
      ),
      GoRoute(
        path: AppRoutes.refund,
        builder: (_, __) => const SitePolicyPage(kind: SitePolicyKind.refund),
      ),
      GoRoute(
        path: AppRoutes.board,
        builder: (_, __) => const SchoolCommunityBoardPage(),
      ),
      GoRoute(
        path: AppRoutes.levelTest,
        builder: (_, __) => const JuniorLevelTestPage(),
      ),
      GoRoute(
        path: AppRoutes.paymentSuccess,
        builder: (_, state) =>
            PaymentResultPage.fromUri(state.uri, success: true),
      ),
      GoRoute(
        path: AppRoutes.paymentFail,
        builder: (_, state) =>
            PaymentResultPage.fromUri(state.uri, success: false),
      ),
      GoRoute(
        path: AppRoutes.schedule,
        builder: (_, state) {
          final q = state.uri.queryParameters;
          return AdminTeacherSchedulePage(
            showAllBookings: q['all'] == '1',
            teacherUid: q['teacher'] ?? '',
          );
        },
      ),
      GoRoute(
        path: AppRoutes.admin,
        builder: (_, __) => const AdminOnlineHubPage(),
      ),
      GoRoute(
        path: AppRoutes.adminLogin,
        builder: (_, __) => const WorkingAdminLoginPage(category: 'general'),
      ),
      // 예전 관리자 로그인 페이지 진입점 유지
      GoRoute(
        path: '/admin/legacy-login',
        builder: (_, __) => const AdminLoginPage(),
      ),
    ],
    errorBuilder: (_, __) => const SchoolMainPage(),
  );

  static String? _redirectLegacyViews(BuildContext context, GoRouterState state) {
    final view = state.uri.queryParameters['view'];
    if (view == 'online') return AppRoutes.home;
    if (view == 'talk') return AppRoutes.letsTalk;
    if (view == 'schedule') {
      return AppRoutes.schedulePath(
        showAllBookings: state.uri.queryParameters['all'] == '1',
        teacherUid: state.uri.queryParameters['teacher'] ?? '',
      );
    }
    final path = state.uri.path.toLowerCase();
    if (path.contains('/online') && path != AppRoutes.online) {
      // already handled by exact routes; no-op
    }
    return null;
  }
}

class _MissingCoursePage extends StatelessWidget {
  const _MissingCoursePage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('과정을 찾을 수 없습니다.'),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => context.go(AppRoutes.courses),
              child: const Text('과정 목록으로'),
            ),
          ],
        ),
      ),
    );
  }
}
