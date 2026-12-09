import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gi_english_website/class/AdultBundlePackage.dart';
import 'package:gi_english_website/class/OnlineCourse.dart';
import 'package:gi_english_website/class/OnlinePlan.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';

void main() {
  test('패키지 판매가는 인강과 화상을 따로 사는 것보다 싸다', () {
    for (final course in OnlineCourse.all) {
      for (final pack in AdultBundlePackage.all) {
        final separate = course.lecturePrice +
            OnlinePlan.speakingSessionPrice * pack.sessions;
        final package = course.packageAmount(sessions: pack.sessions);
        expect(separate, greaterThan(package));
      }
      expect(course.lecturePrice, greaterThan(0));
      expect(
        course.amountFor(OnlinePlan.lecture),
        course.lecturePrice,
      );
      expect(course.sessionsFor(OnlinePlan.lecture), 0);
      expect(
        course.amountFor(OnlinePlan.bundle),
        course.price,
      );
      expect(
        course.amountFor(OnlinePlan.bundle, sessions: 4),
        course.packageAmount(sessions: 4),
      );
    }
  });

  test('화상만은 고른 횟수만큼 1회 금액으로 계산한다', () {
    final course = OnlineCourse.speaking;
    expect(course.isSpeakingProduct, isTrue);
    expect(OnlineCourse.findById(course.id), same(course));
    expect(OnlineCourse.all.contains(course), isFalse);
    expect(OnlinePlan.speakingSessionPrice, 20000);
    for (final count in OnlinePlan.speakingSessionChoices) {
      expect(
        course.amountFor(OnlinePlan.speaking, sessions: count),
        OnlinePlan.speakingSessionPrice * count,
      );
      expect(
        course.sessionsFor(OnlinePlan.speaking, sessions: count),
        count,
      );
    }
  });

  test('성인 패키지 티어는 인강 편수와 화상 회차가 같다', () {
    expect(AdultBundlePrices.lowest, 169000);
    expect(AdultBundlePrices.amount('beginner_phonics', 8), 249000);
    expect(AdultBundlePrices.amount('basic_grammar_speaking', 25), 589000);
    expect(AdultBundlePrices.amount('advanced_premium_speaking', 4), 219000);
    expect(
      AdultBundlePackage.upgradeDelta(
        courseId: 'beginner_phonics',
        from: AdultBundlePackage.starter,
        to: AdultBundlePackage.basic,
      ),
      80000,
    );
    final upgrades = AdultBundlePackage.upgradesFor(
      courseId: 'beginner_phonics',
      from: AdultBundlePackage.basic,
    );
    expect(upgrades.map((o) => o.to.id).toList(), [
      'standard',
      'premium',
      'intensive',
    ]);
    expect(upgrades.first.recommended, isTrue);
    expect(upgrades.first.amount, 80000);
    expect(upgrades.last.to, AdultBundlePackage.intensive);
    expect(upgrades.last.recommended, isFalse);
  });

  test('패키지 업그레이드는 목표 회차로 올리고 차액만 누적한다', () {
    final fields = EnrollmentService.upgradeEnrollmentFields(
      previous: {
        'courseId': 'beginner_phonics',
        'completedSessions': 3,
        'totalSessions': 8,
        'paidAmount': 249000,
        'expiresAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
      },
      targetSessions: 12,
      amount: 80000,
      now: DateTime(2026, 11, 11),
    );
    expect(fields['plan'], OnlinePlan.bundle);
    expect(fields['totalSessions'], 12);
    expect(fields['completedSessions'], 3);
    expect(fields['remainingSessions'], 9);
    expect(fields['paidAmount'], 329000);
    expect(fields['paymentNote'], '패키지 업그레이드 차액');
  });

  test('예전 수강은 묶음으로 보고 화상 전용 과정은 화상만으로 본다', () {
    expect(OnlinePlan.normalize(null), OnlinePlan.bundle);
    expect(OnlinePlan.normalize(''), OnlinePlan.bundle);
    expect(
      OnlinePlan.resolve(courseId: OnlinePlan.speakingCourseId),
      OnlinePlan.speaking,
    );
    expect(OnlinePlan.includesLessons(OnlinePlan.lecture), isTrue);
    expect(OnlinePlan.includesSpeaking(OnlinePlan.lecture), isFalse);
    expect(OnlinePlan.includesLessons(OnlinePlan.speaking), isFalse);
    expect(OnlinePlan.includesSpeaking(OnlinePlan.speaking), isTrue);
  });

  test('인강만은 24주가 열리고 연장해도 화상 횟수는 늘지 않는다', () {
    final start = DateTime(2026, 11, 11);
    expect(
      EnrollmentService.expiresAtForPlan(start, OnlinePlan.lecture, 0),
      DateTime(2026, 11, 11).add(const Duration(days: 24 * 7)),
    );
    final fields = EnrollmentService.extensionEnrollmentFields(
      previous: {
        'courseId': 'basic_grammar_speaking',
        'completedSessions': 0,
        'totalSessions': 0,
        'paidAmount': 129000,
        'expiresAt': Timestamp.fromDate(DateTime(2026, 11, 1)),
      },
      addedSessions: 0,
      amount: 129000,
      plan: OnlinePlan.lecture,
      now: DateTime(2026, 11, 11),
    );
    expect(fields['plan'], OnlinePlan.lecture);
    expect(fields['totalSessions'], 0);
    expect(
      (fields['expiresAt'] as Timestamp).toDate(),
      DateTime(2026, 11, 11).add(const Duration(days: 24 * 7)),
    );
  });

  test('인강만 수강은 회차를 잠그지 않는다', () {
    final enrollment = EnrollmentRecord(
      id: 'e1',
      userId: 'u1',
      email: 'a@b.com',
      memberName: '학생',
      courseId: 'basic_grammar_speaking',
      isActive: true,
      totalSessions: 0,
      completedSessions: 0,
      remainingSessions: 0,
      plan: OnlinePlan.lecture,
    );
    expect(enrollment.includesLessons, isTrue);
    expect(enrollment.includesSpeaking, isFalse);
    expect(EnrollmentService.isSessionUnlocked(enrollment, 1), isTrue);
    expect(EnrollmentService.isSessionUnlocked(enrollment, 25), isTrue);
  });
}
