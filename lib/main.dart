import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:gi_english_website/firebase_options.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AppRouter.dart';
import 'package:gi_english_website/util/NoticeService.dart';
import 'package:gi_english_website/util/QuizResultBridge.dart';
import 'package:gi_english_website/util/SiteAlertCenter.dart';
import 'package:gi_english_website/widget/SitePromoPopupHost.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Firestore 설정 초기화
  NoticeService.initializeFirestore();

  // 달력 등 로케일(요일/월 이름) 사용을 위한 초기화
  await initializeDateFormatting('ko_KR', null);
  await initializeDateFormatting('en_US', null);
  await AppLanguage.instance.load();
  SiteAlertCenter.instance.start();
  startQuizResultBridge();

  runApp(LangScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => SiteAlertCenter.instance.unlockAudio(),
      child: MaterialApp.router(
        scrollBehavior: MyCustomScrollBehavior(),
        title: 'Gleam',
        theme: ThemeData(
          primarySwatch: Colors.blue,
        ),
        routerConfig: AppRouter.router,
        builder: (context, child) {
          return SitePromoPopupAppHost(
            child: child ?? const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class MyCustomScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.mouse,
        PointerDeviceKind.touch,
      };
}
