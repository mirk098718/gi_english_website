import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gi_english_website/class/OnlineNativeTeacher.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/TeacherPhotoStore.dart';

class ProfileAvatar extends StatelessWidget {
  final String photoUrl;
  final Uint8List? bytes;
  final String label;
  final double size;
  final Color backgroundColor;
  final Color foregroundColor;

  const ProfileAvatar({
    Key? key,
    this.photoUrl = '',
    this.bytes,
    this.label = '',
    this.size = 48,
    this.backgroundColor = Palette.navy,
    this.foregroundColor = Palette.white,
  }) : super(key: key);

  factory ProfileAvatar.fromData(
    Map<String, dynamic>? data, {
    Key? key,
    double size = 48,
    Color backgroundColor = Palette.navy,
    Color foregroundColor = Palette.white,
    String fallback = '',
  }) {
    return ProfileAvatar(
      key: key,
      photoUrl: AuthService.profilePhotoUrl(data),
      label: AuthService.profileDisplayName(data, fallback: fallback),
      size: size,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    final initial = AuthService.profileInitial(label);
    final sync = OnlineNativeTeacher.imageProviderOf(photoUrl, bytes);
    if (sync != null) {
      return _circle(
        child: Image(
          image: sync,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _initial(initial),
        ),
        initial: initial,
      );
    }
    if (!OnlineNativeTeacher.needsAsyncPhotoLoad(photoUrl)) {
      return _circle(child: _initial(initial), initial: initial);
    }
    return FutureBuilder<Uint8List?>(
      future: TeacherPhotoStore.loadBytes(photoUrl),
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        final provider =
            OnlineNativeTeacher.imageProviderOf(photoUrl, loaded);
        if (provider == null) {
          return _circle(
            child: snapshot.connectionState == ConnectionState.waiting
                ? SizedBox(
                    width: size * 0.35,
                    height: size * 0.35,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foregroundColor,
                    ),
                  )
                : _initial(initial),
            initial: initial,
          );
        }
        return _circle(
          child: Image(
            image: provider,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _initial(initial),
          ),
          initial: initial,
        );
      },
    );
  }

  Widget _circle({required Widget child, required String initial}) {
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color: backgroundColor,
        alignment: Alignment.center,
        child: child,
      ),
    );
  }

  Widget _initial(String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: "NotoSansKR",
        fontWeight: FontWeight.w700,
        fontSize: size * 0.38,
        color: foregroundColor,
      ),
    );
  }
}
