import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

/// 강사 프로필 사진. admins.photoUrl에는 짧은 참조만 두고 본문은 여기/Storage에 둔다.
class TeacherPhotoStore {
  static const String collection = 'teacher_profile_images';
  static const String refPrefix = 'teacher-photo:';
  static int _seq = 0;
  static final Map<String, Uint8List> _cache = {};

  static bool isRef(String value) => value.trim().startsWith(refPrefix);

  static Uint8List? cached(String ref) => _cache[ref.trim()];

  static void putCache(String ref, Uint8List bytes) {
    if (ref.trim().isEmpty || bytes.isEmpty) return;
    _cache[ref.trim()] = bytes;
  }

  static Future<String> storeBytes(Uint8List bytes, {String mimeType = ''}) async {
    if (bytes.isEmpty) {
      throw Exception('사진 파일이 비어 있습니다.');
    }
    if (bytes.length > 700 * 1024) {
      throw Exception('사진이 너무 큽니다. 자르기 화면에서 얼굴을 맞춘 뒤 다시 저장해주세요.');
    }
    final mime = mimeType.isNotEmpty
        ? mimeType
        : (_isPng(bytes) ? 'image/png' : 'image/jpeg');
    final id = '${DateTime.now().microsecondsSinceEpoch}_${_seq++}';
    await FirebaseFirestore.instance.collection(collection).doc(id).set({
      'imageData': base64Encode(bytes),
      'mimeType': mime,
      'byteSize': bytes.length,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final ref = '$refPrefix$id';
    putCache(ref, bytes);
    return ref;
  }

  static Future<Uint8List?> loadBytes(String ref) async {
    final trimmed = ref.trim();
    final hit = _cache[trimmed];
    if (hit != null) return hit;
    if (trimmed.startsWith('data:image')) {
      final comma = trimmed.indexOf(',');
      if (comma < 0) return null;
      try {
        return base64Decode(trimmed.substring(comma + 1));
      } catch (_) {
        return null;
      }
    }
    if (!isRef(trimmed)) return null;
    final id = trimmed.substring(refPrefix.length).trim();
    if (id.isEmpty) return null;
    try {
      final doc =
          await FirebaseFirestore.instance.collection(collection).doc(id).get();
      final encoded = doc.data()?['imageData']?.toString() ?? '';
      if (!doc.exists || encoded.isEmpty) return null;
      final bytes = base64Decode(encoded);
      putCache(trimmed, bytes);
      return bytes;
    } catch (e) {
      print('강사 사진 읽기 오류: $e');
      return null;
    }
  }

  static bool _isPng(Uint8List bytes) {
    return bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
  }
}
