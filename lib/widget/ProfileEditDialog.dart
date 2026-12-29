import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/GoogleMeet.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/ProfilePhotoPicker.dart';
import 'package:gi_english_website/widget/GoogleMeetField.dart';
import 'package:gi_english_website/widget/ProfileAvatar.dart';

/// 수강생·강사가 닉네임과 프로필 사진을 직접 고르는 창.
class ProfileEditDialog extends StatefulWidget {
  final String title;
  final String email;
  final String nickname;
  final String photoUrl;
  final String helperText;
  final Future<String?> Function({
    required String nickname,
    Uint8List? photoBytes,
  }) onSave;

  /// null이 아니면 강사용 Google Meet 링크 칸을 보여 준다.
  final String? googleMeetUrl;
  final ValueSetter<String>? onGoogleMeetChanged;

  const ProfileEditDialog({
    Key? key,
    this.title = '프로필 수정',
    required this.email,
    this.nickname = '',
    this.photoUrl = '',
    this.helperText =
        '로그인은 이메일 그대로 두고, 수업과 목록에는 닉네임과 사진이 보입니다.',
    required this.onSave,
    this.googleMeetUrl,
    this.onGoogleMeetChanged,
  }) : super(key: key);

  static Future<bool> show(
    BuildContext context, {
    String title = '프로필 수정',
    required String email,
    String nickname = '',
    String photoUrl = '',
    String helperText =
        '로그인은 이메일 그대로 두고, 수업과 목록에는 닉네임과 사진이 보입니다.',
    required Future<String?> Function({
      required String nickname,
      Uint8List? photoBytes,
    }) onSave,
    String? googleMeetUrl,
    ValueSetter<String>? onGoogleMeetChanged,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProfileEditDialog(
        title: title,
        email: email,
        nickname: nickname,
        photoUrl: photoUrl,
        helperText: helperText,
        onSave: onSave,
        googleMeetUrl: googleMeetUrl,
        onGoogleMeetChanged: onGoogleMeetChanged,
      ),
    );
    return saved == true;
  }

  @override
  State<ProfileEditDialog> createState() => _ProfileEditDialogState();
}

class _ProfileEditDialogState extends State<ProfileEditDialog> {
  late final TextEditingController _nicknameCtrl;
  late final TextEditingController _meetCtrl;
  Uint8List? _newPhoto;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nicknameCtrl = TextEditingController(text: widget.nickname);
    _meetCtrl = TextEditingController(text: widget.googleMeetUrl ?? '');
  }

  @override
  void dispose() {
    _nicknameCtrl.dispose();
    _meetCtrl.dispose();
    super.dispose();
  }

  void _toast(String message, {bool error = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr(context, message), style: TextStyle(fontFamily: "NotoSansKR")),
        backgroundColor: error ? Palette.danger : Palette.success,
      ),
    );
  }

  Future<void> _pickPhoto() async {
    final cropped = await ProfilePhotoPicker.pickAndCrop(
      context,
      onError: (message) => _toast(message),
    );
    if (!mounted || cropped == null || cropped.isEmpty) return;
    setState(() => _newPhoto = cropped);
  }

  Future<void> _save() async {
    if (_saving) return;
    final nicknameError = AuthService.validateNickname(_nicknameCtrl.text);
    if (nicknameError != null) {
      _toast(nicknameError);
      return;
    }
    if (widget.googleMeetUrl != null) {
      FocusScope.of(context).unfocus();
      final meetLink = GoogleMeet.normalize(_meetCtrl.text);
      if (meetLink == null) {
        _toast(GoogleMeet.invalidMessage);
        return;
      }
      widget.onGoogleMeetChanged?.call(meetLink);
    }
    setState(() => _saving = true);
    final error = await widget.onSave(
      nickname: _nicknameCtrl.text.trim(),
      photoBytes: _newPhoto,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      _toast(error);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Palette.white,
      surfaceTintColor: Palette.white,
      title: Text(tr(context, widget.title), style: TextStyle(fontFamily: "Jalnan")),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.email.isNotEmpty)
                Text(
                  widget.email,
                  style: TextStyle(
                    fontFamily: "NotoSansKR",
                    fontSize: 13,
                    color: Palette.grey600,
                  ),
                ),
              SizedBox(height: 8),
              Text(
                tr(context, widget.helperText),
                style: TextStyle(
                  fontFamily: "NotoSansKR",
                  fontSize: 13,
                  color: Palette.grey600,
                  height: 1.45,
                ),
              ),
              SizedBox(height: 16),
              Row(
                children: [
                  ProfileAvatar(
                    photoUrl: widget.photoUrl,
                    bytes: _newPhoto,
                    label: _nicknameCtrl.text.trim().isNotEmpty
                        ? _nicknameCtrl.text
                        : widget.email,
                    size: 72,
                  ),
                  SizedBox(width: 16),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickPhoto,
                    icon: Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(
                      widget.photoUrl.isEmpty && _newPhoto == null
                          ? tr(context, "사진 넣기")
                          : tr(context, "사진 변경"),
                      style: TextStyle(fontFamily: "NotoSansKR"),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16),
              TextField(
                controller: _nicknameCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr(context, '닉네임'),
                  hintText: tr(context, '수업에서 불릴 이름'),
                  helperText: tr(context, '2–16자. 비워 두면 가입 이름이 보입니다.'),
                  helperMaxLines: 2,
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.googleMeetUrl != null) ...[
                SizedBox(height: 16),
                GoogleMeetField(
                  controller: _meetCtrl,
                  enabled: !_saving,
                  savedUrl: widget.googleMeetUrl!,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: Text(tr(context, "닫기")),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(tr(context, "저장")),
        ),
      ],
    );
  }
}
