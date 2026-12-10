import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gi_english_website/class/TeacherClassBands.dart';
import 'package:gi_english_website/util/TeacherPhotoStore.dart';

/// 온라인 화상수업용 원어민 강사.
/// 수강생이 고르는 프로필은 Firestore `native_teacher_accounts`에 저장한다.
/// 예전 Emma/James 더미 아이디(native_temp_)는 선택 목록에 넣지 않는다.
class OnlineNativeTeacher {
  final String id;
  final String name;
  final String nationality;
  final String intro;
  final String imageAsset;
  final String photoUrl;

  /// 메인 관리자가 연결한 실제 강사 계정(admins uid). 없으면 빈 문자열.
  final String accountUid;

  /// 결제 화면에서 메인 강사로 고를 수 있는지.
  final bool selectableAtCheckout;

  /// 다른 강사 담당 수강생의 코티칭(대체) 예약을 받는지.
  final bool acceptsCoTeaching;

  /// 강사가 고른 큰 수업 시간. 비어 있으면 카드에 Class Time을 붙이지 않는다.
  final TeacherClassBands classBands;

  /// 매주 닫아 둔 칸. 키는 `요일_HH:mm`.
  final Set<String> closedRoutineKeys;

  const OnlineNativeTeacher({
    required this.id,
    required this.name,
    required this.nationality,
    required this.intro,
    required this.imageAsset,
    this.photoUrl = '',
    this.accountUid = '',
    this.selectableAtCheckout = true,
    this.acceptsCoTeaching = true,
    this.classBands = TeacherClassBands.empty,
    this.closedRoutineKeys = const {},
  });

  static const String ownerProfileId = 'native_owner_gi';
  static const String fallbackAsset = 'assets/nativeTeacherPortrait.jpg';

  static final Map<String, OnlineNativeTeacher> _cache = {};

  static const List<OnlineNativeTeacher> all = [
    OnlineNativeTeacher(
      id: ownerProfileId,
      name: 'Namhee Kim',
      nationality: 'Korea',
      intro: '글림아일랜드 원장. 화상수업 스케줄을 관리하고 예약을 확인합니다.',
      imageAsset: 'assets/directorPhoto.jpeg',
    ),
  ];

  String get displayLabel {
    if (nationality.trim().isEmpty) return name;
    return '$name ($nationality)';
  }

  bool get hasAccount => accountUid.isNotEmpty;

  String get resolvedAsset =>
      imageAsset.isNotEmpty ? imageAsset : fallbackAsset;

  OnlineNativeTeacher withAccount(String uid) {
    return copyWith(accountUid: uid);
  }

  OnlineNativeTeacher copyWith({
    String? name,
    String? nationality,
    String? intro,
    String? imageAsset,
    String? photoUrl,
    String? accountUid,
    bool? selectableAtCheckout,
    bool? acceptsCoTeaching,
    TeacherClassBands? classBands,
    Set<String>? closedRoutineKeys,
  }) {
    return OnlineNativeTeacher(
      id: id,
      name: name ?? this.name,
      nationality: nationality ?? this.nationality,
      intro: intro ?? this.intro,
      imageAsset: imageAsset ?? this.imageAsset,
      photoUrl: photoUrl ?? this.photoUrl,
      accountUid: accountUid ?? this.accountUid,
      selectableAtCheckout: selectableAtCheckout ?? this.selectableAtCheckout,
      acceptsCoTeaching: acceptsCoTeaching ?? this.acceptsCoTeaching,
      classBands: classBands ?? this.classBands,
      closedRoutineKeys: closedRoutineKeys ?? this.closedRoutineKeys,
    );
  }

  Widget photo({
    double width = 88,
    double height = 88,
    BoxFit fit = BoxFit.cover,
  }) {
    final fallback = Image.asset(
      resolvedAsset,
      width: width,
      height: height,
      fit: fit,
    );
    Widget built(ImageProvider? provider) {
      if (provider == null) return fallback;
      return Image(
        image: provider,
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => fallback,
      );
    }

    final sync = imageProviderOf(photoUrl);
    if (sync != null || !needsAsyncPhotoLoad(photoUrl)) {
      return built(sync);
    }
    return FutureBuilder<Uint8List?>(
      future: TeacherPhotoStore.loadBytes(photoUrl),
      builder: (context, snapshot) =>
          built(imageProviderOf(photoUrl, snapshot.data)),
    );
  }

  Widget photoFill({BoxFit fit = BoxFit.cover}) {
    final fallback = Image.asset(resolvedAsset, fit: fit);
    Widget built(ImageProvider? provider) {
      final image = provider == null
          ? fallback
          : Image(
              image: provider,
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => fallback,
            );
      return SizedBox.expand(child: image);
    }

    final sync = imageProviderOf(photoUrl);
    if (sync != null || !needsAsyncPhotoLoad(photoUrl)) {
      return built(sync);
    }
    return FutureBuilder<Uint8List?>(
      future: TeacherPhotoStore.loadBytes(photoUrl),
      builder: (context, snapshot) =>
          built(imageProviderOf(photoUrl, snapshot.data)),
    );
  }

  static ImageProvider? imageProviderOf(String url, [Uint8List? bytes]) {
    if (bytes != null && bytes.isNotEmpty) return MemoryImage(bytes);
    final value = url.trim();
    if (value.startsWith('data:image')) {
      final comma = value.indexOf(',');
      if (comma > 0) {
        try {
          return MemoryImage(base64Decode(value.substring(comma + 1)));
        } catch (_) {}
      }
    }
    if (TeacherPhotoStore.isRef(value)) {
      final cached = TeacherPhotoStore.cached(value);
      if (cached != null && cached.isNotEmpty) return MemoryImage(cached);
      return null;
    }
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return NetworkImage(value);
    }
    return null;
  }

  /// 비동기 로드가 필요한 프로필 사진 참조인지.
  static bool needsAsyncPhotoLoad(String url) {
    final value = url.trim();
    return TeacherPhotoStore.isRef(value) &&
        TeacherPhotoStore.cached(value) == null;
  }

  static void cacheAll(Iterable<OnlineNativeTeacher> teachers) {
    for (final teacher in teachers) {
      _cache[teacher.id] = teacher;
      if (teacher.accountUid.isNotEmpty) {
        _cache[teacher.accountUid] = teacher;
      }
    }
  }

  static bool isDummyProfile(String id) => id.startsWith('native_temp_');

  static OnlineNativeTeacher? dummyById(String id) {
    if (id.isEmpty) return null;
    for (final teacher in all) {
      if (teacher.id == id) return teacher;
    }
    return null;
  }

  static OnlineNativeTeacher? findById(String id) {
    if (id.isEmpty) return null;
    final cached = _cache[id];
    if (cached != null) return cached;
    for (final teacher in _cache.values) {
      if (teacher.id == id || teacher.accountUid == id) return teacher;
    }
    return dummyById(id);
  }

  /// 수강생 화면에 보여줄 실제 배정 강사. Emma/James 더미 사진은 쓰지 않는다.
  static OnlineNativeTeacher? findAssigned({
    String profileId = '',
    String accountUid = '',
  }) {
    if (accountUid.isNotEmpty) {
      final byUid = findById(accountUid);
      if (byUid != null && !isDummyProfile(byUid.id)) return byUid;
    }
    if (profileId.isNotEmpty && !isDummyProfile(profileId)) {
      final byProfile = findById(profileId);
      if (byProfile != null && !isDummyProfile(byProfile.id)) return byProfile;
    }
    return null;
  }

  static String profileIdFor({
    required String uid,
    required bool isOwner,
    String existing = '',
  }) {
    if (existing.isNotEmpty) return existing;
    if (isOwner) return ownerProfileId;
    return 'native_$uid';
  }

  factory OnlineNativeTeacher.fromAccountDoc(
    String id,
    Map<String, dynamic> data,
  ) {
    final dummy = dummyById(id);
    final name = (data['name'] ?? dummy?.name ?? '').toString().trim();
    final nationality =
        (data['nationality'] ?? dummy?.nationality ?? '').toString().trim();
    final intro = (data['intro'] ?? dummy?.intro ?? '').toString().trim();
    final photoUrl = (data['photoUrl'] ?? '').toString().trim();
    var accountUid = (data['teacherUid'] ?? '').toString().trim();
    if (accountUid.isEmpty && id.startsWith('native_') && id != ownerProfileId) {
      accountUid = id.substring('native_'.length);
    }
    final isOwner = id == ownerProfileId;
    final offer = TeacherBookingOffer.resolve(data, isOwner: isOwner);
    return OnlineNativeTeacher(
      id: id,
      name: name.isEmpty ? (dummy?.name ?? '') : name,
      nationality: nationality,
      intro: intro,
      imageAsset: dummy?.imageAsset ?? fallbackAsset,
      photoUrl: photoUrl,
      accountUid: accountUid,
      selectableAtCheckout: TeacherBookingOffer.shownAtCheckout(offer),
      acceptsCoTeaching: TeacherBookingOffer.shownAsCoteach(offer),
      classBands: TeacherClassBands.fromMap(data),
    );
  }
}

/// 결제 선택 / 코티칭 수신 설정.
/// 메인 관리자는 결제 강사가 아닌 경우가 많아 기본값은 코티칭만.
class TeacherBookingOffer {
  static const String both = 'both';
  static const String coteach = 'coteach';
  static const String off = 'off';

  static String resolve(Map<String, dynamic>? data, {required bool isOwner}) {
    final map = data ?? <String, dynamic>{};
    final raw = map['bookingOffer']?.toString() ?? '';
    if (raw == both || raw == coteach || raw == off) return raw;
    if (map.containsKey('selectableAtCheckout') ||
        map.containsKey('acceptsCoTeaching')) {
      final checkout = map['selectableAtCheckout'] != false;
      final coteachOn = map['acceptsCoTeaching'] != false;
      if (!checkout && !coteachOn) return off;
      if (!checkout) return coteach;
      return both;
    }
    return isOwner ? coteach : both;
  }

  static bool shownAtCheckout(String offer) => offer == both;

  static bool shownAsCoteach(String offer) =>
      offer == both || offer == coteach;

  static String label(String offer) {
    if (offer == coteach) return '코티칭만';
    if (offer == off) return '둘 다 끄기';
    return '결제 선택 · 코티칭';
  }

  static String description(String offer) {
    if (offer == coteach) {
      return '결제 화면에는 나오지 않고, 다른 강사 담당 수강생이 내 스케줄로 예약할 수 있습니다.';
    }
    if (offer == off) {
      return '결제 선택과 코티칭을 모두 받지 않습니다. 이미 배정된 수강생 예약은 그대로입니다.';
    }
    return '수강생이 결제할 때 이 강사를 고를 수 있고, 코티칭 예약도 받습니다.';
  }
}
