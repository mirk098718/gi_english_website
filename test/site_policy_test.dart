import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gi_english_website/class/BusinessInfo.dart';
import 'package:gi_english_website/pages/SitePolicyPage.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/MyWidget.dart';
import 'package:gi_english_website/widget/SiteFooter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLanguage.instance.code = 'ko';
  });

  Future<void> pump(WidgetTester tester, Widget child) {
    return tester.pumpWidget(
      LangScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
  }

  test('학원 경로는 어학원 사업자를, 온라인 경로는 글림교육을 쓴다', () {
    expect(BusinessInfo.forPath('/').registrationNumber, '233-08-03258');
    expect(BusinessInfo.forPath('/courses').name, '글림교육');
    expect(BusinessInfo.forPath('/academy').registrationNumber, '758-92-01933');
    expect(BusinessInfo.forPath('/teachers').name, '글림아일랜드 어학원');
    expect(BusinessInfo.forPath('/notices/abc').name, '글림아일랜드 어학원');
  });

  testWidgets('PC 하단에 사업자등록번호와 약관 링크가 있다', (tester) async {
    await pump(tester, MyWidget.footer());

    expect(find.textContaining(BusinessInfo.online.registrationNumber), findsOneWidget);
    expect(find.textContaining(BusinessInfo.online.name), findsWidgets);
    expect(find.textContaining(BusinessInfo.online.representative), findsOneWidget);
    expect(find.textContaining(BusinessInfo.online.phone), findsOneWidget);
    expect(find.textContaining(BusinessInfo.academy.registrationNumber), findsNothing);
    expect(find.text('이용약관'), findsOneWidget);
    expect(find.text('개인정보처리방침'), findsOneWidget);
    expect(find.text('취소·환불 규정'), findsOneWidget);
  });

  testWidgets('모바일 하단에 사업자등록번호와 약관 링크가 있다', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pump(tester, MyWidget.mobileSchoolFooter());

    expect(find.textContaining(BusinessInfo.online.registrationNumber), findsOneWidget);
    expect(find.textContaining(BusinessInfo.online.address), findsOneWidget);
    expect(find.text('이용약관'), findsOneWidget);
    expect(find.text('개인정보처리방침'), findsOneWidget);
    expect(find.text('취소·환불 규정'), findsOneWidget);

    final footer = tester.getSize(find.byType(SiteFooter));
    expect(footer.height, greaterThan(70));
  });

  testWidgets('환불 규정에 전액 환불, 남은 회차, 인강 수강 기간이 있다', (tester) async {
    await pump(tester, const SitePolicyBody(kind: SitePolicyKind.refund));

    expect(find.text('취소·환불 규정'), findsWidgets);
    expect(find.textContaining('전액'), findsWidgets);
    expect(find.textContaining('남은 회차'), findsWidgets);
    expect(find.textContaining('24주'), findsWidgets);
    expect(find.textContaining('16주'), findsWidgets);
    expect(find.textContaining(BusinessInfo.online.registrationNumber), findsWidgets);
  });
}
