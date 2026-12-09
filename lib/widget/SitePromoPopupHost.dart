import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gi_english_website/class/SitePromoPopup.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/SitePromoPopupService.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';

/// 메인 화면에 활성 배너 팝업을 한 번 띄운다.
class SitePromoPopupHost extends StatefulWidget {
  final SitePromoPopupTarget target;
  final Widget child;

  const SitePromoPopupHost({
    Key? key,
    required this.target,
    required this.child,
  }) : super(key: key);

  @override
  State<SitePromoPopupHost> createState() => _SitePromoPopupHostState();
}

class _SitePromoPopupHostState extends State<SitePromoPopupHost> {
  bool _started = false;
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  @override
  void didUpdateWidget(covariant SitePromoPopupHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _started = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
    }
  }

  Future<void> _maybeShow() async {
    if (!mounted || _started || _dialogOpen) return;
    _started = true;
    SitePromoPopup popup;
    try {
      popup = await SitePromoPopupService.load(widget.target);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!await SitePromoPopupService.shouldShow(popup)) return;
    if (!mounted || _dialogOpen) return;

    // 라우트 전환 직후 Overlay가 아직 없을 수 있어 한 프레임 더 기다린다.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (!mounted || _dialogOpen) return;

    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      builder: (_) => SitePromoPopupDialog(popup: popup),
    );
    _dialogOpen = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class SitePromoPopupDialog extends StatefulWidget {
  final SitePromoPopup popup;

  /// 관리자 미리보기면 숨김 체크를 브라우저에 남기지 않는다.
  final bool persistDismiss;

  const SitePromoPopupDialog({
    Key? key,
    required this.popup,
    this.persistDismiss = true,
  }) : super(key: key);

  @override
  State<SitePromoPopupDialog> createState() => _SitePromoPopupDialogState();
}

class _SitePromoPopupDialogState extends State<SitePromoPopupDialog> {
  bool _neverAgain = false;
  bool _notToday = false;
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    final cached = SitePromoPopupService.cachedImage(widget.popup.imageRef);
    if (cached != null) {
      setState(() {
        _bytes = cached;
        _loading = false;
      });
      return;
    }
    final bytes =
        await SitePromoPopupService.loadImageBytes(widget.popup.imageRef);
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _loading = false;
    });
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

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxW = size.width.clamp(280.0, 560.0);
    final maxImageH = size.height * 0.72;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: Material(
          color: Palette.white,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_loading)
                SizedBox(
                  height: 220,
                  child: const Center(child: CircularProgressIndicator()),
                )
              else if (_bytes == null || _bytes!.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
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
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: maxImageH,
                          minWidth: double.infinity,
                        ),
                        child: Image.memory(
                          _bytes!,
                          width: double.infinity,
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topCenter,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.45),
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: tr(context, '닫기'),
                          onPressed: _close,
                          icon: const Icon(Icons.close, color: Colors.white),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ],
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Column(
                  children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _neverAgain,
                      onChanged: (v) {
                        setState(() {
                          _neverAgain = v ?? false;
                          if (_neverAgain) _notToday = false;
                        });
                      },
                      title: Text(
                        tr(context, '더이상 보지 않기'),
                        style: const TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 14,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _notToday,
                      onChanged: _neverAgain
                          ? null
                          : (v) => setState(() => _notToday = v ?? false),
                      title: Text(
                        tr(context, '오늘은 더이상 보지 않기'),
                        style: const TextStyle(
                          fontFamily: 'NotoSansKR',
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _close,
                        style: FilledButton.styleFrom(
                          backgroundColor: Palette.navy,
                          foregroundColor: Palette.white,
                        ),
                        child: Text(
                          tr(context, '닫기'),
                          style: const TextStyle(fontFamily: 'NotoSansKR'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
