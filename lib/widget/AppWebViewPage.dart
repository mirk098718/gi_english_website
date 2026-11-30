import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 앱에서 HTML·퀴즈·유튜브 플레이어를 외부 브라우저 대신 안에서 연다.
class AppWebViewPage extends StatefulWidget {
  final String url;
  final String title;

  const AppWebViewPage({
    Key? key,
    required this.url,
    this.title = '',
  }) : super(key: key);

  /// 모바일에서는 화면 안 WebView, 웹에서는 새 탭.
  /// Jitsi·결제·네이버지도는 기기 브라우저로 연다.
  static Future<void> open(
    BuildContext context,
    String url, {
    String title = '',
  }) async {
    final normalized = UrlUtil.normalizeVideoUrl(url);
    if (normalized.isEmpty) return;
    if (kIsWeb || UrlUtil.prefersExternalBrowser(normalized)) {
      await UrlUtil.open(normalized);
      return;
    }
    final uri = UrlUtil.resolveLaunchUri(normalized);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppWebViewPage(
          url: uri.toString(),
          title: title,
        ),
      ),
    );
  }

  @override
  State<AppWebViewPage> createState() => _AppWebViewPageState();
}

class _AppWebViewPageState extends State<AppWebViewPage> {
  late final WebViewController _controller;
  var _loading = true;
  var _progressiveTitle = '';

  @override
  void initState() {
    super.initState();
    final uri = UrlUtil.resolveLaunchUri(widget.url);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Palette.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (url) async {
            final title = await _controller.getTitle();
            if (!mounted) return;
            setState(() {
              _loading = false;
              if ((title ?? '').trim().isNotEmpty) {
                _progressiveTitle = title!.trim();
              }
            });
          },
          onWebResourceError: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadRequest(uri);
  }

  @override
  Widget build(BuildContext context) {
    final heading = widget.title.trim().isNotEmpty
        ? widget.title.trim()
        : (_progressiveTitle.isNotEmpty
            ? _progressiveTitle
            : tr(context, '열기'));
    return Scaffold(
      backgroundColor: Palette.white,
      appBar: AppBar(
        backgroundColor: Palette.navy,
        foregroundColor: Palette.white,
        title: Text(
          heading,
          style: TextStyle(fontFamily: 'NotoSansKR', fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: tr(context, '브라우저에서 열기'),
            onPressed: () => UrlUtil.open(widget.url),
            icon: Icon(Icons.open_in_browser),
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }
}
