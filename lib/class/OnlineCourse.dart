import 'package:flutter/material.dart';
import 'package:gi_english_website/class/AdultBundlePackage.dart';
import 'package:gi_english_website/class/JuniorCurriculum.dart';
import 'package:gi_english_website/class/OnlinePlan.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/Palette.dart';

/// 성인 온라인 프로그램(인강) 과정 정보.
/// id는 Firestore의 수강 정보(enrollments.courseId)와 매칭된다.
class OnlineCourse {
  final String id;
  final int order;
  final String title;
  final String subtitle;
  final String description;
  final String imageAsset;
  final List<String> highlights;
  final Color accentColor;

  /// 인강+퀴즈+화상 Basic([defaultSessions]회) 패키지 금액 (원).
  final int price;

  /// 인강+퀴즈만 판매할 때의 안내 금액 (원). 레벨당 [OnlinePlan.lessonsPerLevel]편.
  /// 화상 [defaultSessions]회를 따로 더하면 묶음보다 비싸다.
  final int lecturePrice;

  /// 기본 포함 화상수업 횟수. Basic 패키지 기준.
  final int defaultSessions;

  /// 회당 금액이 아니라 [price]와 [defaultSessions]를 그대로 받는 화상 상품.
  /// 주니어 커리큘럼과 재원생 프리토킹이 여기 해당한다.
  final bool fixedSpeakingPrice;

  const OnlineCourse({
    required this.id,
    required this.order,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.imageAsset,
    required this.highlights,
    required this.accentColor,
    required this.price,
    required this.lecturePrice,
    this.defaultSessions = 8,
    this.fixedSpeakingPrice = false,
  });

  static const List<OnlineCourse> all = [
    OnlineCourse(
      id: 'beginner_phonics',
      order: 1,
      title: '왕초보 영어',
      subtitle: '기초회화',
      description:
          '알파벳만 알아도 가능! 기초문법과 짧은 영어 표현으로 말문을 열고, 영어에 대한 부담을 덜어 드립니다.',
      imageAsset: 'assets/audience-beginner.jpg',
      highlights: [
        '기초 어휘와 짧은 표현으로 말하기 연습',
        '영어에 자신감을 갖고 싶은 분들께 추천',
      ],
      accentColor: Palette.warning,
      price: 249000,
      lecturePrice: 99000,
      defaultSessions: 8,
    ),
    OnlineCourse(
      id: 'basic_grammar_speaking',
      order: 2,
      title: '기초영어',
      subtitle: '영문법 + 원어민 회화',
      description:
          '꼭 필요한 기초 문법과 일상 회화를 함께 익히는 과정입니다. 바로 쓰는 표현으로 말하기 자신감을 키웁니다.',
      imageAsset: 'assets/audience-basic.jpg',
      highlights: [
        '꼭 필요한 기초 영문법을 쉽게 이해',
        '일상생활에서 바로 쓰는 회화 표현 연습',
        '말문이 트이는 기초 실력 완성',
      ],
      accentColor: Palette.secondary,
      price: 269000,
      lecturePrice: 129000,
      defaultSessions: 8,
    ),
    OnlineCourse(
      id: 'intermediate_grammar_speaking',
      order: 3,
      title: '중급영어',
      subtitle: '영문법 + 원어민 회화',
      description:
          '중급 문법을 체계적으로 정리하고, 자연스러운 표현으로 회화의 폭을 넓히는 과정입니다.',
      imageAsset: 'assets/audience-intermediate.jpg',
      highlights: [
        '중급 영문법을 체계적으로 정리',
        '자연스럽고 다양한 표현으로 회화 능력 향상',
        '한 단계 더 업그레이드된 영어 실력',
      ],
      accentColor: Palette.primary,
      price: 299000,
      lecturePrice: 169000,
      defaultSessions: 8,
    ),
    OnlineCourse(
      id: 'business_english',
      order: 4,
      title: '실전 비즈니스 영어',
      subtitle: '실무 중심 비즈니스 커뮤니케이션',
      description:
          '회의, 이메일, 프레젠테이션처럼 업무에서 바로 마주치는 상황에서 쓰는 실전 영어를 익힙니다.',
      imageAsset: 'assets/audience-business.jpg',
      highlights: [
        '비즈니스 상황에 맞는 실전 회화 학습',
        '회의, 프레젠테이션, 이메일 등 실무 중심',
        '글로벌 비즈니스 자신감 향상',
      ],
      accentColor: Palette.accent,
      price: 299000,
      lecturePrice: 169000,
      defaultSessions: 8,
    ),
    OnlineCourse(
      id: 'advanced_premium_speaking',
      order: 5,
      title: '고급영어',
      subtitle: '프리미엄 스피킹',
      description:
          '고급 표현과 뉘앙스까지 다루며, 토론·시사 주제로 유창하고 세련된 말하기를 완성하는 과정입니다.',
      imageAsset: 'assets/audience-advanced.jpg',
      highlights: [
        '고급 표현과 뉘앙스까지 완벽 마스터',
        '토론, 시사, 문화 등 다양한 주제로 심화 학습',
        '유창하고 세련된 영어 구사 능력 완성',
      ],
      accentColor: Palette.danger,
      price: 299000,
      lecturePrice: 169000,
      defaultSessions: 8,
    ),
  ];

  /// 원어민 화상 1:1 회화만 파는 상품. 레벨 과정 [all]에는 넣지 않는다.
  static const speaking = OnlineCourse(
    id: OnlinePlan.speakingCourseId,
    order: 0,
    title: '원어민 화상 1:1 회화',
    subtitle: '실전 1:1 스피킹',
    description:
        '인강 없이 원어민과 1:1로만 말하는 회화 수업입니다. 필요한 횟수만큼 신청합니다.',
    imageAsset: 'assets/native-speaking-class-full.jpg',
    highlights: [
      '나에게만 집중하는 1:1 원어민 회화',
      '4회, 8회, 12회 중에서 횟수를 고릅니다',
      '인강과 퀴즈는 포함되지 않습니다',
    ],
    accentColor: Palette.accent,
    price: OnlinePlan.speakingSessionPrice * 8,
    lecturePrice: 0,
    defaultSessions: 8,
  );

  static const _juniorOrange = Color(0xFFEA7A1A);

  /// 주 2회·주 3회, 1개월·3개월. 금액과 회차는 상품에 고정된다.
  static final List<OnlineCourse> juniorCourses = [
    for (final offer in JuniorOffer.all)
      for (final quarter in [false, true])
        OnlineCourse(
          id: offer.courseId(quarter: quarter),
          order: 6,
          title: '초중등 1:1 화상 영어 수업',
          subtitle: offer.termLabel(quarter: quarter),
          description:
              'Trophy9 영어 원서를 읽고, 문제를 풀고, 원어민 선생님과 1대1 화상으로 이야기를 나눕니다.',
          imageAsset: 'assets/junior-reader-spread.jpg',
          highlights: const [
            '영어 원서를 읽고 문제를 풉니다',
            '원어민 선생님과 1:1 화상으로 이야기합니다',
            '교재가 포함됩니다',
          ],
          accentColor: _juniorOrange,
          price: offer.price(quarter: quarter),
          lecturePrice: 0,
          defaultSessions: offer.sessions(quarter: quarter),
          fixedSpeakingPrice: true,
        ),
  ];

  static final enrolledFreeTalk = OnlineCourse(
    id: EnrolledFreeTalk.courseId,
    order: 7,
    title: EnrolledFreeTalk.title,
    subtitle: EnrolledFreeTalk.subtitle,
    description:
        '재원생만 들을 수 있는 수업입니다. 원서와 문제 없이, 원어민 선생님과 이야기만 합니다.',
    imageAsset: 'assets/plan-card-speaking.jpg',
    highlights: const [
      '재원생만 듣는 원어민 화상 수업',
      '원서와 문제 없이 이야기만 합니다',
      '주 1회, 20분, 4회',
    ],
    accentColor: _juniorOrange,
    price: EnrolledFreeTalk.price,
    lecturePrice: 0,
    defaultSessions: EnrolledFreeTalk.sessions,
    fixedSpeakingPrice: true,
  );

  static OnlineCourse junior(JuniorOffer offer, {required bool quarter}) {
    final id = offer.courseId(quarter: quarter);
    return juniorCourses.firstWhere((course) => course.id == id);
  }

  /// 레벨 과정, 화상만 상품, 주니어, 재원생 프리토킹. 관리자 배정 목록용.
  static List<OnlineCourse> get catalog =>
      [...all, speaking, ...juniorCourses, enrolledFreeTalk];

  bool get isJuniorCourse => id.startsWith('junior_');

  /// 주니어 과정은 당분간 관리자가 직접 배정한다. 결제를 다시 열 때 false로 바꾼다.
  static const bool pauseJuniorPayments = true;
  static const String pausedPaymentMessage =
      '현재 온라인 결제를 준비 중입니다. 수강을 원하시면 관리자에게 문의해 주세요.';

  /// 성인 인강+화상 패키지도 당분간 관리자가 직접 배정한다.
  static const bool pauseAdultBundlePayments = true;

  /// 성인 인강만 듣는 과정도 준비 중이라 결제를 닫아 둔다.
  static const bool pauseAdultLecturePayments = true;

  static bool isPaymentPaused(String courseId, {String? plan}) {
    if (pauseJuniorPayments &&
        (courseId.startsWith('junior_') ||
            courseId == EnrolledFreeTalk.courseId)) {
      return true;
    }
    if (plan == null || !all.any((course) => course.id == courseId)) {
      return false;
    }
    final kind = OnlinePlan.resolve(stored: plan, courseId: courseId);
    if (kind == OnlinePlan.lecture) return pauseAdultLecturePayments;
    return pauseAdultBundlePayments && kind == OnlinePlan.bundle;
  }

  bool get paymentPaused => isPaymentPaused(id);

  /// 관리자 수업 배정 드롭다운 라벨. 주니어는 상품명이 같아 부제로 구분한다.
  String get assignMenuLabel {
    if (isJuniorCourse) return '글리머 주니어 · $subtitle';
    if (id == enrolledFreeTalk.id) return '$title · $subtitle';
    if (id == speaking.id) return title;
    return '$order. $title ($subtitle)';
  }

  bool get isSpeakingProduct => id == speaking.id || fixedSpeakingPrice;

  /// 2번 묶음 설명의 마지막 줄. 1번 인강 설명에는 넣지 않는다.
  static const nativePracticeHighlight =
      '배운 내용을 원어민과 실전 회화로 적용해보기';

  /// 1번은 원어민 회화가 없으므로 부제에서 그 부분만 뺀다.
  String subtitleFor(String plan) {
    if (plan == OnlinePlan.lecture) {
      return subtitle.replaceAll(' + 원어민 회화', '');
    }
    return subtitle;
  }

  /// 상품 제목과 레벨 이름을 잇는다. 예: 단계별 영문법 인강 : 왕초보 영어.
  String nameFor(String plan) {
    if (fixedSpeakingPrice) return '$title · $subtitle';
    if (isSpeakingProduct || plan == OnlinePlan.speaking) return title;
    return '${OnlinePlan.label(plan)} : $title';
  }

  String localizedName(BuildContext context, String plan) {
    if (fixedSpeakingPrice) {
      return '${tr(context, title)} · ${tr(context, subtitle)}';
    }
    if (isSpeakingProduct || plan == OnlinePlan.speaking) {
      return tr(context, title);
    }
    return '${tr(context, OnlinePlan.label(plan))} : ${tr(context, title)}';
  }

  /// 1번과 2번이 같은 과정 설명을 쓰고, 2번만 원어민 실전 회화 줄을 붙인다.
  List<String> highlightsFor(String plan) {
    if (plan == OnlinePlan.bundle) {
      return [...highlights, nativePracticeHighlight];
    }
    return highlights;
  }

  String get priceLabel => OnlinePlan.money(price);

  String get lecturePriceLabel => OnlinePlan.money(lecturePrice);

  /// 인강+화상 패키지 판매가. [sessions]는 Starter~Intensive 회차.
  int packageAmount({int? sessions}) {
    if (fixedSpeakingPrice || isSpeakingProduct) return price;
    final count = sessions ?? defaultSessions;
    return AdultBundlePrices.amount(id, count);
  }

  String packagePriceLabel({int? sessions}) =>
      OnlinePlan.money(packageAmount(sessions: sessions));

  int amountFor(String plan, {int? sessions}) {
    if (fixedSpeakingPrice) return price;
    final kind = OnlinePlan.normalize(plan);
    if (kind == OnlinePlan.lecture) return lecturePrice;
    if (kind == OnlinePlan.speaking) {
      return OnlinePlan.speakingSessionPrice *
          sessionsFor(kind, sessions: sessions);
    }
    return packageAmount(sessions: sessions);
  }

  int sessionsFor(String plan, {int? sessions}) {
    if (fixedSpeakingPrice) return defaultSessions;
    final kind = OnlinePlan.normalize(plan);
    if (kind == OnlinePlan.lecture) return 0;
    if (kind == OnlinePlan.speaking) {
      final count = sessions ?? defaultSessions;
      return count > 0 ? count : defaultSessions;
    }
    final count = sessions ?? defaultSessions;
    return AdultBundlePackage.tryBySessions(count)?.sessions ?? defaultSessions;
  }

  static OnlineCourse? findById(String id) {
    if (id == speaking.id) return speaking;
    if (id == enrolledFreeTalk.id) return enrolledFreeTalk;
    for (final course in juniorCourses) {
      if (course.id == id) return course;
    }
    for (final course in all) {
      if (course.id == id) return course;
    }
    return null;
  }
}
