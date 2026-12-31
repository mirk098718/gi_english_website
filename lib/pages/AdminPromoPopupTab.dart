import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gi_english_website/class/SitePromoPopup.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/SitePromoPopupService.dart';
import 'package:gi_english_website/widget/SitePromoPopupHost.dart';

/// 메인 관리자용 사이트 배너 팝업 꾸미기.
class AdminPromoPopupTab extends StatefulWidget {
  const AdminPromoPopupTab({Key? key}) : super(key: key);

  @override
  State<AdminPromoPopupTab> createState() => _AdminPromoPopupTabState();
}

class _AdminPromoPopupTabState extends State<AdminPromoPopupTab> {
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
      children: [
        Text(
          tr(context, '팝업창 꾸미기'),
          style: const TextStyle(
            fontFamily: 'Jalnan',
            fontSize: 20,
            color: Palette.navy,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          tr(context, '글리머 화상영어 메인(/)과 학원 홈(/academy)은 각각 따로 저장해야 합니다. 이미지를 저장하면 해당 메인에 팝업이 뜹니다.'),
          style: TextStyle(
            fontFamily: 'NotoSansKR',
            fontSize: 13,
            color: Palette.grey600,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 20),
        for (final target in SitePromoPopupTarget.values) ...[
          _PromoEditorCard(target: target),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

class _PromoEditorCard extends StatefulWidget {
  final SitePromoPopupTarget target;

  const _PromoEditorCard({required this.target});

  @override
  State<_PromoEditorCard> createState() => _PromoEditorCardState();
}

class _PromoEditorCardState extends State<_PromoEditorCard> {
  final _linkController = TextEditingController();
  SitePromoPopup _popup = SitePromoPopup.empty(SitePromoPopupTarget.online);
  Uint8List? _previewBytes;
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _popup = SitePromoPopup.empty(widget.target);
    _reload();
  }

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _status = null;
    });
    try {
      final popup = await SitePromoPopupService.load(widget.target);
      Uint8List? bytes;
      if (popup.hasImage) {
        bytes = await SitePromoPopupService.loadImageBytes(popup.imageRef);
      }
      if (!mounted) return;
      // 이미지만 있고 표시가 꺼진 채 저장된 경우, 스위치만 켜 두고 저장을 유도한다.
      final needsEnable = popup.hasImage && !popup.enabled;
      setState(() {
        _popup = needsEnable ? popup.copyWith(enabled: true) : popup;
        _linkController.text = popup.linkUrl;
        _previewBytes = bytes;
        _loading = false;
        _status = needsEnable
            ? tr(context, '표시가 꺼져 있어 메인에 안 뜨고 있었습니다. 저장을 누르면 메인에 뜹니다.')
            : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = e.toString();
      });
    }
  }

  Future<void> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp'],
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.single.bytes == null) return;
    setState(() {
      _uploading = true;
      _status = tr(context, '이미지 올리는 중…');
    });
    try {
      final oldRef = _popup.imageRef;
      final ref = await SitePromoPopupService.uploadImage(
        bytes: result.files.single.bytes!,
        fileName: result.files.single.name,
      );
      final bytes = await SitePromoPopupService.loadImageBytes(ref);
      if (oldRef.isNotEmpty && oldRef != ref) {
        await SitePromoPopupService.deleteImage(oldRef);
      }
      if (!mounted) return;
      setState(() {
        _popup = _popup.copyWith(imageRef: ref, enabled: true);
        _previewBytes = bytes;
        _uploading = false;
        _status = tr(context, '이미지를 올렸습니다. 저장을 눌러 반영하세요.');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _status = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _clearImage() async {
    final oldRef = _popup.imageRef;
    setState(() {
      _popup = _popup.copyWith(imageRef: '', enabled: false);
      _previewBytes = null;
      _status = tr(context, '이미지를 지웠습니다. 저장을 눌러 반영하세요.');
    });
    if (oldRef.isNotEmpty) {
      await SitePromoPopupService.deleteImage(oldRef);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _status = null;
    });
    try {
      final hasImage = _popup.hasImage;
      // 이미지가 있으면 저장과 함께 표시를 켠다. 끄려면 이미지를 지운 뒤 저장.
      final payload = _popup.copyWith(
        linkUrl: _linkController.text.trim(),
        enabled: hasImage,
      );
      await SitePromoPopupService.save(payload);
      final saved = await SitePromoPopupService.load(widget.target);
      if (!mounted) return;
      setState(() {
        _popup = saved;
        _linkController.text = saved.linkUrl;
        _saving = false;
        _status = saved.enabled
            ? tr(context, '저장했습니다. 해당 메인에 팝업이 뜹니다.')
            : tr(context, '저장했습니다. 표시 스위치가 꺼져 있어 메인에는 안 뜹니다.');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _status = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _preview() {
    if (!_popup.hasImage) {
      setState(() => _status = tr(context, '미리볼 이미지가 없습니다.'));
      return;
    }
    final draft = _popup.copyWith(
      linkUrl: _linkController.text.trim(),
      enabled: true,
    );
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => SitePromoPopupDialog(
        popup: draft,
        persistDismiss: false,
        previewBytes: _previewBytes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.white,
      elevation: 1,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _loading
            ? const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(context, widget.target.labelKo),
                          style: const TextStyle(
                            fontFamily: 'NotoSansKR',
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        tr(context, '표시'),
                        style: const TextStyle(fontFamily: 'NotoSansKR'),
                      ),
                      Switch(
                        value: _popup.enabled && _popup.hasImage,
                        onChanged: _popup.hasImage
                            ? (v) => setState(
                                  () => _popup = _popup.copyWith(enabled: v),
                                )
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_previewBytes != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: Image.memory(
                          _previewBytes!,
                          fit: BoxFit.contain,
                        ),
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      height: 140,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Palette.grey100,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Palette.grey300),
                      ),
                      child: Text(
                        tr(context, '아직 올린 이미지가 없습니다.'),
                        style: TextStyle(
                          fontFamily: 'NotoSansKR',
                          color: Palette.grey600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _uploading ? null : _pickImage,
                        icon: _uploading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.upload),
                        label: Text(tr(context, '이미지 올리기')),
                      ),
                      if (_popup.hasImage)
                        OutlinedButton.icon(
                          onPressed: _uploading ? null : _clearImage,
                          icon: const Icon(Icons.delete_outline),
                          label: Text(tr(context, '이미지 지우기')),
                        ),
                      OutlinedButton.icon(
                        onPressed: _preview,
                        icon: const Icon(Icons.visibility_outlined),
                        label: Text(tr(context, '미리보기')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _linkController,
                    decoration: InputDecoration(
                      labelText: tr(context, '클릭 시 이동 링크 (선택)'),
                      hintText: 'https://… 또는 /courses',
                      border: const OutlineInputBorder(),
                    ),
                    style: const TextStyle(fontFamily: 'NotoSansKR'),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _saving || _uploading ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: Palette.navy,
                        foregroundColor: Palette.white,
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(tr(context, '저장')),
                    ),
                  ),
                  if (_status != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _status!,
                      style: TextStyle(
                        fontFamily: 'NotoSansKR',
                        fontSize: 13,
                        color: Palette.grey700,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
