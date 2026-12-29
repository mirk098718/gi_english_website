import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/UrlIUtil.dart';

/// 강사 프로필에서 고정 Google Meet 화상수업 링크를 입력하는 칸.
class GoogleMeetField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;

  const GoogleMeetField({
    Key? key,
    required this.controller,
    this.enabled = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: tr(context, 'Google Meet 화상수업 링크'),
            hintText: 'https://meet.google.com/abc-defg-hij',
            helperText: tr(
              context,
              '강사 Google 계정으로 만든 Meet 링크를 넣어 주세요. 강사와 수강생이 이 링크로 수업에 입장합니다.',
            ),
            helperMaxLines: 3,
            prefixIcon: const Icon(Icons.videocam_outlined),
            border: const OutlineInputBorder(),
          ),
        ),
        TextButton(
          onPressed: enabled
              ? () => UrlUtil.open('https://meet.google.com/')
              : null,
          style: TextButton.styleFrom(
            foregroundColor: Palette.secondaryDark,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          child: Text(
            tr(context, 'Google Meet에서 링크 만들기'),
            style: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 12),
          ),
        ),
      ],
    );
  }
}
