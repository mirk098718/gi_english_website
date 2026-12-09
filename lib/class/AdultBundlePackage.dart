import 'package:gi_english_website/class/OnlinePlan.dart';

/// 성인 인강+화상 패키지 티어.
/// 인강 소장 편수와 화상 회차가 같다.
class AdultBundlePackage {
  final String id;
  final String name;
  final int sessions;

  const AdultBundlePackage({
    required this.id,
    required this.name,
    required this.sessions,
  });

  static const starter = AdultBundlePackage(
    id: 'starter',
    name: 'Starter',
    sessions: 4,
  );
  static const basic = AdultBundlePackage(
    id: 'basic',
    name: 'Basic',
    sessions: 8,
  );
  static const standard = AdultBundlePackage(
    id: 'standard',
    name: 'Standard',
    sessions: 12,
  );
  static const premium = AdultBundlePackage(
    id: 'premium',
    name: 'Premium',
    sessions: 16,
  );
  static const intensive = AdultBundlePackage(
    id: 'intensive',
    name: 'Intensive',
    sessions: 25,
  );

  static const all = [starter, basic, standard, premium, intensive];

  static const sessionChoices = [4, 8, 12, 16, 25];

  /// 기본 안내·선택값은 Basic(8회).
  static const defaultPackage = basic;

  String get lectureLabel => '$sessions강';

  String get speakingLabel => '$sessions회';

  String summaryLabel() => '$name · 인강 $lectureLabel · 화상 $speakingLabel';

  static AdultBundlePackage bySessions(int sessions) {
    for (final pack in all) {
      if (pack.sessions == sessions) return pack;
    }
    return defaultPackage;
  }

  static AdultBundlePackage? tryBySessions(int sessions) {
    for (final pack in all) {
      if (pack.sessions == sessions) return pack;
    }
    return null;
  }

  /// 동일 과정 상위 패키지 업그레이드 차액. 기존 결제액을 인정하고 차액만 받는다.
  static int upgradeDelta({
    required String courseId,
    required AdultBundlePackage from,
    required AdultBundlePackage to,
  }) {
    if (to.sessions <= from.sessions) return 0;
    final prices = AdultBundlePrices.forCourse(courseId);
    final fromPrice = prices[from.sessions];
    final toPrice = prices[to.sessions];
    if (fromPrice == null || toPrice == null) return 0;
    final delta = toPrice - fromPrice;
    return delta > 0 ? delta : 0;
  }

  /// 현재 패키지보다 상위 전부. 바로 다음 단계가 맨 앞(추천).
  static List<AdultBundleUpgradeOption> upgradesFor({
    required String courseId,
    required AdultBundlePackage from,
  }) {
    final options = <AdultBundleUpgradeOption>[];
    for (final pack in all) {
      if (pack.sessions <= from.sessions) continue;
      final amount = upgradeDelta(courseId: courseId, from: from, to: pack);
      if (amount <= 0) continue;
      options.add(
        AdultBundleUpgradeOption(
          from: from,
          to: pack,
          amount: amount,
          recommended: options.isEmpty,
        ),
      );
    }
    return options;
  }
}

/// 성인 인강+화상 패키지 업그레이드 한 줄.
class AdultBundleUpgradeOption {
  final AdultBundlePackage from;
  final AdultBundlePackage to;
  final int amount;
  final bool recommended;

  const AdultBundleUpgradeOption({
    required this.from,
    required this.to,
    required this.amount,
    this.recommended = false,
  });

  int get addedSessions => to.sessions - from.sessions;

  String get amountLabel => OnlinePlan.money(amount);
}

/// 과정별 패키지 판매가. 엑셀「성인 패키지 상세」조정안.
class AdultBundlePrices {
  static const beginner = {
    4: 169000,
    8: 249000,
    12: 329000,
    16: 399000,
    25: 559000,
  };

  static const basic = {
    4: 189000,
    8: 269000,
    12: 349000,
    16: 429000,
    25: 589000,
  };

  static const intermediate = {
    4: 219000,
    8: 299000,
    12: 379000,
    16: 459000,
    25: 619000,
  };

  static const business = intermediate;
  static const advanced = intermediate;

  static const byCourseId = {
    'beginner_phonics': beginner,
    'basic_grammar_speaking': basic,
    'intermediate_grammar_speaking': intermediate,
    'business_english': business,
    'advanced_premium_speaking': advanced,
  };

  static Map<int, int> forCourse(String courseId) =>
      byCourseId[courseId] ?? const {};

  static int amount(String courseId, int sessions) {
    final price = forCourse(courseId)[sessions];
    if (price != null) return price;
    return forCourse(courseId)[AdultBundlePackage.defaultPackage.sessions] ?? 0;
  }

  /// 안내 카드용 최저 패키지 판매가.
  static int get lowest => beginner[4]!;

  static String lowestLabel() => OnlinePlan.money(lowest);
}
