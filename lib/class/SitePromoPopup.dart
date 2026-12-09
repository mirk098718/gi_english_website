import 'package:cloud_firestore/cloud_firestore.dart';

/// 온라인 메인·글림아일랜드 메인에 뜨는 이미지 배너 팝업.
enum SitePromoPopupTarget {
  online,
  academy;

  String get docId {
    switch (this) {
      case SitePromoPopupTarget.online:
        return 'online';
      case SitePromoPopupTarget.academy:
        return 'academy';
    }
  }

  String get labelKo {
    switch (this) {
      case SitePromoPopupTarget.online:
        return '온라인 메인';
      case SitePromoPopupTarget.academy:
        return '글림아일랜드 메인';
    }
  }

  static SitePromoPopupTarget? tryParse(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'online':
        return SitePromoPopupTarget.online;
      case 'academy':
        return SitePromoPopupTarget.academy;
      default:
        return null;
    }
  }
}

class SitePromoPopup {
  final SitePromoPopupTarget target;
  final bool enabled;
  final String imageRef;
  final String linkUrl;
  final DateTime? updatedAt;

  const SitePromoPopup({
    required this.target,
    required this.enabled,
    required this.imageRef,
    required this.linkUrl,
    this.updatedAt,
  });

  String get id => target.docId;

  bool get hasImage => imageRef.trim().isNotEmpty;

  bool get hasLink => linkUrl.trim().isNotEmpty;

  /// 이미지나 링크가 바뀌면 숨김 기록이 리셋되도록 쓰는 버전 키.
  String get versionKey {
    final stamp = updatedAt?.millisecondsSinceEpoch ?? 0;
    return '${id}_$stamp';
  }

  SitePromoPopup copyWith({
    bool? enabled,
    String? imageRef,
    String? linkUrl,
    DateTime? updatedAt,
  }) {
    return SitePromoPopup(
      target: target,
      enabled: enabled ?? this.enabled,
      imageRef: imageRef ?? this.imageRef,
      linkUrl: linkUrl ?? this.linkUrl,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'target': target.docId,
      'enabled': enabled,
      'imageRef': imageRef.trim(),
      'linkUrl': linkUrl.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  factory SitePromoPopup.empty(SitePromoPopupTarget target) {
    return SitePromoPopup(
      target: target,
      enabled: false,
      imageRef: '',
      linkUrl: '',
    );
  }

  factory SitePromoPopup.fromFirestore(
    SitePromoPopupTarget target,
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return SitePromoPopup(
      target: target,
      enabled: data['enabled'] == true,
      imageRef: (data['imageRef'] ?? '').toString(),
      linkUrl: (data['linkUrl'] ?? '').toString(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
