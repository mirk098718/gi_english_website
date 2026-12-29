import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:gi_english_website/class/OnlineNativeTeacher.dart';
import 'package:gi_english_website/class/TeacherClassBands.dart';
import 'package:gi_english_website/firebase_options.dart';
import 'package:gi_english_website/util/GoogleMeet.dart';
import 'package:gi_english_website/util/PhoneUtil.dart';
import 'package:gi_english_website/util/TeacherPhotoStore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 관리 스태프 역할.
/// - [owner]: 메인 관리자 (전체 회원·결제·강사·강의 관리)
/// - [teacher]: 서브 강사 (배정된 회원의 스케줄·피드백·화상수업)
enum AdminRole { owner, teacher, none }

/// 수강생이 강사를 고르는 화면.
enum TeacherPickKind { checkout, coteach }

class AuthService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FirebaseStorage _storage = FirebaseStorage.instance;

  /// 메인 관리자 이메일 (기존 계정).
  static const String ownerEmail = 'gienglish.paju@gmail.com';

  /// 강사 문서에 회차 수당이 없을 때의 기본값. 20분 1만 · 30분 1.5만.
  static const int defaultLessonFeeWon = 10000;
  static const int defaultLessonFee30Won = 15000;

  static const String _bankCollection = 'teacher_bank_accounts';
  static const String _settlementCollection = 'teacher_settlements';

  // 현재 로그인된 사용자 가져오기
  static User? get currentUser => _auth.currentUser;

  // 로그인 상태 스트림
  static Stream<User?> get authStateChanges => _auth.authStateChanges();

  // 이메일로 로그인
  static Future<UserCredential?> signInWithEmailAndPassword(
      String email, String password) async {
    try {
      UserCredential result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return result;
    } catch (e) {
      print('로그인 오류: $e');
      return null;
    }
  }

  static const String academyPhone = '031 942 0908';
  static const String academyEmail = 'gienglish.paju@gmail.com';

  /// 비밀번호 재설정 메일을 보낸다.
  /// 성공(또는 계정 존재 여부를 숨긴 경우) 시 null, 형식/요청 제한 오류만 메시지를 반환한다.
  static Future<String?> sendPasswordResetEmail(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) return '이메일을 입력해주세요.';
    if (!trimmed.contains('@') || !trimmed.contains('.')) {
      return '이메일 형식이 올바르지 않습니다.';
    }
    try {
      await _auth.sendPasswordResetEmail(email: trimmed);
      return null;
    } on FirebaseAuthException catch (e) {
      print('비밀번호 재설정 오류: $e');
      switch (e.code) {
        case 'invalid-email':
          return '이메일 형식이 올바르지 않습니다.';
        case 'too-many-requests':
          return '요청이 너무 많습니다. 잠시 후 다시 시도해주세요.';
        default:
          return null;
      }
    } catch (e) {
      print('비밀번호 재설정 오류: $e');
      return null;
    }
  }

  /// 수업·목록에 보이는 이름. 닉네임이 있으면 닉네임을 쓰고, 없으면 실명·이메일을 쓴다.
  static String profileDisplayName(
    Map<String, dynamic>? data, {
    String fallback = '',
  }) {
    final nickname = data?['nickname']?.toString().trim() ?? '';
    if (nickname.isNotEmpty) return nickname;
    final name = data?['name']?.toString().trim() ?? '';
    if (name.isNotEmpty) return name;
    final email = data?['email']?.toString().trim() ?? '';
    if (email.isNotEmpty) return email;
    return fallback;
  }

  static String profilePhotoUrl(Map<String, dynamic>? data) {
    return data?['photoUrl']?.toString().trim() ?? '';
  }

  static String profileInitial(String label) {
    final value = label.trim();
    if (value.isEmpty) return '?';
    return value.substring(0, 1);
  }

  /// 닉네임은 선택. 넣으면 2–16자, 이메일 형식은 안 된다.
  static String? validateNickname(String raw, {bool required = false}) {
    final value = raw.trim();
    if (value.isEmpty) {
      return required ? '닉네임을 입력해주세요.' : null;
    }
    if (value.contains('@')) {
      return '닉네임에는 이메일을 넣을 수 없습니다.';
    }
    if (value.length < 2) {
      return '닉네임은 2자 이상으로 입력해주세요.';
    }
    if (value.length > 16) {
      return '닉네임은 16자 이하로 입력해주세요.';
    }
    return null;
  }

  /// 온라인 프로그램 회원 가입.
  /// 성공 시 null, 실패 시 사용자에게 보여줄 오류 메시지를 반환한다.
  static Future<String?> registerMember({
    required String email,
    required String password,
    required String name,
    String phone = '',
    String nickname = '',
    bool isMinor = false,
    String guardianName = '',
    String guardianPhone = '',
    Uint8List? photoBytes,
    String? photoFileName,
  }) async {
    final phoneError = PhoneUtil.validate(phone);
    if (phoneError != null) return phoneError;
    final nicknameError = validateNickname(nickname);
    if (nicknameError != null) return nicknameError;
    final trimmedGuardianName = guardianName.trim();
    final trimmedGuardianPhone = guardianPhone.trim();
    if (isMinor) {
      if (trimmedGuardianName.isEmpty) {
        return '미성년자 가입은 보호자 이름을 입력해 주세요.';
      }
      final guardianPhoneError = PhoneUtil.validate(trimmedGuardianPhone);
      if (guardianPhoneError != null) {
        return '보호자 $guardianPhoneError';
      }
    }
    try {
      final result = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = result.user;
      if (user == null) return '회원가입에 실패했습니다. 다시 시도해주세요.';

      final trimmedName = name.trim();
      final trimmedNickname = nickname.trim();
      await user.updateDisplayName(
        trimmedNickname.isNotEmpty ? trimmedNickname : trimmedName,
      );

      String photoUrl = '';
      if (photoBytes != null && photoBytes.isNotEmpty) {
        try {
          photoUrl = await uploadProfilePhoto(
            folder: 'member_photos',
            ownerUid: user.uid,
            bytes: photoBytes,
            fileName: photoFileName ?? 'photo.jpg',
          );
        } catch (e) {
          print('회원 사진 업로드 오류: $e');
        }
      }

      await _firestore.collection('members').doc(user.uid).set({
        'email': email,
        'name': trimmedName,
        'nickname': trimmedNickname,
        'photoUrl': photoUrl,
        'phone': PhoneUtil.normalize(phone),
        'isMinor': isMinor,
        'guardianName': isMinor ? trimmedGuardianName : '',
        'guardianPhone':
            isMinor ? PhoneUtil.normalize(trimmedGuardianPhone) : '',
        'role': 'member',
        'isActive': true,
        'teacherId': '',
        'createdAt': FieldValue.serverTimestamp(),
      });

      return null;
    } on FirebaseAuthException catch (e) {
      print('회원가입 Auth 오류: $e');
      switch (e.code) {
        case 'email-already-in-use':
          return '이미 사용 중인 이메일입니다.';
        case 'invalid-email':
          return '이메일 형식이 올바르지 않습니다.';
        case 'weak-password':
          return '비밀번호는 6자 이상으로 설정해주세요.';
        default:
          return '회원가입에 실패했습니다. (${e.code})';
      }
    } catch (e) {
      print('회원가입 오류: $e');
      return '회원가입 중 오류가 발생했습니다.';
    }
  }

  /// 이메일로 회원 문서 조회 (관리자 수강 배정용).
  static Future<Map<String, dynamic>?> findMemberByEmail(String email) async {
    try {
      final snapshot = await _firestore
          .collection('members')
          .where('email', isEqualTo: email.trim())
          .limit(1)
          .get();

      if (snapshot.docs.isEmpty) return null;

      final doc = snapshot.docs.first;
      final data = doc.data();
      data['uid'] = doc.id;
      return data;
    } catch (e) {
      print('회원 조회 오류: $e');
      return null;
    }
  }

  static Future<Map<String, dynamic>?> currentMemberDoc() async {
    final user = currentUser;
    if (user == null) return null;
    try {
      final doc = await _firestore.collection('members').doc(user.uid).get();
      if (!doc.exists) return null;
      final data = doc.data() ?? {};
      data['uid'] = doc.id;
      return data;
    } catch (e) {
      print('내 회원 정보 조회 오류: $e');
      return null;
    }
  }

  /// 회원 목록 (관리자용).
  /// [teacherId]가 있으면 해당 강사에게 배정된 회원만 반환한다.
  /// [oldestFirst]가 true면 가입 시각이 오래된 회원부터 반환한다.
  static Future<List<Map<String, dynamic>>> listMembers({
    int limit = 100,
    String? teacherId,
    bool oldestFirst = false,
  }) async {
    try {
      Query query = _firestore.collection('members');
      if (teacherId != null && teacherId.isNotEmpty) {
        query = query.where('teacherId', isEqualTo: teacherId);
      }
      final snapshot = await query.limit(limit).get();

      final list = snapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        data['uid'] = doc.id;
        return data;
      }).toList();

      list.sort((a, b) {
        final aTime = memberCreatedAt(a) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = memberCreatedAt(b) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return oldestFirst ? aTime.compareTo(bTime) : bTime.compareTo(aTime);
      });
      return list;
    } catch (e) {
      print('회원 목록 조회 오류: $e');
      return [];
    }
  }

  static Future<Map<String, dynamic>?> getMember(String uid) async {
    if (uid.isEmpty) return null;
    try {
      final doc = await _firestore.collection('members').doc(uid).get();
      if (!doc.exists) return null;
      final data = Map<String, dynamic>.from(doc.data() ?? {});
      data['uid'] = doc.id;
      return data;
    } catch (e) {
      print('회원 단건 조회 오류: $e');
      return null;
    }
  }

  static DateTime? memberCreatedAt(Map<String, dynamic> member) {
    final raw = member['createdAt'];
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    return null;
  }

  /// 담당 표시는 members.teacherId만 본다. nativeTeacherUid만 있으면 미배정이다.
  static String memberTeacherName(
    Map<String, dynamic> member, {
    Map<String, String> teacherNames = const {},
  }) {
    final id = member['teacherId']?.toString().trim() ?? '';
    if (id.isEmpty) return '';
    final named = teacherNames[id]?.trim() ?? '';
    if (named.isNotEmpty) return named;
    final fallback = member['nativeTeacherName']?.toString().trim() ?? '';
    if (fallback.isNotEmpty) return fallback;
    final cached = OnlineNativeTeacher.findAssigned(accountUid: id);
    final cachedName = cached?.name.trim() ?? '';
    if (cachedName.isNotEmpty) return cachedName;
    return id;
  }

  /// 수강생이 닉네임·프로필 사진을 저장한다. 로그인 이메일은 바꾸지 않는다.
  static Future<String?> updateMemberDisplayProfile({
    required String memberId,
    required String nickname,
    Uint8List? photoBytes,
    String? photoFileName,
  }) async {
    if (memberId.isEmpty) return '로그인 정보가 없습니다.';
    final nicknameError = validateNickname(nickname);
    if (nicknameError != null) return nicknameError;
    try {
      final doc = await _firestore.collection('members').doc(memberId).get();
      if (!doc.exists) return '회원 정보를 찾을 수 없습니다.';
      final data = doc.data() ?? {};
      var photoUrl = data['photoUrl']?.toString() ?? '';
      if (photoBytes != null && photoBytes.isNotEmpty) {
        try {
          photoUrl = await uploadProfilePhoto(
            folder: 'member_photos',
            ownerUid: memberId,
            bytes: photoBytes,
            fileName: photoFileName ?? 'photo.jpg',
          );
        } catch (e) {
          return '사진 업로드에 실패했습니다. ${_uploadErrorMessage(e)}';
        }
      }
      final trimmedNickname = nickname.trim();
      await _firestore.collection('members').doc(memberId).set({
        'nickname': trimmedNickname,
        'photoUrl': photoUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      final user = currentUser;
      if (user != null && user.uid == memberId) {
        final display = trimmedNickname.isNotEmpty
            ? trimmedNickname
            : (data['name']?.toString().trim() ?? '');
        if (display.isNotEmpty) {
          await user.updateDisplayName(display);
        }
      }
      return null;
    } catch (e) {
      print('회원 프로필 저장 오류: $e');
      return '프로필 저장에 실패했습니다.';
    }
  }

  /// 강사/관리자가 닉네임·프로필 사진을 저장한다. 로그인 이메일은 바꾸지 않는다.
  static Future<String?> updateStaffDisplayProfile({
    required String teacherUid,
    required String nickname,
    Uint8List? photoBytes,
    String? photoFileName,
    String? googleMeetUrl,
  }) async {
    if (teacherUid.isEmpty) return '로그인 정보가 없습니다.';
    final nicknameError = validateNickname(nickname);
    if (nicknameError != null) return nicknameError;
    String? meetLink;
    if (googleMeetUrl != null) {
      meetLink = GoogleMeet.normalize(googleMeetUrl);
      if (meetLink == null) return GoogleMeet.invalidMessage;
    }
    try {
      final adminRef = _firestore.collection('admins').doc(teacherUid);
      final adminSnap = await adminRef.get();
      if (!adminSnap.exists) return '강사 계정을 찾을 수 없습니다.';
      final data = adminSnap.data() ?? {};
      var photoUrl = data['photoUrl']?.toString() ?? '';
      if (photoBytes != null && photoBytes.isNotEmpty) {
        try {
          photoUrl = await uploadTeacherPhoto(
            teacherUid: teacherUid,
            bytes: photoBytes,
            fileName: photoFileName ?? 'photo.jpg',
          );
          if (photoUrl.trim().isEmpty) {
            return '사진 업로드에 실패했습니다. 다시 시도해 주세요.';
          }
        } catch (e) {
          return '사진 업로드에 실패했습니다. ${_uploadErrorMessage(e)}';
        }
      }
      final trimmedNickname = nickname.trim();
      await adminRef.set({
        'nickname': trimmedNickname,
        'photoUrl': photoUrl,
        if (meetLink != null) GoogleMeet.field: meetLink,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (meetLink != null) {
        final stored = await GoogleMeet.tryLoad(teacherUid);
        if (stored != null && stored != meetLink) {
          return 'Google Meet 링크를 저장하지 못했습니다. 다시 시도해 주세요.';
        }
        GoogleMeet.rememberLink(teacherUid, meetLink);
      }

      final isOwnerTeacher = docIsOwner(data);
      final profileId = OnlineNativeTeacher.profileIdFor(
        uid: teacherUid,
        isOwner: isOwnerTeacher,
        existing: data['nativeProfileId']?.toString() ?? '',
      );
      try {
        await _upsertNativeProfile(
          teacherUid: teacherUid,
          profileId: profileId,
          name: data['name']?.toString() ?? '',
          email: data['email']?.toString() ?? '',
          nationality: data['nationality']?.toString() ?? '',
          intro: data['intro']?.toString() ?? '',
          photoUrl: photoUrl,
          nickname: trimmedNickname,
          isActive: data['isActive'] != false,
          publicOnly: true,
        );
      } catch (e) {
        print('원어민 프로필 동기화 오류: $e');
      }
      return null;
    } catch (e) {
      print('강사 프로필 저장 오류: $e');
      return '프로필 저장에 실패했습니다. ${_uploadErrorMessage(e)}';
    }
  }

  /// 회원이 본인 휴대폰 번호를 저장한다.
  static Future<String?> updateMemberPhone({
    required String memberId,
    required String phone,
  }) async {
    final error = PhoneUtil.validate(phone);
    if (error != null) return error;
    try {
      await _firestore.collection('members').doc(memberId).set({
        'phone': PhoneUtil.normalize(phone),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return null;
    } catch (e) {
      print('회원 연락처 저장 오류: $e');
      return '연락처 저장에 실패했습니다.';
    }
  }

  /// 강사/관리자가 본인 휴대폰 번호를 저장한다.
  static Future<String?> updateOwnStaffPhone(String phone) async {
    final error = PhoneUtil.validate(phone);
    if (error != null) return error;
    final uid = await currentStaffUid();
    if (uid.isEmpty) return '로그인 정보가 없습니다.';
    try {
      final ref = _firestore.collection('admins').doc(uid);
      final snap = await ref.get();
      if (roleFromDoc(snap.data()) == AdminRole.none) {
        return '강사 계정이 없습니다.';
      }
      await ref.update({
        'phone': PhoneUtil.normalize(phone),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('강사 연락처 저장 오류: $e');
      return '연락처 저장에 실패했습니다.';
    }
  }

  /// 카드 결제로 고른 강사 uid가 수강 문서에만 있으면 회원 teacherId를 채운다.
  /// 강사 화면은 이 값으로 담당 수강생과 연락처를 읽는다.
  /// [teacherUid]가 비어 있으면 메인 관리자 호출에서 전체 수강을 맞춘다.
  static Future<void> syncCardPaidStudents(String teacherUid) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'asia-northeast3')
          .httpsCallable('syncCardPaidStudents');
      await callable.call(<String, dynamic>{
        if (teacherUid.isNotEmpty) 'teacherUid': teacherUid,
      });
    } catch (e) {
      print('카드 결제 수강생 배정 동기화 오류: $e');
    }
  }

  /// 회원을 강사에게 배정하거나 배정을 해제한다. teacherId가 빈 문자열이면 해제.
  /// 수강생 내 강의실이 보는 nativeTeacher* 필드와 수강 배정 문서도 함께 맞춘다.
  /// 메인 관리자만 호출할 수 있다.
  static Future<String?> assignMemberToTeacher({
    required String memberId,
    required String teacherId,
    bool moveConfirmed = true,
  }) async {
    try {
      if (memberId.trim().isEmpty) {
        return '회원 정보가 올바르지 않습니다.';
      }
      if (!await isAdmin()) {
        return '메인 관리자만 강사를 배정할 수 있습니다.';
      }
      String profileId = '';
      String name = '';
      String email = '';
      String nationality = '';
      String intro = '';
      String photoUrl = '';
      if (teacherId.isNotEmpty) {
        final admin = await _firestore.collection('admins').doc(teacherId).get();
        final data = admin.data() ?? {};
        name = data['name']?.toString() ?? '';
        email = data['email']?.toString() ?? '';
        nationality = data['nationality']?.toString() ?? '';
        intro = data['intro']?.toString() ?? '';
        photoUrl = data['photoUrl']?.toString() ?? '';
        var existing = data['nativeProfileId']?.toString() ?? '';
        if (existing.startsWith('native_temp_')) existing = '';
        profileId = OnlineNativeTeacher.profileIdFor(
          uid: teacherId,
          isOwner: docIsOwner(data),
          existing: existing,
        );
        await _upsertNativeProfile(
          teacherUid: teacherId,
          profileId: profileId,
          name: name,
          email: email,
          nationality: nationality,
          intro: intro,
          photoUrl: photoUrl,
          nickname: data['nickname']?.toString() ?? '',
          isActive: data['isActive'] != false,
        );
        OnlineNativeTeacher.cacheAll([
          OnlineNativeTeacher.fromAccountDoc(profileId, {
            'teacherUid': teacherId,
            'name': name,
            'nationality': nationality,
            'intro': intro,
            'photoUrl': photoUrl,
          }),
        ]);
      }

      final teacherFields = <String, dynamic>{
        'teacherId': teacherId,
        'nativeTeacherId': profileId,
        'nativeTeacherName': name,
        'nativeTeacherUid': teacherId,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      await _firestore.collection('members').doc(memberId).set(
            teacherFields,
            SetOptions(merge: true),
          );

      final enrollments = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: memberId)
          .get();
      for (final doc in enrollments.docs) {
        await doc.reference.set({
          'teacherId': teacherId,
          'nativeTeacherId': profileId,
          'nativeTeacherName': name,
          'nativeTeacherUid': teacherId,
          'adminTeacherOverride': false,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      final bookings = await _firestore
          .collection('week_bookings')
          .where('userId', isEqualTo: memberId)
          .get();
      final conducted = await _conductedBookingIds(memberId);
      for (final doc in bookings.docs) {
        final data = doc.data();
        final status = data['status']?.toString() ?? '';
        if (status == 'rejected' ||
            status == 'cancelled' ||
            status == 'applied') {
          continue;
        }
        if (status == 'confirmed' && !moveConfirmed) continue;
        if (_keepConductedLesson(
          bookingId: doc.id,
          data: data,
          conducted: conducted,
          nextTeacherId: teacherId,
        )) {
          await doc.reference.set({
            'adminTeacherOverride': true,
          }, SetOptions(merge: true));
          continue;
        }
        final oldUid = (data['teacherId']?.toString().trim().isNotEmpty == true)
            ? data['teacherId'].toString()
            : (data['nativeTeacherUid']?.toString() ?? '');
        await doc.reference.set({
          'teacherId': teacherId,
          'nativeTeacherId': profileId,
          'nativeTeacherName': name,
          'nativeTeacherUid': teacherId,
          'assignedTeacherUid': teacherId,
          'assignedTeacherName': name,
          'rosterTeacherId': teacherId,
          'isSubstitute': false,
          'adminTeacherOverride': false,
          'teacherChangeRequestId': FieldValue.delete(),
          'teacherChangeProposedTime': FieldValue.delete(),
          'teacherChangeReason': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        try {
          await _moveOccupiedSlot(
            data: data,
            fromUid: oldUid,
            toUid: teacherId,
            bookingId: doc.id,
            userId: memberId,
          );
        } catch (e) {
          // 회원·수강 배정은 이미 저장됐다. 점유 칸 이동 실패로 전체를 되돌리지 않는다.
          print('배정 후 점유 칸 이동 오류: $e');
        }
        await _retargetLessonRecords(
          bookingId: doc.id,
          sessionId: data['sessionId']?.toString() ?? '',
          teacherId: teacherId,
          teacherName: name,
        );
      }
      if (moveConfirmed) {
        final sessions = await _firestore
            .collection('online_sessions')
            .where('userId', isEqualTo: memberId)
            .get();
        for (final doc in sessions.docs) {
          final data = doc.data();
          if (data['cancelled'] == true) continue;
          final status = data['status']?.toString() ?? '';
          if (status == 'cancelled') continue;
          if (_sessionStaysWithPreviousTeacher(doc.id, data, conducted, teacherId)) {
            continue;
          }
          await doc.reference.set({
            'teacherId': teacherId,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      }
      return null;
    } catch (e) {
      print('회원-강사 배정 오류: $e');
      return '회원 배정에 실패했습니다.';
    }
  }

  static bool _sessionAlreadyConducted(Map<String, dynamic> session) {
    if (session['endedAt'] != null) return true;
    if (session['startedAt'] != null) return true;
    return session['isLive'] == true;
  }

  static DateTime? _bookingStartOf(Map<String, dynamic> data) {
    final dateRaw = data['date'];
    final time = data['time']?.toString() ?? '';
    if (dateRaw is! Timestamp || time.isEmpty) return null;
    final local = dateRaw.toDate();
    final parts = time.trim().split(':');
    final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '');
    if (hour == null) return null;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return DateTime(local.year, local.month, local.day, hour, minute);
  }

  /// 이미 진행된 회차. 강사를 바꿔도 원래 강사에게 남긴다.
  static Future<Set<String>> conductedBookingIds(String userId) =>
      _conductedBookingIds(userId);

  static Future<Set<String>> _conductedBookingIds(String userId) async {
    final conducted = <String>{};
    if (userId.isEmpty) return conducted;
    final bookings = await _firestore
        .collection('week_bookings')
        .where('userId', isEqualTo: userId)
        .get();
    final sessions = await _firestore
        .collection('online_sessions')
        .where('userId', isEqualTo: userId)
        .get();
    final sessionById = <String, Map<String, dynamic>>{};
    final sessionByBooking = <String, Map<String, dynamic>>{};
    for (final doc in sessions.docs) {
      final data = doc.data();
      sessionById[doc.id] = data;
      final bookingId = data['bookingId']?.toString() ?? '';
      if (bookingId.isNotEmpty) sessionByBooking[bookingId] = data;
    }
    final rated = <String>{};
    try {
      final ratings = await _firestore
          .collection('lesson_ratings')
          .where('userId', isEqualTo: userId)
          .get();
      for (final doc in ratings.docs) {
        rated.add(doc.id);
        final bookingId = doc.data()['bookingId']?.toString() ?? '';
        if (bookingId.isNotEmpty) rated.add(bookingId);
      }
    } catch (e) {
      print('진행 회차 별점 조회 오류: $e');
    }
    final feedbacks = <String>{};
    try {
      final notes = await _firestore
          .collection('lesson_feedbacks')
          .where('userId', isEqualTo: userId)
          .get();
      for (final doc in notes.docs) {
        final content = doc.data()['content']?.toString().trim() ?? '';
        if (content.isEmpty) continue;
        feedbacks.add(doc.id);
        final bookingId = doc.data()['bookingId']?.toString() ?? '';
        if (bookingId.isNotEmpty) feedbacks.add(bookingId);
      }
    } catch (e) {
      print('진행 회차 피드백 조회 오류: $e');
    }
    final completedByCourse = <String, int>{};
    try {
      final enrollments = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: userId)
          .get();
      for (final doc in enrollments.docs) {
        final data = doc.data();
        if (data['isActive'] == false) continue;
        final courseId = data['courseId']?.toString() ?? '';
        final raw = data['completedSessions'];
        final completed = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
        final previous = completedByCourse[courseId] ?? 0;
        if (completed > previous) completedByCourse[courseId] = completed;
      }
    } catch (e) {
      print('진행 회차 수강 조회 오류: $e');
    }

    final now = DateTime.now();
    for (final doc in bookings.docs) {
      final data = doc.data();
      final status = data['status']?.toString() ?? '';
      if (status == 'cancelled' ||
          status == 'rejected' ||
          status == 'applied') {
        continue;
      }
      final sessionId = data['sessionId']?.toString() ?? '';
      final session = sessionByBooking[doc.id] ??
          (sessionId.isNotEmpty ? sessionById[sessionId] : null) ??
          sessionById['booking_${doc.id}'];
      if (session != null && _sessionAlreadyConducted(session)) {
        conducted.add(doc.id);
        continue;
      }
      if (rated.contains(doc.id) || feedbacks.contains(doc.id)) {
        conducted.add(doc.id);
        continue;
      }
      if (status != 'confirmed') continue;
      final start = _bookingStartOf(data);
      if (start != null && !now.isBefore(start)) {
        conducted.add(doc.id);
        continue;
      }
      final courseId = data['courseId']?.toString() ?? '';
      final rawWeek = data['weekNumber'];
      final week = rawWeek is num ? rawWeek.toInt() : int.tryParse('$rawWeek') ?? 0;
      final completed = completedByCourse[courseId] ?? 0;
      if (week > 0 && completed > 0 && week <= completed) {
        conducted.add(doc.id);
      }
    }
    return conducted;
  }

  static String _bookingTeacherUid(Map<String, dynamic> data) {
    final teacherId = data['teacherId']?.toString().trim() ?? '';
    if (teacherId.isNotEmpty) return teacherId;
    final native = data['nativeTeacherUid']?.toString().trim() ?? '';
    if (native.isNotEmpty) return native;
    return data['assignedTeacherUid']?.toString().trim() ?? '';
  }

  static bool _keepConductedLesson({
    required String bookingId,
    required Map<String, dynamic> data,
    required Set<String> conducted,
    required String nextTeacherId,
  }) {
    if (!conducted.contains(bookingId)) return false;
    final current = _bookingTeacherUid(data);
    return current.isNotEmpty && current != nextTeacherId;
  }

  static bool _sessionStaysWithPreviousTeacher(
    String sessionId,
    Map<String, dynamic> session,
    Set<String> conducted,
    String nextTeacherId,
  ) {
    final current = session['teacherId']?.toString().trim() ?? '';
    if (current.isEmpty || current == nextTeacherId) return false;
    if (_sessionAlreadyConducted(session)) return true;
    final bookingId = session['bookingId']?.toString() ?? '';
    if (bookingId.isNotEmpty && conducted.contains(bookingId)) return true;
    if (sessionId.startsWith('booking_') &&
        conducted.contains(sessionId.substring('booking_'.length))) {
      return true;
    }
    final scheduled = session['scheduledAt'];
    if (scheduled is Timestamp && !DateTime.now().isBefore(scheduled.toDate())) {
      return true;
    }
    return false;
  }

  static Future<void> _retargetLessonRecords({
    required String bookingId,
    required String sessionId,
    required String teacherId,
    required String teacherName,
  }) async {
    final sessionIds = <String>{
      if (sessionId.isNotEmpty) sessionId,
    };
    try {
      final sessions = await _firestore
          .collection('online_sessions')
          .where('bookingId', isEqualTo: bookingId)
          .get();
      for (final doc in sessions.docs) {
        sessionIds.add(doc.id);
      }
    } catch (e) {
      print('회차 조회 오류: $e');
    }
    for (final id in sessionIds) {
      try {
        final ref = _firestore.collection('online_sessions').doc(id);
        final snap = await ref.get();
        if (!snap.exists) continue;
        await ref.set({
          'teacherId': teacherId,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (e) {
        print('회차 강사 교체 오류: $e');
      }
    }
    for (final name in const ['lesson_ratings', 'lesson_feedbacks']) {
      try {
        final ref = _firestore.collection(name).doc(bookingId);
        final snap = await ref.get();
        if (!snap.exists) continue;
        await ref.set({
          'teacherId': teacherId,
          'teacherName': teacherName,
          'rosterTeacherId': teacherId,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (e) {
        print('수업 기록 강사 교체 오류($name): $e');
      }
    }
  }

  static Future<({String profileId, String name})> _teacherIdentity(
      String teacherId) async {
    final admin = await _firestore.collection('admins').doc(teacherId).get();
    final data = admin.data() ?? {};
    final name = data['name']?.toString() ?? '';
    var existing = data['nativeProfileId']?.toString() ?? '';
    if (existing.startsWith('native_temp_')) existing = '';
    final profileId = OnlineNativeTeacher.profileIdFor(
      uid: teacherId,
      isOwner: docIsOwner(data),
      existing: existing,
    );
    await _upsertNativeProfile(
      teacherUid: teacherId,
      profileId: profileId,
      name: name,
      email: data['email']?.toString() ?? '',
      nationality: data['nationality']?.toString() ?? '',
      intro: data['intro']?.toString() ?? '',
      photoUrl: data['photoUrl']?.toString() ?? '',
      nickname: data['nickname']?.toString() ?? '',
      isActive: data['isActive'] != false,
    );
    OnlineNativeTeacher.cacheAll([
      OnlineNativeTeacher.fromAccountDoc(profileId, {
        'teacherUid': teacherId,
        'name': name,
        'nationality': data['nationality']?.toString() ?? '',
        'intro': data['intro']?.toString() ?? '',
        'photoUrl': data['photoUrl']?.toString() ?? '',
      }),
    ]);
    return (profileId: profileId, name: name);
  }

  /// 메인 관리자가 한 수강 배정의 강사를 바꾼다.
  /// [bookingIds]가 비어 있으면 그 프로그램의 모든 회차를 옮긴다.
  /// 지난 수업, 확정 수업도 막지 않는다.
  static Future<AdminTeacherReplaceResult> replaceEnrollmentTeacher({
    required String enrollmentId,
    required String teacherId,
    Set<String> bookingIds = const {},
  }) async {
    if (!await isAdmin()) {
      return const AdminTeacherReplaceResult(
        error: '메인 관리자만 강사를 교체할 수 있습니다.',
      );
    }
    if (enrollmentId.isEmpty || teacherId.isEmpty) {
      return const AdminTeacherReplaceResult(
        error: '교체할 강사를 선택해 주세요.',
      );
    }
    try {
      final enrollmentRef = _firestore.collection('enrollments').doc(enrollmentId);
      final enrollment = await enrollmentRef.get();
      if (!enrollment.exists) {
        return const AdminTeacherReplaceResult(
          error: '수강 배정 정보를 찾을 수 없습니다.',
        );
      }
      final enrollmentData = enrollment.data() ?? {};
      final userId = enrollmentData['userId']?.toString() ?? '';
      final courseId = enrollmentData['courseId']?.toString() ?? '';
      final identity = await _teacherIdentity(teacherId);
      final teacherFields = <String, dynamic>{
        'teacherId': teacherId,
        'nativeTeacherId': identity.profileId,
        'nativeTeacherName': identity.name,
        'nativeTeacherUid': teacherId,
        'assignedTeacherUid': teacherId,
        'assignedTeacherName': identity.name,
        'rosterTeacherId': teacherId,
        'isSubstitute': false,
        'adminTeacherOverride': true,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final allLessons = bookingIds.isEmpty;
      if (allLessons) {
        await enrollmentRef.set({
          'teacherId': teacherId,
          'nativeTeacherId': identity.profileId,
          'nativeTeacherName': identity.name,
          'nativeTeacherUid': teacherId,
          'adminTeacherOverride': true,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      final bookings = await _firestore
          .collection('week_bookings')
          .where('userId', isEqualTo: userId)
          .get();
      final conducted = await _conductedBookingIds(userId);
      var moved = 0;
      var conflicts = 0;
      var kept = 0;
      for (final doc in bookings.docs) {
        final data = doc.data();
        if ((data['courseId']?.toString() ?? '') != courseId) continue;
        final linkedEnrollment = data['enrollmentId']?.toString() ?? '';
        if (linkedEnrollment.isNotEmpty && linkedEnrollment != enrollmentId) {
          continue;
        }
        final status = data['status']?.toString() ?? '';
        if (status == 'cancelled' ||
            status == 'rejected' ||
            status == 'applied') {
          continue;
        }
        if (!allLessons && !bookingIds.contains(doc.id)) continue;
        if (_keepConductedLesson(
          bookingId: doc.id,
          data: data,
          conducted: conducted,
          nextTeacherId: teacherId,
        )) {
          await doc.reference.set({
            'adminTeacherOverride': true,
          }, SetOptions(merge: true));
          kept++;
          continue;
        }
        final oldUid = (data['teacherId']?.toString().trim().isNotEmpty == true)
            ? data['teacherId'].toString()
            : (data['nativeTeacherUid']?.toString() ?? '');
        await doc.reference.set({
          ...teacherFields,
          'teacherChangeRequestId': FieldValue.delete(),
          'teacherChangeProposedTime': FieldValue.delete(),
          'teacherChangeReason': FieldValue.delete(),
        }, SetOptions(merge: true));
        moved++;
        final conflict = await _moveOccupiedSlot(
          data: data,
          fromUid: oldUid,
          toUid: teacherId,
          bookingId: doc.id,
          userId: userId,
        );
        if (conflict) conflicts++;
        await _retargetLessonRecords(
          bookingId: doc.id,
          sessionId: data['sessionId']?.toString() ?? '',
          teacherId: teacherId,
          teacherName: identity.name,
        );
      }

      if (allLessons) {
        final sessions = await _firestore
            .collection('online_sessions')
            .where('userId', isEqualTo: userId)
            .get();
        for (final doc in sessions.docs) {
          final data = doc.data();
          if ((data['courseId']?.toString() ?? '') != courseId) continue;
          if (data['cancelled'] == true) continue;
          if (_sessionStaysWithPreviousTeacher(
              doc.id, data, conducted, teacherId)) {
            continue;
          }
          await doc.reference.set({
            'teacherId': teacherId,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      }
      return AdminTeacherReplaceResult(
        moved: moved,
        conflicts: conflicts,
        kept: kept,
      );
    } catch (e) {
      print('강사 교체 오류: $e');
      return const AdminTeacherReplaceResult(
        error: '강사를 교체하지 못했습니다.',
      );
    }
  }

  /// 메인 관리자가 수업 한 회차의 강사를 바꾼다.
  static Future<AdminTeacherReplaceResult> replaceBookingTeacher({
    required String bookingId,
    required String teacherId,
  }) async {
    if (!await isAdmin()) {
      return const AdminTeacherReplaceResult(
        error: '메인 관리자만 강사를 교체할 수 있습니다.',
      );
    }
    if (bookingId.isEmpty || teacherId.isEmpty) {
      return const AdminTeacherReplaceResult(
        error: '교체할 강사를 선택해 주세요.',
      );
    }
    try {
      final ref = _firestore.collection('week_bookings').doc(bookingId);
      final snap = await ref.get();
      if (!snap.exists) {
        return const AdminTeacherReplaceResult(
          error: '수업을 찾을 수 없습니다.',
        );
      }
      final data = snap.data() ?? {};
      final status = data['status']?.toString() ?? '';
      if (status == 'cancelled' ||
          status == 'rejected' ||
          status == 'applied') {
        return const AdminTeacherReplaceResult(
          error: '취소된 수업의 강사는 교체할 수 없습니다.',
        );
      }
      final conducted =
          await _conductedBookingIds(data['userId']?.toString() ?? '');
      if (_keepConductedLesson(
        bookingId: bookingId,
        data: data,
        conducted: conducted,
        nextTeacherId: teacherId,
      )) {
        return const AdminTeacherReplaceResult(
          error: '이미 진행된 회차는 진행한 강사에게 남습니다.',
          kept: 1,
        );
      }
      final identity = await _teacherIdentity(teacherId);
      final oldUid = (data['teacherId']?.toString().trim().isNotEmpty == true)
          ? data['teacherId'].toString()
          : (data['nativeTeacherUid']?.toString() ?? '');
      await ref.set({
        'teacherId': teacherId,
        'nativeTeacherId': identity.profileId,
        'nativeTeacherName': identity.name,
        'nativeTeacherUid': teacherId,
        'assignedTeacherUid': teacherId,
        'assignedTeacherName': identity.name,
        'rosterTeacherId': teacherId,
        'isSubstitute': false,
        'adminTeacherOverride': true,
        'teacherChangeRequestId': FieldValue.delete(),
        'teacherChangeProposedTime': FieldValue.delete(),
        'teacherChangeReason': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      final conflict = await _moveOccupiedSlot(
        data: data,
        fromUid: oldUid,
        toUid: teacherId,
        bookingId: bookingId,
        userId: data['userId']?.toString() ?? '',
      );
      await _retargetLessonRecords(
        bookingId: bookingId,
        sessionId: data['sessionId']?.toString() ?? '',
        teacherId: teacherId,
        teacherName: identity.name,
      );
      return AdminTeacherReplaceResult(
        moved: 1,
        conflicts: conflict ? 1 : 0,
      );
    } catch (e) {
      print('회차 강사 교체 오류: $e');
      return const AdminTeacherReplaceResult(
        error: '강사를 교체하지 못했습니다.',
      );
    }
  }

  /// 수강생이 메인 원어민 강사를 바꾼다.
  /// 회원·수강 문서를 갱신하고, 아직 시작 전인 본인 예약도 새 강사로 옮긴다.
  static Future<String?> setMyMainTeacher(OnlineNativeTeacher teacher) async {
    final user = currentUser;
    if (user == null) return '로그인이 필요합니다.';
    final uid = teacher.accountUid.trim();
    final profileId = teacher.id.trim();
    final name = teacher.name.trim();
    if (uid.isEmpty || profileId.isEmpty || name.isEmpty) {
      return '이 강사로는 메인 강사를 바꿀 수 없습니다.';
    }
    final fields = <String, dynamic>{
      'teacherId': uid,
      'nativeTeacherId': profileId,
      'nativeTeacherName': name,
      'nativeTeacherUid': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    try {
      await _firestore.collection('members').doc(user.uid).set(
            fields,
            SetOptions(merge: true),
          );
      final enrollments = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: user.uid)
          .get();
      for (final doc in enrollments.docs) {
        final plan = doc.data()['plan']?.toString() ?? '';
        if (plan == 'lecture') continue;
        await doc.reference.set(fields, SetOptions(merge: true));
      }
      await retargetUpcomingBookingsToMainTeacher(
        teacherUid: uid,
        profileId: profileId,
        teacherName: name,
        respectAdminOverride: false,
      );
      return null;
    } catch (e) {
      print('메인 강사 변경 오류: $e');
      return '메인 강사를 바꾸지 못했습니다.';
    }
  }

  /// 회원 문서의 메인 강사를 수강·예약에 맞춘다.
  /// 화면에는 Agnes인데 예약만 Mia로 남은 경우를 고친다.
  static Future<void> syncMainTeacherAssignments({String? userId}) async {
    final uid = (userId ?? currentUser?.uid ?? '').trim();
    if (uid.isEmpty) return;
    try {
      final member = await _firestore.collection('members').doc(uid).get();
      final data = member.data() ?? {};
      final toUid = (data['nativeTeacherUid'] ?? data['teacherId'] ?? '')
          .toString()
          .trim();
      final toProfile = (data['nativeTeacherId'] ?? '').toString().trim();
      final toName = (data['nativeTeacherName'] ?? '').toString().trim();
      if (toUid.isEmpty || toProfile.isEmpty || toName.isEmpty) return;

      final fields = <String, dynamic>{
        'teacherId': toUid,
        'nativeTeacherId': toProfile,
        'nativeTeacherName': toName,
        'nativeTeacherUid': toUid,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      final enrollments = await _firestore
          .collection('enrollments')
          .where('userId', isEqualTo: uid)
          .get();
      for (final doc in enrollments.docs) {
        final plan = doc.data()['plan']?.toString() ?? '';
        if (plan == 'lecture') continue;
        if (doc.data()['adminTeacherOverride'] == true) continue;
        final current =
            (doc.data()['nativeTeacherUid'] ?? doc.data()['teacherId'] ?? '')
                .toString()
                .trim();
        if (current == toUid &&
            (doc.data()['nativeTeacherName']?.toString() ?? '') == toName) {
          continue;
        }
        await doc.reference.set(fields, SetOptions(merge: true));
      }
      await retargetUpcomingBookingsToMainTeacher(
        teacherUid: toUid,
        profileId: toProfile,
        teacherName: toName,
        userId: uid,
      );
    } catch (e) {
      print('메인 강사 동기화 오류: $e');
    }
  }

  /// 이미 메인 강사를 바꾼 뒤에도, 아직 수업이 안 끝난 예약을 담당 강사에 맞춘다.
  /// 대체(코티처) 예약·별점까지 끝난 회차는 건드리지 않는다.
  static Future<void> retargetUpcomingBookingsToMainTeacher({
    required String teacherUid,
    required String profileId,
    required String teacherName,
    String? userId,
    bool respectAdminOverride = true,
  }) async {
    final uid = (userId ?? currentUser?.uid ?? '').trim();
    final toUid = teacherUid.trim();
    final toProfile = profileId.trim();
    final toName = teacherName.trim();
    if (uid.isEmpty || toUid.isEmpty || toProfile.isEmpty || toName.isEmpty) {
      return;
    }
    final now = DateTime.now();
    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await _firestore
          .collection('week_bookings')
          .where('userId', isEqualTo: uid)
          .where('status', whereIn: ['pending', 'confirmed'])
          .get();
    } catch (e) {
      print('메인 강사 예약 조회 오류: $e');
      return;
    }

    Set<String> conducted = const {};
    try {
      conducted = await _conductedBookingIds(uid);
    } catch (e) {
      print('진행 회차 확인 오류: $e');
    }

    for (final doc in snap.docs) {
      final data = doc.data();
      if (data['isSubstitute'] == true) continue;
      if (respectAdminOverride && data['adminTeacherOverride'] == true) {
        continue;
      }
      if (_keepConductedLesson(
        bookingId: doc.id,
        data: data,
        conducted: conducted,
        nextTeacherId: toUid,
      )) {
        continue;
      }
      final fromUid = (data['teacherId'] ?? data['nativeTeacherUid'] ?? '')
          .toString()
          .trim();
      final fromName = (data['nativeTeacherName'] ??
              data['assignedTeacherName'] ??
              '')
          .toString()
          .trim();
      // uid·이름 둘 다 메인 강사와 같으면 건드리지 않는다.
      if (fromUid == toUid && fromName == toName) continue;
      if (fromUid.isEmpty && fromName.isEmpty) continue;

      DateTime? day;
      final dateRaw = data['date'];
      if (dateRaw is Timestamp) {
        final local = dateRaw.toDate();
        day = DateTime(local.year, local.month, local.day);
      }
      final time = data['time']?.toString() ?? '';
      if (day == null || time.isEmpty) continue;
      final parts = time.trim().split(':');
      final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '');
      if (hour == null) continue;
      final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final start = DateTime(day.year, day.month, day.day, hour, minute);
      final lessonMinutes = (() {
        final raw = data['lessonMinutes'];
        if (raw is int && raw > 0) return raw >= 30 ? 30 : 20;
        if (raw is num && raw > 0) return raw >= 30 ? 30 : 20;
        final courseId = data['courseId']?.toString() ?? '';
        if (courseId.startsWith('junior_')) return 30;
        return 20;
      })();
      final classEnd = start.add(Duration(minutes: lessonMinutes));
      // 수업 시각이 완전히 지난 회차는 점유만 옮기지 않고, 표시 강사 이름은 맞춘다.
      final classStillOpen = classEnd.isAfter(now);

      DocumentSnapshot<Map<String, dynamic>>? ratingSnap;
      try {
        ratingSnap =
            await _firestore.collection('lesson_ratings').doc(doc.id).get();
      } catch (_) {}

      // 별점이 끝나도 예약 카드 강사 이름은 메인 강사에 맞춘다.
      // (이전이 rated면 통째로 건너뛰어 Mia가 남는 문제가 있었다.)

      final y = day.year.toString().padLeft(4, '0');
      final m = day.month.toString().padLeft(2, '0');
      final d = day.day.toString().padLeft(2, '0');
      final dateKey = '$y-$m-$d';
      final targetOccId = '${toUid}_${dateKey}_${time.replaceAll(':', '')}';
      var slotFree = true;
      if (classStillOpen && fromUid != toUid) {
        try {
          final taken = await _firestore
              .collection('teacher_occupied_slots')
              .doc(targetOccId)
              .get();
          if (taken.exists) {
            final other = taken.data()?['bookingId']?.toString() ?? '';
            if (other.isNotEmpty && other != doc.id) slotFree = false;
          }
        } catch (_) {}
      }

      final patch = <String, dynamic>{
        'teacherId': toUid,
        'nativeTeacherId': toProfile,
        'nativeTeacherName': toName,
        'nativeTeacherUid': toUid,
        'assignedTeacherUid': toUid,
        'assignedTeacherName': toName,
        'rosterTeacherId': toUid,
        'isSubstitute': false,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      try {
        await doc.reference.update(patch);
        if (classStillOpen && slotFree && fromUid.isNotEmpty && fromUid != toUid) {
          await _moveOccupiedSlot(
            data: data,
            fromUid: fromUid,
            toUid: toUid,
            bookingId: doc.id,
            userId: uid,
          );
        }
        // 아직 안 낸 별점 문서의 강사도 메인 강사에 맞춘다.
        if (ratingSnap != null && ratingSnap.exists) {
          final status = ratingSnap.data()?['status']?.toString() ?? '';
          if (status == 'pending' || status == 'awaiting_feedback') {
            await ratingSnap.reference.update({
              'teacherId': toUid,
              'teacherName': toName,
              'rosterTeacherId': toUid,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        }
      } catch (e) {
        print('메인 강사 예약 이전 오류(${doc.id}): $e');
      }
    }
  }

  // 로그아웃
  static Future<void> signOut() async {
    try {
      await _auth.signOut();
      await _clearAdminPrefs();
    } catch (e) {
      print('로그아웃 오류: $e');
    }
  }

  static Future<void> _clearAdminPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('isAdminLoggedIn');
    await prefs.remove('adminEmail');
    await prefs.remove('adminName');
    await prefs.remove('adminRole');
    await prefs.remove('adminUid');
  }

  static bool isOwnerEmail(String? email) =>
      (email ?? '').trim().toLowerCase() == ownerEmail;

  /// role 이 없거나 teacher 가 아니면 메인 관리자로 보지 않는다.
  /// 수강생 문서가 admins 에 섞여도 관리 화면이 열리지 않게 한다.
  static bool docIsOwner(Map? data) {
    if (isOwnerEmail(data?['email']?.toString())) return true;
    return data?['role']?.toString() == 'owner';
  }

  static AdminRole roleFromDoc(Map? data, {String? email}) {
    if (isOwnerEmail(email) || isOwnerEmail(data?['email']?.toString())) {
      return AdminRole.owner;
    }
    if (data == null || data['isActive'] == false) return AdminRole.none;
    switch (data['role']?.toString()) {
      case 'owner':
        return AdminRole.owner;
      case 'teacher':
        return AdminRole.teacher;
      default:
        return AdminRole.none;
    }
  }

  /// 메인 관리자(소유자)인지 — 학원 갤러리/공지/FAQ 와 온라인 전체 관리.
  /// Firebase Auth 세션이 있어야 한다. prefs-only 로그인은 인정하지 않는다.
  static Future<bool> isAdmin() async =>
      (await getAdminRole()) == AdminRole.owner;

  /// 메인 관리자 또는 서브 강사인지 — 온라인 프로그램 허브 접근용.
  static Future<bool> isStaff() async {
    final role = await getAdminRole();
    return role == AdminRole.owner || role == AdminRole.teacher;
  }

  static Future<bool> isTeacher() async =>
      (await getAdminRole()) == AdminRole.teacher;

  /// Firebase 로그인 상태가 바뀔 때마다 역할을 다시 읽는다.
  /// 학원 갤러리처럼 로그인 전에 열린 페이지가 버튼을 갱신할 때 사용.
  static StreamSubscription<User?> listenRole(
      void Function(AdminRole role) onRole) {
    Future<void> emit() async => onRole(await getAdminRole());
    unawaited(emit());
    return authStateChanges.listen((_) => unawaited(emit()));
  }

  static Future<AdminRole> getAdminRole() async {
    try {
      final user = currentUser;
      if (user == null) {
        // Firestore 쓰기는 request.auth 가 필요하다.
        // 예전에 남긴 SharedPreferences 세션만으로는 owner 가 아니다.
        return AdminRole.none;
      }

      // 학원/온라인 메인 관리자 이메일은 항상 owner.
      // 강사 등록 과정에서 role 이 teacher 로 덮여도 갤러리 쓰기가 막히지 않게 한다.
      if (isOwnerEmail(user.email)) {
        await _persistResolvedRole(AdminRole.owner, user);
        return AdminRole.owner;
      }

      final adminDoc =
          await _firestore.collection('admins').doc(user.uid).get();
      if (adminDoc.exists) {
        final resolved = roleFromDoc(adminDoc.data());
        if (resolved == AdminRole.none) {
          await _clearAdminPrefs();
          return AdminRole.none;
        }
        await _persistResolvedRole(resolved, user);
        return resolved;
      }

      await _clearAdminPrefs();
      return AdminRole.none;
    } catch (e) {
      print('관리자 역할 확인 오류: $e');
      return AdminRole.none;
    }
  }

  static Future<void> _persistResolvedRole(AdminRole role, User user) async {
    await saveAdminSession(
      user.email ?? '',
      role: role,
      uid: user.uid,
    );
  }

  /// 현재 스태프 세션의 uid (강사 필터용).
  static Future<String?> getStaffUid() async {
    final uid = currentUser?.uid;
    if (uid != null && uid.isNotEmpty) return uid;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('adminUid');
    if (saved != null && saved.isNotEmpty) return saved;
    return null;
  }

  // 관리자 등록 (최초 설정용)
  static Future<bool> registerAdmin(
      String email, String password, String name) async {
    try {
      UserCredential result = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (result.user != null) {
        await _firestore.collection('admins').doc(result.user!.uid).set({
          'email': email,
          'name': name,
          'role': 'owner',
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
        });

        return true;
      }
      return false;
    } catch (e) {
      print('관리자 등록 오류: $e');
      return false;
    }
  }

  /// 서브 강사 계정 생성.
  /// 메인 관리자 세션을 유지하기 위해 보조 Firebase 앱으로 Auth 계정을 만든다.
  static String bankLabel(Map<String, dynamic>? data) {
    final bank = data?['bankName']?.toString().trim() ?? '';
    final account = data?['bankAccount']?.toString().trim() ?? '';
    final holder = data?['accountHolder']?.toString().trim() ?? '';
    if (bank.isEmpty && account.isEmpty) return '';
    return [
      if (bank.isNotEmpty) bank,
      if (account.isNotEmpty) account,
      if (holder.isNotEmpty) '예금주 $holder',
    ].join(' · ');
  }

  static Future<String?> registerTeacher({
    required String email,
    required String password,
    required String name,
    String nickname = '',
    String phone = '',
    String nationality = '',
    String intro = '',
    String bankName = '',
    String bankAccount = '',
    String accountHolder = '',
    int lessonFeeWon = defaultLessonFeeWon,
    int lessonFee30Won = defaultLessonFee30Won,
    Uint8List? photoBytes,
    String? photoFileName,
  }) async {
    FirebaseApp? secondaryApp;
    try {
      if (email.trim().toLowerCase() == ownerEmail) {
        return '메인 관리자 이메일로는 강사를 등록할 수 없습니다.';
      }
      if (password.trim().length < 6) {
        return '비밀번호는 6자 이상으로 설정해주세요.';
      }
      final phoneError = PhoneUtil.validate(phone);
      if (phoneError != null) return phoneError;
      final nicknameError = validateNickname(nickname);
      if (nicknameError != null) return nicknameError;

      secondaryApp = await Firebase.initializeApp(
        name: 'TeacherRegistration',
        options: DefaultFirebaseOptions.currentPlatform,
      );
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      final result = await secondaryAuth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );

      final user = result.user;
      if (user == null) return '강사 계정 생성에 실패했습니다.';

      final trimmedNickname = nickname.trim();
      await user.updateDisplayName(
        trimmedNickname.isNotEmpty ? trimmedNickname : name.trim(),
      );

      String photoUrl = '';
      String? photoError;
      if (photoBytes != null && photoBytes.isNotEmpty) {
        try {
          photoUrl = await uploadTeacherPhoto(
            teacherUid: user.uid,
            bytes: photoBytes,
            fileName: photoFileName ?? 'photo.jpg',
          );
        } catch (e) {
          photoError = _uploadErrorMessage(e);
        }
      }

      final profileId = OnlineNativeTeacher.profileIdFor(
        uid: user.uid,
        isOwner: false,
      );

      // Firestore 쓰기는 기본 앱(메인 관리자) 인증으로 수행된다.
      await _firestore.collection('admins').doc(user.uid).set({
        'email': email.trim(),
        'name': name.trim(),
        'nickname': trimmedNickname,
        'phone': PhoneUtil.normalize(phone),
        'nationality': nationality.trim(),
        'intro': intro.trim(),
        'photoUrl': photoUrl,
        'nativeProfileId': profileId,
        'role': 'teacher',
        'isActive': true,
        'lessonFeeWon': lessonFeeWon < 0 ? defaultLessonFeeWon : lessonFeeWon,
        'lessonFee20Won': lessonFeeWon < 0 ? defaultLessonFeeWon : lessonFeeWon,
        'lessonFee30Won':
            lessonFee30Won < 0 ? defaultLessonFee30Won : lessonFee30Won,
        'bookingOffer': TeacherBookingOffer.both,
        'selectableAtCheckout': true,
        'acceptsCoTeaching': true,
        'hasLoginPassword': true,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await _saveBankAccount(
        teacherUid: user.uid,
        bankName: bankName,
        bankAccount: bankAccount,
        accountHolder: accountHolder,
      );

      try {
        await _upsertNativeProfile(
          teacherUid: user.uid,
          profileId: profileId,
          name: name.trim(),
          email: email.trim(),
          nationality: nationality.trim(),
          intro: intro.trim(),
          photoUrl: photoUrl,
          nickname: trimmedNickname,
          isActive: true,
          bookingOffer: TeacherBookingOffer.both,
        );
      } catch (e) {
        print('원어민 프로필 동기화 오류: $e');
      }

      await secondaryAuth.signOut();
      if (photoError != null) {
        return '강사는 등록됐지만 사진을 올리지 못했습니다. $photoError '
            '목록의 수정에서 다시 올려 주세요.';
      }
      return null;
    } on FirebaseAuthException catch (e) {
      print('강사 등록 Auth 오류: $e');
      switch (e.code) {
        case 'email-already-in-use':
          return '이미 사용 중인 이메일입니다.';
        case 'invalid-email':
          return '이메일 형식이 올바르지 않습니다.';
        case 'weak-password':
          return '비밀번호는 6자 이상으로 설정해주세요.';
        default:
          return '강사 등록에 실패했습니다. (${e.code})';
      }
    } catch (e) {
      print('강사 등록 오류: $e');
      return '강사 등록 중 오류가 발생했습니다.';
    } finally {
      if (secondaryApp != null) {
        // 웹에서 delete() 대기를 하면 등록은 됐는데 실패 알림이 난다.
        unawaited(secondaryApp.delete());
      }
    }
  }

  /// 강사 목록 (메인 관리자용). 메인 관리자 본인도 강사로 포함한다.
  /// 예전 로그인으로 남은 owner 문서가 있어도 하나만 보여 준다.
  static Future<List<Map<String, dynamic>>> listTeachers() async {
    try {
      final snapshot = await _firestore.collection('admins').get();

      final owners = <Map<String, dynamic>>[];
      final teachers = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final data = Map<String, dynamic>.from(doc.data());
        data['uid'] = doc.id;
        if (data['role']?.toString() == 'teacher') {
          teachers.add(data);
        } else {
          owners.add(data);
        }
      }

      final owner = _pickOwnerRecord(owners);
      final list = <Map<String, dynamic>>[
        if (owner != null) owner,
        ...teachers,
      ];
      list.sort((a, b) {
        final aOwner = docIsOwner(a);
        final bOwner = docIsOwner(b);
        if (aOwner && !bOwner) return -1;
        if (!aOwner && bOwner) return 1;
        final aName = a['name']?.toString() ?? '';
        final bName = b['name']?.toString() ?? '';
        return aName.compareTo(bName);
      });
      await _mergeBankAccounts(list);
      for (final teacher in list) {
        final photo = teacher['photoUrl']?.toString() ?? '';
        if (TeacherPhotoStore.isRef(photo)) {
          unawaited(TeacherPhotoStore.loadBytes(photo));
        }
      }
      return list;
    } catch (e) {
      print('강사 목록 조회 오류: $e');
      return [];
    }
  }

  static Map<String, dynamic>? _pickOwnerRecord(
      List<Map<String, dynamic>> owners) {
    if (owners.isEmpty) return null;
    Map<String, dynamic>? picked;
    var best = -1;
    for (final owner in owners) {
      var score = 0;
      final email = (owner['email']?.toString() ?? '').toLowerCase();
      if (email == ownerEmail) score += 100;
      if (owner['role']?.toString() == 'owner') score += 20;
      if (currentUser != null && owner['uid'] == currentUser!.uid) score += 10;
      if ((owner['phone']?.toString() ?? '').trim().isNotEmpty) score += 5;
      if ((owner['name']?.toString() ?? '').trim().isNotEmpty) score += 2;
      if (score > best) {
        best = score;
        picked = owner;
      }
    }
    return picked ?? owners.first;
  }

  static Future<String> currentStaffUid() async {
    if (currentUser?.uid != null) return currentUser!.uid;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('adminUid') ?? '';
  }

  /// 현재 로그인한 관리자/강사 본인 프로필.
  static Future<Map<String, dynamic>?> currentStaffProfile() async {
    final uid = await currentStaffUid();
    if (uid.isEmpty) return null;
    try {
      final doc = await _firestore.collection('admins').doc(uid).get();
      if (!doc.exists) {
        final prefs = await SharedPreferences.getInstance();
        return {
          'uid': uid,
          'name': prefs.getString('adminName') ?? '',
          'email': prefs.getString('adminEmail') ?? currentUser?.email ?? '',
          'role': prefs.getString('adminRole') ?? '',
        };
      }
      final data = Map<String, dynamic>.from(doc.data() ?? {});
      data['uid'] = doc.id;
      return data;
    } catch (e) {
      print('스태프 프로필 조회 오류: $e');
      return {
        'uid': uid,
        'name': await getAdminName(),
        'email': currentUser?.email ?? '',
      };
    }
  }

  static Future<Map<String, dynamic>?> staffProfile(String uid) async {
    if (uid.isEmpty) return currentStaffProfile();
    try {
      final doc = await _firestore.collection('admins').doc(uid).get();
      if (!doc.exists) return null;
      final data = Map<String, dynamic>.from(doc.data() ?? {});
      data['uid'] = doc.id;
      return data;
    } catch (e) {
      print('강사 프로필 조회 오류: $e');
      return null;
    }
  }

  /// 비활성화는 Auth 계정 정지와 수업 받기 끄기까지 Cloud Function이 한다.
  static Future<String?> setTeacherActive(
      String teacherId, bool isActive) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'asia-northeast3')
          .httpsCallable('setTeacherActive');
      await callable.call(<String, dynamic>{
        'teacherUid': teacherId,
        'isActive': isActive,
      });
      return null;
    } on FirebaseFunctionsException catch (e) {
      print('강사 상태 변경 오류: ${e.code} ${e.message}');
      return e.message?.trim().isNotEmpty == true
          ? e.message
          : '강사 상태 변경에 실패했습니다.';
    } catch (e) {
      print('강사 상태 변경 오류: $e');
      return '강사 상태 변경에 실패했습니다.';
    }
  }

  /// 반환값이 true이면 새 강사의 같은 시간에 다른 수업이 이미 있다.
  /// 그 경우에도 이 수업의 강사는 바뀌고, 다른 수업의 점유 칸은 그대로 둔다.
  static Future<bool> _moveOccupiedSlot({
    required Map<String, dynamic> data,
    required String fromUid,
    required String toUid,
    required String bookingId,
    String userId = '',
  }) async {
    final time = data['time']?.toString() ?? '';
    final dateRaw = data['date'];
    if (time.isEmpty || dateRaw is! Timestamp) return false;
    final local = dateRaw.toDate();
    final day = DateTime(local.year, local.month, local.day);
    final y = day.year.toString().padLeft(4, '0');
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    final dateKey = '$y-$m-$d';
    String docId(String uid) =>
        '${uid}_${dateKey}_${time.replaceAll(':', '')}';

    if (fromUid.isNotEmpty && fromUid != toUid) {
      try {
        final previousRef =
            _firestore.collection('teacher_occupied_slots').doc(docId(fromUid));
        final previous = await previousRef.get();
        final previousBooking =
            previous.data()?['bookingId']?.toString() ?? '';
        if (previous.exists &&
            (previousBooking.isEmpty || previousBooking == bookingId)) {
          await previousRef.delete();
        }
      } catch (e) {
        print('이전 시간 점유 해제 오류: $e');
      }
    }
    if (toUid.isEmpty || fromUid == toUid) return false;
    final targetRef =
        _firestore.collection('teacher_occupied_slots').doc(docId(toUid));
    final target = await targetRef.get();
    final targetBooking = target.data()?['bookingId']?.toString() ?? '';
    if (target.exists &&
        targetBooking.isNotEmpty &&
        targetBooking != bookingId) {
      return true;
    }
    await targetRef.set({
      'teacherId': toUid,
      'dateKey': dateKey,
      'time': time,
      'slotKey': '${dateKey}_$time',
      'bookingId': bookingId,
      if (userId.isNotEmpty) 'userId': userId,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return false;
  }

  static String _uploadErrorMessage(Object e) {
    if (e is FirebaseException) {
      final code = e.code;
      if (code == 'unauthorized' ||
          code == 'permission-denied' ||
          code == 'storage/unauthorized') {
        return '저장 권한이 없습니다.';
      }
      if (code == 'canceled' || code == 'storage/canceled') {
        return '업로드가 취소되었습니다.';
      }
      final message = e.message?.trim() ?? '';
      if (message.isNotEmpty) return message;
      return code;
    }
    return e.toString().replaceFirst('Exception: ', '');
  }

  static Future<String> uploadTeacherPhoto({
    required String teacherUid,
    required Uint8List bytes,
    required String fileName,
  }) {
    return uploadProfilePhoto(
      folder: 'teacher_photos',
      ownerUid: teacherUid,
      bytes: bytes,
      fileName: fileName,
    );
  }

  static Future<String> uploadProfilePhoto({
    required String folder,
    required String ownerUid,
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (bytes.isEmpty) {
      throw Exception('사진 파일이 비어 있습니다.');
    }
    if (bytes.length > 10 * 1024 * 1024) {
      throw Exception('사진이 너무 큽니다. 10MB 이하 파일로 올려 주세요.');
    }

    // 강사 사진은 admins 문서에 data URL을 넣지 않는다.
    // 자른 프로필은 작아서 별도 이미지 문서에 두고, photoUrl에는 짧은 참조만 남긴다.
    if (folder == 'teacher_photos') {
      if (bytes.length <= 500 * 1024) {
        return TeacherPhotoStore.storeBytes(bytes);
      }
      try {
        return await _uploadProfilePhotoToStorage(
          folder: folder,
          ownerUid: ownerUid,
          bytes: bytes,
          fileName: fileName,
        ).timeout(const Duration(seconds: 20));
      } catch (e) {
        print('Storage 강사 사진 업로드 실패, Firestore 이미지 문서로 저장: $e');
        return TeacherPhotoStore.storeBytes(bytes);
      }
    }

    // 회원 사진: 작으면 data URL, 크면 Storage.
    if (bytes.length <= 500 * 1024) {
      return _encodeTeacherPhotoDataUrl(bytes);
    }
    try {
      return await _uploadProfilePhotoToStorage(
        folder: folder,
        ownerUid: ownerUid,
        bytes: bytes,
        fileName: fileName,
      ).timeout(const Duration(seconds: 12));
    } catch (e) {
      print('Storage 사진 업로드 실패, data URL로 저장합니다: $e');
      return _encodeTeacherPhotoDataUrl(bytes);
    }
  }

  static Future<String> _uploadProfilePhotoToStorage({
    required String folder,
    required String ownerUid,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final png = _isPng(bytes);
    final path =
        '$folder/$ownerUid/${DateTime.now().millisecondsSinceEpoch}.${png ? 'png' : 'jpg'}';
    final ref = _storage.ref().child(path);
    await ref.putData(
      bytes,
      SettableMetadata(contentType: png ? 'image/png' : 'image/jpeg'),
    );
    return await ref.getDownloadURL();
  }

  static String _encodeTeacherPhotoDataUrl(Uint8List bytes) {
    if (bytes.length > 700 * 1024) {
      throw Exception('사진이 너무 큽니다. 자르기 화면에서 얼굴을 맞춘 뒤 다시 저장해주세요.');
    }
    final mime = _isPng(bytes) ? 'image/png' : 'image/jpeg';
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  static bool _isPng(Uint8List bytes) {
    return bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
  }

  static Future<void> _upsertNativeProfile({
    required String teacherUid,
    required String profileId,
    required String name,
    required String email,
    String nationality = '',
    String intro = '',
    String photoUrl = '',
    String nickname = '',
    required bool isActive,
    String? bookingOffer,
    bool publicOnly = false,
  }) async {
    final data = <String, dynamic>{
      'teacherUid': teacherUid,
      'name': name,
      'nationality': nationality,
      'intro': intro,
      'photoUrl': photoUrl,
      'nickname': nickname,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (!publicOnly) {
      data['email'] = email;
      data['isActive'] = isActive;
      if (bookingOffer != null && bookingOffer.isNotEmpty) {
        data['bookingOffer'] = bookingOffer;
        data['selectableAtCheckout'] =
            TeacherBookingOffer.shownAtCheckout(bookingOffer);
        data['acceptsCoTeaching'] =
            TeacherBookingOffer.shownAsCoteach(bookingOffer);
      }
    }
    await _firestore
        .collection('native_teacher_accounts')
        .doc(profileId)
        .set(data, SetOptions(merge: true));
  }

  /// 메인 관리자(또는 강사)의 결제 선택·코티칭 수신 설정.
  static Future<String?> updateBookingOffer({
    required String teacherUid,
    required String offer,
  }) async {
    if (offer != TeacherBookingOffer.both &&
        offer != TeacherBookingOffer.coteach &&
        offer != TeacherBookingOffer.off) {
      return '올바르지 않은 수업 받기 설정입니다.';
    }
    try {
      final adminRef = _firestore.collection('admins').doc(teacherUid);
      final adminSnap = await adminRef.get();
      if (!adminSnap.exists) return '강사 계정을 찾을 수 없습니다.';
      final data = adminSnap.data() ?? {};
      final isOwnerTeacher = docIsOwner(data);
      var existing = data['nativeProfileId']?.toString() ?? '';
      if (existing.startsWith('native_temp_')) existing = '';
      final profileId = OnlineNativeTeacher.profileIdFor(
        uid: teacherUid,
        isOwner: isOwnerTeacher,
        existing: existing,
      );
      await adminRef.set({
        'bookingOffer': offer,
        'selectableAtCheckout': TeacherBookingOffer.shownAtCheckout(offer),
        'acceptsCoTeaching': TeacherBookingOffer.shownAsCoteach(offer),
        'nativeProfileId': profileId,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await _upsertNativeProfile(
        teacherUid: teacherUid,
        profileId: profileId,
        name: data['name']?.toString() ?? '',
        email: data['email']?.toString() ?? '',
        nationality: data['nationality']?.toString() ?? '',
        intro: data['intro']?.toString() ?? '',
        photoUrl: data['photoUrl']?.toString() ?? '',
        nickname: data['nickname']?.toString() ?? '',
        isActive: data['isActive'] != false,
        bookingOffer: offer,
      );
      return null;
    } catch (e) {
      print('수업 받기 설정 오류: $e');
      return '수업 받기 설정을 저장하지 못했습니다.';
    }
  }

  /// 이미 등록된 강사에게 로그인 비밀번호를 만들거나 바꾼다.
  static Future<String?> setTeacherPassword({
    required String teacherUid,
    required String password,
  }) async {
    final trimmed = password.trim();
    if (trimmed.length < 6) {
      return '비밀번호는 6자 이상으로 설정해주세요.';
    }
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'asia-northeast3')
              .httpsCallable('setTeacherPassword');
      await callable.call(<String, dynamic>{
        'teacherUid': teacherUid,
        'password': trimmed,
      });
      return null;
    } on FirebaseFunctionsException catch (e) {
      print('강사 비밀번호 설정 오류: ${e.code} ${e.message}');
      return e.message?.trim().isNotEmpty == true
          ? e.message
          : '비밀번호 설정에 실패했습니다.';
    } catch (e) {
      print('강사 비밀번호 설정 오류: $e');
      return '비밀번호 설정에 실패했습니다.';
    }
  }

  /// 이미 등록된 강사(메인 관리자 포함)의 이름·소개·사진 수정.
  static Future<String?> updateTeacherProfile({
    required String teacherUid,
    required String name,
    String? nickname,
    String phone = '',
    String nationality = '',
    String intro = '',
    String bankName = '',
    String bankAccount = '',
    String accountHolder = '',
    int lessonFeeWon = defaultLessonFeeWon,
    int lessonFee30Won = defaultLessonFee30Won,
    Uint8List? photoBytes,
    String? photoFileName,
    String? password,
    String? googleMeetUrl,
  }) async {
    try {
      final trimmed = name.trim();
      if (trimmed.isEmpty) return '강사 이름을 입력해주세요.';
      String? meetLink;
      if (googleMeetUrl != null) {
        meetLink = GoogleMeet.normalize(googleMeetUrl);
        if (meetLink == null) return GoogleMeet.invalidMessage;
      }
      final phoneError = PhoneUtil.validate(phone);
      if (phoneError != null) return phoneError;
      if (nickname != null) {
        final nicknameError = validateNickname(nickname);
        if (nicknameError != null) return nicknameError;
      }

      final adminRef = _firestore.collection('admins').doc(teacherUid);
      final adminSnap = await adminRef.get();
      if (!adminSnap.exists) return '강사 계정을 찾을 수 없습니다.';

      final data = adminSnap.data() ?? {};
      final isOwnerTeacher = docIsOwner(data);
      final email = data['email']?.toString() ?? '';
      final isActive = data['isActive'] != false;
      var photoUrl = data['photoUrl']?.toString() ?? '';
      final nextNickname = nickname?.trim() ?? (data['nickname']?.toString() ?? '');
      final profileId = OnlineNativeTeacher.profileIdFor(
        uid: teacherUid,
        isOwner: isOwnerTeacher,
        existing: data['nativeProfileId']?.toString() ?? '',
      );

      if (photoBytes != null && photoBytes.isNotEmpty) {
        try {
          photoUrl = await uploadTeacherPhoto(
            teacherUid: teacherUid,
            bytes: photoBytes,
            fileName: photoFileName ?? 'photo.jpg',
          );
          if (photoUrl.trim().isEmpty) {
            return '사진 업로드에 실패했습니다. 다시 시도해 주세요.';
          }
        } catch (e) {
          return '사진 업로드에 실패했습니다. ${_uploadErrorMessage(e)}';
        }
      }

      await adminRef.set({
        'name': trimmed,
        'nickname': nextNickname,
        'phone': PhoneUtil.normalize(phone),
        'nationality': nationality.trim(),
        'intro': intro.trim(),
        'photoUrl': photoUrl,
        'nativeProfileId': profileId,
        'lessonFeeWon': lessonFeeWon < 0 ? defaultLessonFeeWon : lessonFeeWon,
        'lessonFee20Won': lessonFeeWon < 0 ? defaultLessonFeeWon : lessonFeeWon,
        'lessonFee30Won':
            lessonFee30Won < 0 ? defaultLessonFee30Won : lessonFee30Won,
        'bankName': FieldValue.delete(),
        'bankAccount': FieldValue.delete(),
        'accountHolder': FieldValue.delete(),
        if (meetLink != null) GoogleMeet.field: meetLink,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (meetLink != null) {
        final stored = await GoogleMeet.tryLoad(teacherUid);
        if (stored != null && stored != meetLink) {
          return 'Google Meet 링크를 저장하지 못했습니다. 다시 시도해 주세요.';
        }
        GoogleMeet.rememberLink(teacherUid, meetLink);
      }
      await _saveBankAccount(
        teacherUid: teacherUid,
        bankName: bankName,
        bankAccount: bankAccount,
        accountHolder: accountHolder,
      );

      try {
        await _upsertNativeProfile(
          teacherUid: teacherUid,
          profileId: profileId,
          name: trimmed,
          email: email,
          nationality: nationality.trim(),
          intro: intro.trim(),
          photoUrl: photoUrl,
          nickname: nextNickname,
          isActive: isActive,
          bookingOffer: TeacherBookingOffer.resolve(
            data,
            isOwner: isOwnerTeacher,
          ),
        );
      } catch (e) {
        print('원어민 프로필 동기화 오류: $e');
      }

      if (!isOwnerTeacher &&
          password != null &&
          password.trim().isNotEmpty) {
        final pwError = await setTeacherPassword(
          teacherUid: teacherUid,
          password: password,
        );
        if (pwError != null) {
          return '프로필은 저장됐지만 비밀번호 설정에 실패했습니다. $pwError';
        }
      }
      return null;
    } catch (e) {
      print('강사 프로필 수정 오류: $e');
      return '강사 정보 수정에 실패했습니다. ${_uploadErrorMessage(e)}';
    }
  }

  /// profileId -> 강사 uid. 로그인 회원이 원어민 선택·예약에 사용한다.
  static Future<Map<String, String>> nativeTeacherAccountMap() async {
    try {
      final snapshot =
          await _firestore.collection('native_teacher_accounts').get();
      final map = <String, String>{};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (data['isActive'] == false) continue;
        final uid = data['teacherUid']?.toString() ?? '';
        if (uid.isNotEmpty) map[doc.id] = uid;
      }
      return map;
    } catch (e) {
      print('원어민 강사 계정 조회 오류: $e');
      return {};
    }
  }

  static Future<String> uidForNativeProfile(String profileId) async {
    if (profileId.isEmpty) return '';
    final cached = OnlineNativeTeacher.findById(profileId);
    if (cached != null && cached.accountUid.isNotEmpty) {
      return cached.accountUid;
    }
    final map = await nativeTeacherAccountMap();
    final mapped = map[profileId] ?? '';
    if (mapped.isNotEmpty) return mapped;
    if (profileId == OnlineNativeTeacher.ownerProfileId) {
      return resolveOwnerUid();
    }
    return '';
  }

  /// 수강생 화면에 배정 강사 사진/이름이 비지 않도록 공개 프로필을 캐시에 넣는다.
  static Future<void> ensureTeacherCached(String teacherUid) async {
    if (teacherUid.isEmpty) return;
    if (OnlineNativeTeacher.findAssigned(accountUid: teacherUid) != null) {
      return;
    }
    try {
      final byUid = await _firestore
          .collection('native_teacher_accounts')
          .where('teacherUid', isEqualTo: teacherUid)
          .limit(1)
          .get();
      if (byUid.docs.isNotEmpty) {
        final teacher = OnlineNativeTeacher.fromAccountDoc(
          byUid.docs.first.id,
          byUid.docs.first.data(),
        );
        OnlineNativeTeacher.cacheAll([teacher]);
        return;
      }
      final byId = await _firestore
          .collection('native_teacher_accounts')
          .doc('native_$teacherUid')
          .get();
      if (byId.exists) {
        OnlineNativeTeacher.cacheAll([
          OnlineNativeTeacher.fromAccountDoc(byId.id, byId.data() ?? {}),
        ]);
      }
    } catch (e) {
      print('배정 강사 프로필 조회 오류: $e');
    }
  }

  /// 관리자 화면에 있는 강사 프로필을 수강생이 볼 수 있는 목록으로 공개한다.
  static Future<void> publishTeacherProfiles() async {
    try {
      final snapshot = await _firestore.collection('admins').get();
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final isOwnerTeacher = data['role']?.toString() != 'teacher';
        var existing = data['nativeProfileId']?.toString() ?? '';
        if (existing.startsWith('native_temp_')) existing = '';
        final profileId = OnlineNativeTeacher.profileIdFor(
          uid: doc.id,
          isOwner: isOwnerTeacher,
          existing: existing,
        );
        final offer = TeacherBookingOffer.resolve(
          data,
          isOwner: isOwnerTeacher,
        );
        await _upsertNativeProfile(
          teacherUid: doc.id,
          profileId: profileId,
          name: data['name']?.toString() ?? '',
          email: data['email']?.toString() ?? '',
          nationality: data['nationality']?.toString() ?? '',
          intro: data['intro']?.toString() ?? '',
          photoUrl: data['photoUrl']?.toString() ?? '',
          nickname: data['nickname']?.toString() ?? '',
          isActive: data['isActive'] != false,
          bookingOffer: offer,
        );
        await _firestore.collection('admins').doc(doc.id).set({
          'nativeProfileId': profileId,
          'bookingOffer': offer,
        }, SetOptions(merge: true));
      }
    } catch (e) {
      print('강사 프로필 공개 오류: $e');
    }
  }

  static Future<void> _saveBankAccount({
    required String teacherUid,
    required String bankName,
    required String bankAccount,
    required String accountHolder,
  }) async {
    await _firestore.collection(_bankCollection).doc(teacherUid).set({
      'teacherUid': teacherUid,
      'bankName': bankName.trim(),
      'bankAccount': bankAccount.trim(),
      'accountHolder': accountHolder.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// 계좌는 강사 문서에 두지 않는다. 남아 있으면 한 번만 분리 문서로 옮긴다.
  static Future<void> _mergeBankAccounts(
      List<Map<String, dynamic>> teachers) async {
    for (final teacher in teachers) {
      final uid = teacher['uid']?.toString() ?? '';
      if (uid.isEmpty) continue;
      final legacyName = teacher['bankName']?.toString().trim() ?? '';
      final legacyAccount = teacher['bankAccount']?.toString().trim() ?? '';
      final legacyHolder = teacher['accountHolder']?.toString().trim() ?? '';
      final hasLegacy = legacyName.isNotEmpty ||
          legacyAccount.isNotEmpty ||
          legacyHolder.isNotEmpty;
      try {
        final ref = _firestore.collection(_bankCollection).doc(uid);
        final snap = await ref.get();
        if (snap.exists) {
          final data = snap.data() ?? {};
          teacher['bankName'] = data['bankName']?.toString() ?? '';
          teacher['bankAccount'] = data['bankAccount']?.toString() ?? '';
          teacher['accountHolder'] = data['accountHolder']?.toString() ?? '';
        } else if (hasLegacy) {
          await ref.set({
            'teacherUid': uid,
            'bankName': legacyName,
            'bankAccount': legacyAccount,
            'accountHolder': legacyHolder,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } else {
          teacher['bankName'] = '';
          teacher['bankAccount'] = '';
          teacher['accountHolder'] = '';
        }
        if (hasLegacy) {
          await _firestore.collection('admins').doc(uid).update({
            'bankName': FieldValue.delete(),
            'bankAccount': FieldValue.delete(),
            'accountHolder': FieldValue.delete(),
          });
        }
      } catch (e) {
        print('강사 계좌 조회 오류: $e');
      }
    }
  }

  static String yearMonthKey(DateTime month) {
    final mm = month.month.toString().padLeft(2, '0');
    return '${month.year}-$mm';
  }

  static String settlementDocId(String teacherUid, DateTime month) =>
      '${teacherUid}_${yearMonthKey(month)}';

  /// 결제된 회원 중 teacherId가 비고 nativeTeacherUid만 있는 문서를 채운다.
  static Future<void> backfillPaidTeacherIds() async {
    try {
      if (!await isAdmin()) return;
      final paidUsers = <String>{};
      final enrollments = await _firestore.collection('enrollments').get();
      var batch = _firestore.batch();
      var ops = 0;
      Future<void> flush() async {
        if (ops == 0) return;
        await batch.commit();
        batch = _firestore.batch();
        ops = 0;
      }

      Future<void> queue(
          DocumentReference<Map<String, dynamic>> ref, String teacherUid) async {
        batch.set(ref, {
          'teacherId': teacherUid,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        ops++;
        if (ops >= 400) await flush();
      }

      for (final doc in enrollments.docs) {
        final data = doc.data();
        if (data['isPaid'] != true) continue;
        final userId = data['userId']?.toString() ?? '';
        if (userId.isNotEmpty) paidUsers.add(userId);
        final teacherId = data['teacherId']?.toString().trim() ?? '';
        final native = data['nativeTeacherUid']?.toString().trim() ?? '';
        if (teacherId.isEmpty && native.isNotEmpty) {
          await queue(doc.reference, native);
        }
      }

      final payments = await _firestore
          .collection('payments')
          .where('status', isEqualTo: 'paid')
          .get();
      for (final doc in payments.docs) {
        final userId = doc.data()['userId']?.toString() ?? '';
        if (userId.isNotEmpty) paidUsers.add(userId);
      }

      final members = await _firestore.collection('members').get();
      for (final doc in members.docs) {
        if (!paidUsers.contains(doc.id)) continue;
        final data = doc.data();
        final teacherId = data['teacherId']?.toString().trim() ?? '';
        final native = data['nativeTeacherUid']?.toString().trim() ?? '';
        if (teacherId.isEmpty && native.isNotEmpty) {
          await queue(doc.reference, native);
        }
      }
      await flush();
    } catch (e) {
      print('담당 강사 채우기 오류: $e');
    }
  }

  static Future<List<TeacherSettlement>> listLessonSettlementsFor(
      String teacherUid) async {
    if (teacherUid.isEmpty) return [];
    try {
      final snap = await _firestore
          .collection(_settlementCollection)
          .where('teacherUid', isEqualTo: teacherUid)
          .get();
      return snap.docs
          .map((doc) => TeacherSettlement.fromMap(doc.id, doc.data()))
          .toList();
    } catch (e) {
      print('수업 수당 기록 조회 오류: $e');
      return [];
    }
  }

  static Future<Map<String, TeacherSettlement>> listLessonSettlements() async {
    try {
      final snap = await _firestore.collection(_settlementCollection).get();
      final map = <String, TeacherSettlement>{};
      for (final doc in snap.docs) {
        final settlement = TeacherSettlement.fromMap(doc.id, doc.data());
        map['${settlement.teacherUid}_${settlement.yearMonth}'] = settlement;
      }
      return map;
    } catch (e) {
      print('수업 수당 기록 조회 오류: $e');
      return {};
    }
  }

  static Future<String?> markLessonSettlementPaid({
    required String teacherUid,
    required DateTime month,
    required int sessionCount,
    required int amount,
    required int lessonFeeWon,
    required int closedCount,
    required int carryInCount,
    required List<String> bookingIds,
    required DateTime payDue,
    required DateTime monthEndedAt,
  }) async {
    if (teacherUid.isEmpty) return '강사 정보가 없습니다.';
    try {
      final id = settlementDocId(teacherUid, month);
      final ref = _firestore.collection(_settlementCollection).doc(id);
      final existing = await ref.get();
      if (existing.data()?['paid'] == true) {
        return '이미 이 달 지급 기록이 있습니다.';
      }
      await ref.set({
        'teacherUid': teacherUid,
        'yearMonth': yearMonthKey(month),
        'sessionCount': sessionCount,
        'amount': amount,
        'lessonFeeWon': lessonFeeWon,
        'closedCount': closedCount,
        'carryInCount': carryInCount,
        'bookingIds': bookingIds,
        'payDue': Timestamp.fromDate(payDue.toUtc()),
        'monthEndedAt': Timestamp.fromDate(monthEndedAt.toUtc()),
        'paid': true,
        'paidAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      print('수업 수당 지급 기록 오류: $e');
      return '지급 완료를 저장하지 못했습니다.';
    }
  }

  /// 메인 관리자가 수업 시간을 넣을 때 고르는 활성 원어민.
  static Future<List<OnlineNativeTeacher>> activeNativeTeachers() {
    return _teachersFromStore();
  }

  static Future<List<OnlineNativeTeacher>> selectableNativeTeachers({
    TeacherPickKind? kind,
  }) async {
    final teachers = await _loadPublicTeachers();
    if (kind == TeacherPickKind.checkout) {
      return teachers.where((t) => t.selectableAtCheckout).toList();
    }
    if (kind == TeacherPickKind.coteach) {
      return teachers.where((t) => t.acceptsCoTeaching).toList();
    }
    return teachers;
  }

  static Future<List<OnlineNativeTeacher>> _loadPublicTeachers() async {
    var teachers = <OnlineNativeTeacher>[];
    try {
      teachers = await _selectableTeachersFromServer();
    } catch (e) {
      print('선택 가능 강사 Functions 조회 오류: $e');
    }
    if (teachers.isEmpty) {
      teachers = await _teachersFromStore();
    }
    teachers = await _overlayClassBands(teachers);
    OnlineNativeTeacher.cacheAll(teachers);
    return teachers;
  }

  static Future<List<OnlineNativeTeacher>> _overlayClassBands(
    List<OnlineNativeTeacher> teachers,
  ) async {
    try {
      final snapshot =
          await _firestore.collection('native_teacher_accounts').get();
      final byUid = <String, TeacherClassBands>{};
      final byId = <String, TeacherClassBands>{};
      for (final doc in snapshot.docs) {
        final bands = TeacherClassBands.fromMap(doc.data());
        byId[doc.id] = bands;
        final uid = doc.data()['teacherUid']?.toString() ?? '';
        if (uid.isNotEmpty) byUid[uid] = bands;
      }
      final routines = await _closedRoutinesByTeacher();
      return teachers
          .map((teacher) => teacher.copyWith(
                classBands: byUid[teacher.accountUid] ??
                    byId[teacher.id] ??
                    teacher.classBands,
                closedRoutineKeys:
                    routines[teacher.accountUid] ?? teacher.closedRoutineKeys,
              ))
          .toList();
    } catch (e) {
      print('수업 가능 시간 조회 오류: $e');
      return teachers;
    }
  }

  static Future<Map<String, Set<String>>> _closedRoutinesByTeacher() async {
    try {
      final snapshot =
          await _firestore.collection('teacher_closed_routines').get();
      final byTeacher = <String, Set<String>>{};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final uid = data['teacherId']?.toString() ?? '';
        final key = data['routineKey']?.toString() ?? '';
        if (uid.isEmpty || key.isEmpty) continue;
        byTeacher.putIfAbsent(uid, () => <String>{}).add(key);
      }
      return byTeacher;
    } catch (e) {
      print('매주 닫기 조회 오류: $e');
      return const {};
    }
  }

  static Future<List<OnlineNativeTeacher>> _teachersFromStore() async {
    try {
      final snapshot =
          await _firestore.collection('native_teacher_accounts').get();
      final fromStore = <OnlineNativeTeacher>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (data['isActive'] == false) continue;
        final teacher = OnlineNativeTeacher.fromAccountDoc(doc.id, data);
        if (teacher.name.trim().isEmpty) continue;
        fromStore.add(teacher);
      }
      fromStore.sort((a, b) {
        final aOwner = a.id == OnlineNativeTeacher.ownerProfileId ? 0 : 1;
        final bOwner = b.id == OnlineNativeTeacher.ownerProfileId ? 0 : 1;
        if (aOwner != bOwner) return aOwner.compareTo(bOwner);
        return a.name.compareTo(b.name);
      });
      return fromStore;
    } catch (e) {
      print('선택 가능 원어민 강사 조회 오류: $e');
      return [];
    }
  }

  static Future<bool> teacherAcceptsCoTeaching(String teacherUid) async {
    if (teacherUid.isEmpty) return false;
    try {
      final byUid = await _firestore
          .collection('native_teacher_accounts')
          .where('teacherUid', isEqualTo: teacherUid)
          .limit(1)
          .get();
      if (byUid.docs.isEmpty) {
        return teacherUid.isNotEmpty;
      }
      final doc = byUid.docs.first;
      final offer = TeacherBookingOffer.resolve(
        doc.data(),
        isOwner: doc.id == OnlineNativeTeacher.ownerProfileId,
      );
      return TeacherBookingOffer.shownAsCoteach(offer);
    } catch (e) {
      print('코티칭 가능 여부 조회 오류: $e');
      return true;
    }
  }

  static Future<List<OnlineNativeTeacher>> _selectableTeachersFromServer() async {
    final callable =
        FirebaseFunctions.instanceFor(region: 'asia-northeast3')
            .httpsCallable('listSelectableTeachers');
    final result = await callable.call();
    final raw = result.data;
    if (raw is! Map) return [];
    final data = Map<String, dynamic>.from(raw);
    final list = data['teachers'];
    if (list is! List) return [];
    final teachers = <OnlineNativeTeacher>[];
    for (final item in list) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final name = map['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final isOwner = map['isOwner'] == true;
      final offer = TeacherBookingOffer.resolve(map, isOwner: isOwner);
      teachers.add(OnlineNativeTeacher(
        id: map['id']?.toString() ?? '',
        name: name,
        nationality: map['nationality']?.toString() ?? '',
        intro: map['intro']?.toString() ?? '',
        imageAsset: isOwner
            ? 'assets/directorPhoto.jpeg'
            : OnlineNativeTeacher.fallbackAsset,
        photoUrl: map['photoUrl']?.toString() ?? '',
        accountUid: map['accountUid']?.toString() ?? '',
        selectableAtCheckout: TeacherBookingOffer.shownAtCheckout(offer),
        acceptsCoTeaching: TeacherBookingOffer.shownAsCoteach(offer),
      ));
    }
    return teachers;
  }

  /// 메인 관리자가 강사 계정을 원어민 프로필(Emma 등)에 연결한다.
  static Future<String?> linkNativeProfile({
    required String teacherUid,
    required String profileId,
  }) async {
    try {
      final adminRef = _firestore.collection('admins').doc(teacherUid);
      final adminSnap = await adminRef.get();
      if (!adminSnap.exists) return '강사 계정을 찾을 수 없습니다.';
      final prevProfile =
          adminSnap.data()?['nativeProfileId']?.toString() ?? '';
      final teacherName = adminSnap.data()?['name']?.toString() ?? '';
      final teacherEmail = adminSnap.data()?['email']?.toString() ?? '';
      final isActive = adminSnap.data()?['isActive'] != false;

      if (prevProfile.isNotEmpty && prevProfile != profileId) {
        await _firestore
            .collection('native_teacher_accounts')
            .doc(prevProfile)
            .delete();
      }

      if (profileId.isEmpty) {
        await adminRef.update({
          'nativeProfileId': '',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return null;
      }

      final existing =
          await _firestore.collection('native_teacher_accounts').doc(profileId).get();
      final previousUid = existing.data()?['teacherUid']?.toString() ?? '';
      if (previousUid.isNotEmpty && previousUid != teacherUid) {
        final previous =
            await _firestore.collection('admins').doc(previousUid).get();
        if (previous.exists && roleFromDoc(previous.data()) != AdminRole.none) {
          await previous.reference.update({
            'nativeProfileId': '',
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }

      await adminRef.update({
        'nativeProfileId': profileId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await _upsertNativeProfile(
        teacherUid: teacherUid,
        profileId: profileId,
        name: teacherName,
        email: teacherEmail,
        nationality: adminSnap.data()?['nationality']?.toString() ?? '',
        intro: adminSnap.data()?['intro']?.toString() ?? '',
        photoUrl: adminSnap.data()?['photoUrl']?.toString() ?? '',
        nickname: adminSnap.data()?['nickname']?.toString() ?? '',
        isActive: isActive,
      );
      return null;
    } catch (e) {
      print('원어민 프로필 연결 오류: $e');
      return '원어민 프로필 연결에 실패했습니다.';
    }
  }

  /// 메인 관리자 uid. 알림·배정에 쓴다.
  static Future<String> resolveOwnerUid() async {
    if ((currentUser?.email ?? '').toLowerCase() == ownerEmail) {
      return currentUser!.uid;
    }
    try {
      final byEmail = await _firestore
          .collection('admins')
          .where('email', isEqualTo: ownerEmail)
          .limit(1)
          .get();
      if (byEmail.docs.isNotEmpty) return byEmail.docs.first.id;
      final byRole = await _firestore
          .collection('admins')
          .where('role', isEqualTo: 'owner')
          .limit(1)
          .get();
      if (byRole.docs.isNotEmpty) return byRole.docs.first.id;
    } catch (e) {
      print('메인 관리자 uid 조회 오류: $e');
    }
    return '';
  }

  /// 메인 관리자를 모든 회원·수강·예약의 담당 원어민으로 연결한다.
  static Future<String?> assignOwnerNativeTeacherToAllStudents() async {
    try {
      final ownerUid = await resolveOwnerUid();
      if (ownerUid.isEmpty) {
        return '메인 관리자 계정을 찾을 수 없습니다. 관리자 이메일로 로그인해 주세요.';
      }

      final profileId = OnlineNativeTeacher.ownerProfileId;
      final profileName =
          OnlineNativeTeacher.findById(profileId)?.name ?? 'Namhee Kim';
      final adminRef = _firestore.collection('admins').doc(ownerUid);
      final adminSnap = await adminRef.get();
      if (!adminSnap.exists) {
        await adminRef.set({
          'email': ownerEmail,
          'name': profileName,
          'role': 'owner',
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      final linkError = await linkNativeProfile(
        teacherUid: ownerUid,
        profileId: profileId,
      );
      if (linkError != null) return linkError;

      final enrollments = await _firestore.collection('enrollments').get();
      final members = await _firestore.collection('members').get();
      final bookings = await _firestore.collection('week_bookings').get();

      var batch = _firestore.batch();
      var ops = 0;
      Future<void> flush() async {
        if (ops == 0) return;
        await batch.commit();
        batch = _firestore.batch();
        ops = 0;
      }

      Future<void> merge(
          DocumentReference<Map<String, dynamic>> ref,
          Map<String, dynamic> data) async {
        batch.set(ref, data, SetOptions(merge: true));
        ops++;
        if (ops >= 400) await flush();
      }

      for (final doc in enrollments.docs) {
        if (doc.data()['isActive'] == false) continue;
        await merge(doc.reference, {
          'teacherId': ownerUid,
          'nativeTeacherId': profileId,
          'nativeTeacherName': profileName,
          'nativeTeacherUid': ownerUid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      for (final doc in members.docs) {
        await merge(doc.reference, {
          'teacherId': ownerUid,
          'nativeTeacherId': profileId,
          'nativeTeacherName': profileName,
          'nativeTeacherUid': ownerUid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      for (final doc in bookings.docs) {
        if (doc.data()['status'] == 'rejected') continue;
        await merge(doc.reference, {
          'teacherId': ownerUid,
          'nativeTeacherId': profileId,
          'nativeTeacherName': profileName,
          'nativeTeacherUid': ownerUid,
        });
      }
      await flush();
      return null;
    } catch (e) {
      print('메인 관리자 일괄 배정 오류: $e');
      return '수강생 일괄 배정에 실패했습니다.';
    }
  }

  /// 강사 Firebase Auth 로그인 후 역할 검증.
  /// 성공 시 null, 실패 시 오류 메시지.
  static Future<String?> signInAsStaff({
    required String email,
    required String password,
  }) async {
    try {
      final cred = await signInWithEmailAndPassword(email.trim(), password);
      if (cred == null || cred.user == null) {
        return '로그인에 실패했습니다. 이메일과 비밀번호를 확인해주세요.';
      }

      final uid = cred.user!.uid;
      final signedEmail = cred.user!.email ?? email.trim();
      final adminDoc = await _firestore.collection('admins').doc(uid).get();

      // 메인 관리자 이메일은 admins 문서가 없거나 role 이 teacher 여도 owner.
      if (isOwnerEmail(signedEmail) || isOwnerEmail(email)) {
        final name = adminDoc.data()?['name']?.toString() ??
            cred.user!.displayName ??
            '관리자';
        await ensureAdminDoc(signedEmail, name, role: 'owner');
        await saveAdminSession(
          signedEmail,
          name: name,
          role: AdminRole.owner,
          uid: uid,
        );
        return null;
      }

      if (!adminDoc.exists) {
        await _auth.signOut();
        return '등록된 관리/강사 계정이 아닙니다.';
      }

      final data = adminDoc.data() as Map<String, dynamic>;
      if (data['isActive'] == false) {
        await _auth.signOut();
        return '비활성화된 계정입니다. 메인 관리자에게 문의하세요.';
      }

      final role = roleFromDoc(data, email: signedEmail);
      if (role == AdminRole.none) {
        await _auth.signOut();
        return '등록된 관리/강사 계정이 아닙니다.';
      }
      final name =
          data['name']?.toString() ?? cred.user!.displayName ?? email.trim();

      await saveAdminSession(
        email.trim(),
        name: name,
        role: role,
        uid: uid,
      );
      return null;
    } catch (e) {
      print('스태프 로그인 오류: $e');
      return '로그인 중 오류가 발생했습니다.';
    }
  }

  // 로그인된 사용자 이름 가져오기
  static Future<String> getAdminName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String? savedName = prefs.getString('adminName');
      if (savedName != null && savedName.isNotEmpty) {
        return savedName;
      }

      String? savedEmail = prefs.getString('adminEmail');
      if (savedEmail != null && savedEmail.isNotEmpty) {
        return savedEmail;
      }

      User? user = currentUser;
      if (user == null) return '관리자';

      DocumentSnapshot adminDoc =
          await _firestore.collection('admins').doc(user.uid).get();

      if (adminDoc.exists) {
        Map<String, dynamic> data = adminDoc.data() as Map<String, dynamic>;
        String name = data['name'] ?? user.email ?? '관리자';
        await prefs.setString('adminName', name);
        return name;
      }

      return user.email ?? '관리자';
    } catch (e) {
      print('관리자 이름 가져오기 오류: $e');
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('adminEmail') ?? '관리자';
    }
  }

  // 관리자/강사 로그인 세션 저장
  static Future<void> saveAdminSession(
    String email, {
    String? name,
    AdminRole role = AdminRole.owner,
    String? uid,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isAdminLoggedIn', true);
      await prefs.setString('adminEmail', email);
      await prefs.setString(
          'adminRole', role == AdminRole.teacher ? 'teacher' : 'owner');
      if (name != null && name.isNotEmpty) {
        await prefs.setString('adminName', name);
      }
      if (uid != null && uid.isNotEmpty) {
        await prefs.setString('adminUid', uid);
      } else if (currentUser?.uid != null) {
        await prefs.setString('adminUid', currentUser!.uid);
      }
    } catch (e) {
      print('관리자 세션 저장 오류: $e');
    }
  }

  /// Firebase 로그인 후 Firestore admins 문서가 있도록 보장 (FAQ/공지 저장 권한용)
  static Future<bool> ensureAdminDoc(String email, String name,
      {String role = 'owner'}) async {
    try {
      User? user = currentUser;
      if (user == null) return false;
      await _firestore.collection('admins').doc(user.uid).set({
        'email': email,
        'name': name,
        'role': role,
        'isActive': true,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    } catch (e) {
      print('관리자 문서 설정 오류: $e');
      return false;
    }
  }
}

/// 강사 수업 수당 지급 기록. teacher_settlements/{uid}_{yyyy-MM}
class TeacherSettlement {
  final String id;
  final String teacherUid;
  final String yearMonth;
  final int sessionCount;
  final int amount;
  final int lessonFeeWon;
  final int closedCount;
  final int carryInCount;
  final List<String> bookingIds;
  final bool hasBookingIds;
  final bool paid;
  final DateTime? paidAt;
  final DateTime? payDue;

  const TeacherSettlement({
    required this.id,
    required this.teacherUid,
    required this.yearMonth,
    required this.sessionCount,
    required this.amount,
    required this.lessonFeeWon,
    this.closedCount = 0,
    this.carryInCount = 0,
    this.bookingIds = const [],
    this.hasBookingIds = false,
    required this.paid,
    required this.paidAt,
    this.payDue,
  });

  factory TeacherSettlement.fromMap(String id, Map<String, dynamic> data) {
    DateTime? asDate(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is DateTime) return raw;
      return null;
    }

    int asInt(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.round();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final hasBookingIds = data.containsKey('bookingIds');
    final bookingIds = <String>[];
    final rawIds = data['bookingIds'];
    if (rawIds is List) {
      for (final item in rawIds) {
        final bookingId = item?.toString() ?? '';
        if (bookingId.isNotEmpty) bookingIds.add(bookingId);
      }
    }

    return TeacherSettlement(
      id: id,
      teacherUid: data['teacherUid']?.toString() ?? '',
      yearMonth: data['yearMonth']?.toString() ?? '',
      sessionCount: asInt(data['sessionCount']),
      amount: asInt(data['amount']),
      lessonFeeWon: asInt(data['lessonFeeWon']),
      closedCount: asInt(data['closedCount']),
      carryInCount: asInt(data['carryInCount']),
      bookingIds: bookingIds,
      hasBookingIds: hasBookingIds,
      paid: data['paid'] == true,
      paidAt: asDate(data['paidAt']),
      payDue: asDate(data['payDue']),
    );
  }
}

class AdminTeacherReplaceResult {
  final String? error;
  final int moved;
  final int conflicts;
  final int kept;

  const AdminTeacherReplaceResult({
    this.error,
    this.moved = 0,
    this.conflicts = 0,
    this.kept = 0,
  });
}
