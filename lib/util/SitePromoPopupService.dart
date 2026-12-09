import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gi_english_website/class/SitePromoPopup.dart';
import 'package:gi_english_website/util/AuthService.dart';
import 'package:gi_english_website/util/NoticeImages.dart';
import 'package:gi_english_website/util/notice_image_prepare.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SitePromoPopupService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const String _collection = 'site_popups';
  static const String _imageCollection = 'site_popup_images';
  static const String _neverPref = 'site_promo_never';
  static const String _todayPref = 'site_promo_today';
  static int _uploadSeq = 0;
  static final Map<String, Uint8List> _imageBytes = {};

  static DocumentReference<Map<String, dynamic>> _doc(
    SitePromoPopupTarget target,
  ) {
    return _db.collection(_collection).doc(target.docId);
  }

  static Future<SitePromoPopup> load(SitePromoPopupTarget target) async {
    final snap = await _doc(target).get();
    if (!snap.exists) return SitePromoPopup.empty(target);
    return SitePromoPopup.fromFirestore(target, snap);
  }

  static Stream<SitePromoPopup> watch(SitePromoPopupTarget target) {
    return _doc(target).snapshots().map((snap) {
      if (!snap.exists) return SitePromoPopup.empty(target);
      return SitePromoPopup.fromFirestore(target, snap);
    });
  }

  static Future<void> save(SitePromoPopup popup) async {
    if (!await AuthService.isAdmin()) {
      throw Exception('메인 관리자만 팝업을 저장할 수 있습니다.');
    }
    if (popup.enabled && !popup.hasImage) {
      throw Exception('표시하려면 이미지를 먼저 올려 주세요.');
    }
    await _doc(popup.target).set(popup.toFirestore(), SetOptions(merge: true));
  }

  static Uint8List? cachedImage(String ref) => _imageBytes[ref];

  static Future<String> uploadImage({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final reason = NoticeImages.rejectionReason(
      fileName: fileName,
      byteLength: bytes.length,
    );
    if (reason != null) throw Exception(reason);
    if (!await AuthService.isAdmin()) {
      throw Exception('메인 관리자만 이미지를 올릴 수 있습니다.');
    }

    final prepared = await prepareNoticeImage(bytes, fileName);
    if (prepared.bytes.length > 700 * 1024) {
      throw Exception('사진을 줄여도 용량이 큽니다. 더 작은 사진으로 다시 올려 주세요.');
    }

    final id = '${DateTime.now().microsecondsSinceEpoch}_${_uploadSeq++}';
    await _db.collection(_imageCollection).doc(id).set({
      'imageData': base64Encode(prepared.bytes),
      'mimeType': prepared.mimeType,
      'byteSize': prepared.bytes.length,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final ref = 'site-popup-image:$id';
    _imageBytes[ref] = prepared.bytes;
    return ref;
  }

  static Future<Uint8List?> loadImageBytes(String ref) async {
    final cached = _imageBytes[ref];
    if (cached != null) return cached;
    final trimmed = ref.trim();
    if (!trimmed.startsWith('site-popup-image:')) return null;
    final id = trimmed.substring('site-popup-image:'.length).trim();
    if (id.isEmpty) return null;
    try {
      final doc = await _db.collection(_imageCollection).doc(id).get();
      final encoded = doc.data()?['imageData']?.toString() ?? '';
      if (!doc.exists || encoded.isEmpty) return null;
      final bytes = base64Decode(encoded);
      _imageBytes[ref] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteImage(String ref) async {
    final trimmed = ref.trim();
    _imageBytes.remove(trimmed);
    if (!trimmed.startsWith('site-popup-image:')) return;
    final id = trimmed.substring('site-popup-image:'.length).trim();
    if (id.isEmpty) return;
    try {
      await _db.collection(_imageCollection).doc(id).delete();
    } catch (_) {}
  }

  static Future<bool> shouldShow(SitePromoPopup popup) async {
    // 이미지가 있으면 띄운다. 예전 저장본은 enabled=false로 남아 있을 수 있다.
    // 끄려면 관리자에서 이미지를 지우고 저장한다.
    if (!popup.hasImage) return false;
    final prefs = await SharedPreferences.getInstance();
    final never = prefs.getStringList(_neverPref) ?? const <String>[];
    if (never.contains(popup.versionKey)) return false;
    final today = prefs.getStringList(_todayPref) ?? const <String>[];
    if (today.contains(_todayKey(popup))) return false;
    return true;
  }

  static Future<void> dismissForever(SitePromoPopup popup) async {
    final prefs = await SharedPreferences.getInstance();
    final list = [...(prefs.getStringList(_neverPref) ?? const <String>[])];
    if (!list.contains(popup.versionKey)) {
      list.add(popup.versionKey);
      await prefs.setStringList(_neverPref, list);
    }
  }

  static Future<void> dismissToday(SitePromoPopup popup) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _todayKey(popup);
    final list = [...(prefs.getStringList(_todayPref) ?? const <String>[])];
    if (!list.contains(key)) {
      list.add(key);
      await prefs.setStringList(_todayPref, list);
    }
  }

  static String _todayKey(SitePromoPopup popup) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 9));
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${popup.versionKey}_$y$m$d';
  }
}
