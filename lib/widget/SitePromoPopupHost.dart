import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gi_english_website/class/SitePromoPopup.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AppRouter.dart';
import 'package:gi_english_website/util/AppRoutes.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/SitePromoPopupService.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';

/// 앱 루트에서 현재 경로를 보고 온라인/학원 메인 배너 팝업을 띄운다.
class SitePromoPopupAppHost extends StatefulWidget {
  final Widget child;

  const SitePromoPopupAppHost({Key? key, required this.child}) : super(key: key);

  @override
  State<SitePromoPopupAppHost> createState() => _SitePromoPopupAppHostState();
}

class _SitePromoPopupAppHostState extends State<SitePromoPopupAppHost> {
  bool _dialogOpen = false;
  String? _shownKey;
  String? _pendingPath;

  @override
  void initState() {
    super.initState();
    AppRouter.router.routerDelegate.addListener(_onRouteChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRouteChanged());
  }

  @override
  void dispose() {
    AppRouter.router.routerDelegate.removeListener(_onRouteChanged);
    super.dispose();
  }

  void _onRouteChanged() {
    final path = AppRouter.router.state.uri.path;
    _pendingPath = path;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pendingPath != path) return;
      _maybeShowForPath(path);
    });
  }

  SitePromoPopupTarget? _targetForPath(String path) {
    if (path == AppRoutes.academy) {
      return SitePromoPopupTarget.academy;
    }
    if (path == AppRoutes.home || path.isEmpty || path == '/') {
      return SitePromoPopupTarget.online;
    }
    return null;
  }

  Future<void> _maybeShowForPath(String path) async {
    final target = _targetForPath(path);
    if (target == null || _dialogOpen) return;

    SitePromoPopup? popup;
    for (var i = 0; i < 3; i++) {
      try {
        popup = await SitePromoPopupService.load(target);
        break;
      } catch (_) {
        await Future<void>.delayed(Duration(milliseconds: 120 * (i + 1)));
      }
    }
    if (!mounted || popup == null) return;
    if (!await SitePromoPopupService.shouldShow(popup)) return;

    final key = '${target.docId}:${popup.versionKey}';
    if (_shownKey == key) return;

    // 라우트가 바뀌었으면 취소
    if (_targetForPath(AppRouter.router.state.uri.path) != target) return;
    if (_dialogOpen) return;

    BuildContext? navContext;
    for (var i = 0; i < 25; i++) {
      navContext = AppRouter.navigatorKey.currentContext;
      if (navContext != null && navContext.mounted) break;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    navContext ??= context;
    if (!navContext.mounted) return;

    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: navContext,
        useRootNavigator: true,
        barrierDismissible: true,
        builder: (_) => SitePromoPopupDialog(popup: popup!),
      );
      _shownKey = key;
    } catch (_) {
      // 다음 진입에서 다시 시도
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class SitePromoPopupDialog extends StatefulWidget {
  final SitePromoPopup popup;

  /// 관리자 미리보기면 숨김 체크를 브라우저에 남기지 않는다.
  final bool persistDismiss;

  /// 미리보기용 로컬 이미지. 있으면 Firestore 대신 이걸 쓴다.
  final Uint8List? previewBytes;

  const SitePromoPopupDialog({
    Key? key,
    required this.popup,
    this.persistDismiss = true,
    this.previewBytes,
  }) : super(key: key);

  @override
  State<SitePromoPopupDialog> createState() => _SitePromoPopupDialogState();
}

class _SitePromoPopupDialogState extends State<SitePromoPopupDialog> {
  /// 체크·닫기 줄. 작게 잡아 이미지에 세로 공간을 더 준다.
  static const double _footerEstimate = 92;
  static const double _maxDialogWidth = 720;

  bool _neverAgain = false;
  bool _notToday = false;
  Uint8List? _bytes;
  double? _aspect; // width / height
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    final local = widget.previewBytes;
    final bytes = local ??
        SitePromoPopupService.cachedImage(widget.popup.imageRef) ??
        await SitePromoPopupService.loadImageBytes(widget.popup.imageRef);
    double? aspect;
    if (bytes != null && bytes.isNotEmpty) {
      aspect = await _decodeAspect(bytes);
    }
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _aspect = aspect;
      _loading = false;
    });
  }

  Future<double?> _decodeAspect(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width.toDouble();
      final h = frame.image.height.toDouble();
      frame.image.dispose();
      if (w <= 0 || h <= 0) return null;
      return w / h;
    } catch (_) {
      return null;
    }
  }

  Future<void> _close() async {
    if (widget.persistDismiss) {
      if (_neverAgain) {
        await SitePromoPopupService.dismissForever(widget.popup);
      } else if (_notToday) {
        await SitePromoPopupService.dismissToday(widget.popup);
      }
    }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _openLink() async {
    final url = widget.popup.linkUrl.trim();
    if (url.isEmpty) return;
    await UrlUtil.open(url);
  }

  /// 화면 안에 들어가게만 줄이고, 창 너비는 이미지 너비에 맞춘다.
  Size _imageBox(Size screen) {
    final maxW = math.min(_maxDialogWidth, screen.width - 24);
    final maxH = screen.height - 32 - _footerEstimate;
    final aspect = _aspect ?? (3 / 4);
    // 세로형 포스터는 높이를 먼저 채운 뒤 너비를 맞춘다.
    var height = maxH;
    var width = height * aspect;
    if (width > maxW) {
      width = maxW;
      height = width / aspect;
    }
    return Size(width, height);
  }

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _neverAgain = !_neverAgain;
                      if (_neverAgain) _notToday = false;
                    });
                  },
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: Checkbox(
                          value: _neverAgain,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) {
                            setState(() {
                              _neverAgain = v ?? false;
                              if (_neverAgain) _notToday = false;
                            });
                          },
                        ),
                      ),
                      Expanded(
                        child: Text(
                          tr(context, '더이상 보지 않기'),
                          style: const TextStyle(
                            fontFamily: 'NotoSansKR',
                            fontSize: 11,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _notToday = !_notToday;
                      if (_notToday) _neverAgain = false;
                    });
                  },
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: Checkbox(
                          value: _notToday,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) {
                            setState(() {
                              _notToday = v ?? false;
                              if (_notToday) _neverAgain = false;
                            });
                          },
                        ),
                      ),
                      Expanded(
                        child: Text(
                          tr(context, '오늘은 더이상 보지 않기'),
                          style: const TextStyle(
                            fontFamily: 'NotoSansKR',
                            fontSize: 11,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _close,
              style: TextButton.styleFrom(
                foregroundColor: Palette.navy,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                tr(context, '닫기'),
                style: const TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final imageSize = _loading || _bytes == null
        ? Size(math.min(320.0, screen.width - 24), 200)
        : _imageBox(screen);

    // 창 너비 = 이미지 너비. 가로 흰 여백이 생기지 않게 한다.
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: imageSize.width,
        child: Material(
          color: Palette.white,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_loading)
                SizedBox(
                  width: imageSize.width,
                  height: 200,
                  child: const Center(child: CircularProgressIndicator()),
                )
              else if (_bytes == null || _bytes!.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 32,
                    horizontal: 12,
                  ),
                  child: Text(
                    tr(context, '이미지를 불러오지 못했습니다.'),
                    style: const TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                )
              else
                Stack(
                  children: [
                    GestureDetector(
                      onTap: widget.popup.hasLink ? _openLink : null,
                      child: Image.memory(
                        _bytes!,
                        width: imageSize.width,
                        height: imageSize.height,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.45),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _close,
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Icons.close,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }
}
