import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/GoogleMeet.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';

/// 강사 프로필에서 고정 Google Meet 화상수업 링크를 입력하는 칸.
/// 제목과 안내는 입력칸 밖에 두어 입력한 주소가 항상 보이게 한다.
class GoogleMeetField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final String savedUrl;

  const GoogleMeetField({
    Key? key,
    required this.controller,
    this.enabled = true,
    this.savedUrl = '',
  }) : super(key: key);

  Future<void> _paste(BuildContext context) async {
    String text = '';
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text?.trim() ?? '';
    } catch (_) {}
    if (!context.mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(context, '클립보드를 읽지 못했습니다. 입력칸을 누른 뒤 Ctrl+V 또는 Cmd+V로 붙여넣어 주세요.'),
            style: const TextStyle(fontFamily: 'NotoSansKR'),
          ),
          backgroundColor: Palette.danger,
        ),
      );
      return;
    }
    controller.text = GoogleMeet.normalize(text) ?? text;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final link = GoogleMeet.normalize(value.text);
        final String status;
        final Color statusColor;
        if (link == null) {
          status = tr(context, GoogleMeet.invalidMessage);
          statusColor = Palette.danger;
        } else if (link != savedUrl) {
          status = link.isEmpty
              ? tr(context, '저장을 누르면 등록된 링크가 삭제됩니다.')
              : tr(context, '저장을 누르면 이 링크가 등록됩니다.');
          statusColor = Palette.secondaryDark;
        } else if (link.isEmpty) {
          status = tr(context, '아직 등록된 링크가 없습니다.');
          statusColor = Palette.danger;
        } else {
          status = tr(context, '저장된 링크입니다.');
          statusColor = Palette.success;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(context, 'Google Meet 화상수업 링크'),
              style: const TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: controller,
              enabled: enabled,
              keyboardType: TextInputType.text,
              minLines: 1,
              maxLines: 3,
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 14,
                color: Palette.black,
              ),
              decoration: InputDecoration(
                hintText: tr(context, '여기에 Google Meet 링크를 붙여넣으세요'),
                prefixIcon: const Icon(Icons.videocam_outlined),
                border: const OutlineInputBorder(),
                error: link == null ? const SizedBox.shrink() : null,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  link != null && link.isNotEmpty && link == savedUrl
                      ? Icons.check_circle
                      : Icons.info_outline,
                  size: 16,
                  color: statusColor,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    status,
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                context,
                '강사 Google 계정으로 만든 Meet 링크를 넣어 주세요. 강사와 수강생이 이 링크로 수업에 입장합니다.',
              ),
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 12,
                height: 1.4,
                color: Palette.grey600,
              ),
            ),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: enabled ? () => _paste(context) : null,
                  icon: const Icon(Icons.content_paste, size: 16),
                  label: Text(
                    tr(context, '붙여넣기'),
                    style: const TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: enabled
                      ? () => UrlUtil.open('https://meet.google.com/')
                      : null,
                  child: Text(
                    tr(context, 'Google Meet에서 링크 만들기'),
                    style: const TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
