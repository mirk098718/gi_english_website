/// 사이트 path URL 상수·헬퍼. go_router 위치 문자열만 다룬다.
class AppRoutes {
  static const home = '/';
  static const online = '/online';
  static const academy = '/academy';
  static const courses = '/courses';
  static const junior = '/junior';
  static const classroom = '/classroom';
  static const checkout = '/checkout';
  static const teacherSelect = '/teacher-select';
  static const letsTalk = '/lets-talk';
  static const login = '/login';
  static const register = '/register';
  static const teachers = '/teachers';
  static const map = '/map';
  static const consultation = '/consultation';
  static const program = '/program';
  static const coding = '/coding';
  static const nz = '/nz';
  static const camp = '/camp';
  static const allDay = '/all-day';
  static const curriculumEle = '/curriculum/ele';
  static const curriculumMiddle = '/curriculum/middle';
  static const curriculumHigh = '/curriculum/high';
  static const notices = '/notices';
  static const gallery = '/gallery';
  static const faq = '/faq';
  static const terms = '/terms';
  static const privacy = '/privacy';
  static const refund = '/refund';
  static const board = '/board';
  static const levelTest = '/level-test';
  static const paymentSuccess = '/payment/success';
  static const paymentFail = '/payment/fail';
  static const schedule = '/schedule';
  static const admin = '/admin';
  static const adminLogin = '/admin/login';

  static String course(String courseId) => '$courses/$courseId';

  static String classroomCourse(String courseId) =>
      '$classroom/course/$courseId';

  static String notice(String noticeId) => '$notices/$noticeId';

  static String checkoutPath({
    String? courseId,
    String? plan,
    int? sessions,
    bool extend = false,
  }) {
    return _withQuery(checkout, {
      if (courseId != null && courseId.isNotEmpty) 'courseId': courseId,
      if (plan != null && plan.isNotEmpty) 'plan': plan,
      if (sessions != null) 'sessions': '$sessions',
      if (extend) 'extend': '1',
    });
  }

  static String teacherSelectPath({
    required String courseId,
    String plan = '',
    int sessions = 0,
    bool extend = false,
    String? juniorLevel,
  }) {
    return _withQuery(teacherSelect, {
      'courseId': courseId,
      if (plan.isNotEmpty) 'plan': plan,
      if (sessions > 0) 'sessions': '$sessions',
      if (extend) 'extend': '1',
      if (juniorLevel != null && juniorLevel.isNotEmpty)
        'juniorLevel': juniorLevel,
    });
  }

  static String schedulePath({
    bool showAllBookings = false,
    String teacherUid = '',
  }) {
    return _withQuery(schedule, {
      if (showAllBookings) 'all': '1',
      if (teacherUid.isNotEmpty) 'teacher': teacherUid,
    });
  }

  static String _withQuery(String path, Map<String, String> params) {
    if (params.isEmpty) return path;
    return Uri(path: path, queryParameters: params).toString();
  }
}
