import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class MenuUtil {
  /// 상단/사이드 메뉴처럼 히스토리에 남기며 URL을 바꾼다.
  static void go(BuildContext context, String location) {
    GoRouter.of(context).go(location);
  }

  /// 상세 화면처럼 스택에 쌓고 URL을 바꾼다. 브라우저 뒤로가기로 pop.
  static Future<T?> push<T extends Object?>(
    BuildContext context,
    String location,
  ) {
    return GoRouter.of(context).push<T>(location);
  }

  /// 관리자 내부 등 URL이 필요 없는 임시 화면용.
  static Future<T?> pushWidget<T extends Object?>(
    BuildContext context,
    Widget page,
  ) {
    return Navigator.of(context).push<T>(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  static void pop(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
      return;
    }
    Navigator.of(context).maybePop();
  }
}
