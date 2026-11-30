import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/NotificationService.dart';
import 'package:gi_english_website/util/Palette.dart';

/// 담당 강사·수강생에게 짧은 쪽지를 보낸다. 상대 알림 종에만 표시된다.
class DirectMessageDialog {
  static Future<bool> show(
    BuildContext context, {
    required String toUserId,
    required String toDisplayName,
  }) async {
    if (toUserId.isEmpty) return false;
    final controller = TextEditingController();
    var sending = false;
    final sent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            return AlertDialog(
              title: Text(
                tf(context, '{p0}님에게 메시지', {'p0': toDisplayName}),
                style: const TextStyle(fontFamily: 'Jalnan', fontSize: 16),
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, '상대 화면 오른쪽 위 알림 종에 표시됩니다.'),
                      style: TextStyle(
                        fontFamily: 'NotoSansKR',
                        fontSize: 12,
                        color: Palette.grey600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      maxLines: 5,
                      maxLength: NotificationService.maxBodyLength,
                      enabled: !sending,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: tr(context, '메시지를 입력하세요.'),
                        border: const OutlineInputBorder(),
                      ),
                      style: const TextStyle(fontFamily: 'NotoSansKR'),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      sending ? null : () => Navigator.pop(dialogContext, false),
                  child: Text(tr(context, '닫기'),
                      style: const TextStyle(fontFamily: 'NotoSansKR')),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Palette.secondaryDark,
                    foregroundColor: Palette.white,
                  ),
                  onPressed: sending
                      ? null
                      : () async {
                          setLocal(() => sending = true);
                          final error =
                              await NotificationService.sendDirectMessage(
                            toUserId: toUserId,
                            body: controller.text,
                          );
                          if (!dialogContext.mounted) return;
                          if (error != null) {
                            setLocal(() => sending = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(
                                content: Text(tr(dialogContext, error),
                                    style: const TextStyle(
                                        fontFamily: 'NotoSansKR')),
                                backgroundColor: Palette.danger,
                              ),
                            );
                            return;
                          }
                          Navigator.pop(dialogContext, true);
                        },
                  child: sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Palette.white,
                          ),
                        )
                      : Text(tr(context, '보내기'),
                          style: const TextStyle(fontFamily: 'Jalnan')),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    return sent == true;
  }
}
