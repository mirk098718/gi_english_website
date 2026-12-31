import 'package:flutter/material.dart';
import 'package:gi_english_website/class/BusinessInfo.dart';
import 'package:gi_english_website/class/OnlinePlan.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/MyWidget.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/util/SiteLayout.dart';
import 'package:gi_english_website/widget/MobileSchoolLayout.dart';
import 'package:gi_english_website/widget/SiteFooter.dart';
import 'package:gi_english_website/widget/WebSchoolLayout.dart';

enum SitePolicyKind { terms, privacy, refund }

/// 이용약관, 개인정보처리방침, 취소·환불 규정.
class SitePolicyPage extends StatelessWidget {
  final SitePolicyKind kind;

  const SitePolicyPage({Key? key, required this.kind}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final body = SitePolicyBody(kind: kind);
    if (!useMobileSchoolLayout(context)) {
      return WebSchoolLayout(
        content: SingleChildScrollView(
          child: Column(
            children: [
              body,
              MyWidget.footer(),
            ],
          ),
        ),
      );
    }
    return MobileSchoolLayout(
      content: SingleChildScrollView(child: body),
    );
  }
}

class SitePolicyBody extends StatelessWidget {
  final SitePolicyKind kind;

  const SitePolicyBody({Key? key, required this.kind}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final sections = _sections();
    return Container(
      width: double.infinity,
      color: Palette.white,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, _title()),
                style: const TextStyle(
                  fontFamily: 'Jalnan',
                  fontSize: 24,
                  color: Palette.navy,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr(context, BusinessInfo.online.policyLabel),
                style: const TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: 13,
                  color: Palette.grey600,
                ),
              ),
              const SizedBox(height: 20),
              for (final section in sections) ...[
                Text(
                  tr(context, section.title),
                  style: const TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Palette.grey900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(context, section.body),
                  style: const TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontSize: 14,
                    height: 1.7,
                    color: Palette.grey800,
                  ),
                ),
                const SizedBox(height: 22),
              ],
              PolicyLinks(color: Palette.secondaryDark),
            ],
          ),
        ),
      ),
    );
  }

  String _title() {
    switch (kind) {
      case SitePolicyKind.terms:
        return '이용약관';
      case SitePolicyKind.privacy:
        return '개인정보처리방침';
      case SitePolicyKind.refund:
        return '취소·환불 규정';
    }
  }

  List<_PolicySection> _sections() {
    switch (kind) {
      case SitePolicyKind.terms:
        return _terms;
      case SitePolicyKind.privacy:
        return _privacy;
      case SitePolicyKind.refund:
        return _refund;
    }
  }
}

class _PolicySection {
  final String title;
  final String body;
  const _PolicySection(this.title, this.body);
}

final _terms = [
  _PolicySection(
    '1. 목적',
    '이 약관은 글림교육(이하 회사)이 운영하는 사이트에서 제공하는 온라인 수업, 회원 서비스, 결제의 이용 조건을 정합니다.',
  ),
  _PolicySection(
    '2. 서비스',
    '글림교육은 단계별 영문법 인강, 인강과 원어민 화상 회화 패키지, 원어민 화상 1:1 회화, 주니어 수업, 재원생 프리토킹을 안내하고 판매합니다. 일부 상품은 준비 중이라 온라인 결제가 닫혀 있을 수 있습니다.',
  ),
  _PolicySection(
    '3. 회원',
    '수강은 회원 가입 후 이용합니다. 회원은 본인의 이메일과 비밀번호를 관리하고, 가입 정보가 바뀌면 수정해야 합니다. 미성년자는 보호자 이름과 연락처를 함께 등록합니다.',
  ),
  _PolicySection(
    '4. 결제와 수강',
    '결제가 완료되면 내 강의실에 해당 과정이 배정됩니다. 표시 금액은 해당 상품의 판매가입니다. 수강 기간과 환불은 취소·환불 규정을 따릅니다.',
  ),
  _PolicySection(
    '5. 수업 이용',
    '화상 수업은 예약한 시간에 진행합니다. 예약은 수업 시작 3시간 전까지 취소하거나 시간을 옮길 수 있습니다. 인강과 퀴즈는 수강 기간 안에서 이용합니다.',
  ),
  _PolicySection(
    '6. 콘텐츠',
    '인강, 교재, 퀴즈, 과제 자료의 권리는 글림교육에 있습니다. 수강생은 본인 학습을 위해서만 이용하고, 자료를 복제하거나 다른 사람에게 배포할 수 없습니다.',
  ),
  _PolicySection(
    '7. 문의',
    '약관과 수강에 관한 문의는 이메일 ${BusinessInfo.online.email} 또는 전화 ${BusinessInfo.online.phone}으로 받습니다.',
  ),
];

final _privacy = [
  _PolicySection(
    '1. 수집하는 개인정보',
    '회원 가입과 수강에 이름, 이메일, 비밀번호, 닉네임, 휴대폰 번호, 프로필 사진을 수집합니다. 미성년자는 보호자 이름과 보호자 연락처를 함께 받습니다. 결제 시 상품, 금액, 결제 상태가 저장됩니다. 카드 번호는 결제대행사가 처리하며 글림교육 서버에 저장하지 않습니다. 수업 중에는 예약, 출석, 학습 진도, 과제, 피드백, 별점이 저장됩니다.',
  ),
  _PolicySection(
    '2. 이용 목적',
    '수집한 정보는 회원 확인, 수업 배정과 진행, 화상 수업 예약 안내, 결제와 환불, 학습 관리, 문의 응대에 사용합니다.',
  ),
  _PolicySection(
    '3. 보관 기간',
    '회원 정보는 탈퇴할 때까지 보관합니다. 계약과 결제 기록은 전자상거래법에 따라 5년, 소비자 불만과 분쟁 기록은 3년 보관합니다. 보관 기간이 끝나면 지체 없이 파기합니다.',
  ),
  _PolicySection(
    '4. 처리 위탁',
    '서비스 운영을 위해 Google Firebase에 회원·수업 데이터를 보관하고, 토스페이먼츠에 결제를 맡기며, 솔라피에 수업 안내 문자와 알림톡 발송을 맡깁니다. 위탁한 업무 범위에서만 개인정보를 처리합니다.',
  ),
  _PolicySection(
    '5. 이용자의 권리',
    '회원은 자신의 개인정보를 열람하고 수정을 요청할 수 있습니다. 탈퇴하면 회원 정보를 삭제합니다. 법령에 따라 보관해야 하는 결제 기록은 그 기간 동안 남습니다.',
  ),
  _PolicySection(
    '6. 문의',
    '개인정보 문의는 대표 ${BusinessInfo.online.representative}, 이메일 ${BusinessInfo.online.email}, 전화 ${BusinessInfo.online.phone}으로 받습니다.',
  ),
];

final _refund = [
  const _PolicySection(
    '1. 적용 범위',
    '이 규정은 사이트에서 결제한 온라인 상품에 적용됩니다. 대상은 단계별 영문법 인강, 인강+원어민 화상 패키지, 원어민 화상 1:1 회화, 주니어 수업, 재원생 프리토킹입니다.',
  ),
  const _PolicySection(
    '2. 수업 시작의 기준',
    '화상 수업은 해당 회차 수업이 시작된 때를 수업 시작으로 봅니다. 인강은 강의를 처음 연 때를 수강 시작으로 봅니다. 인강+화상 패키지는 인강을 열거나 화상 수업을 시작한 때 중 빠른 때를 수업 시작으로 봅니다.',
  ),
  const _PolicySection(
    '3. 수업 시작 전 전액 환불',
    '첫 수업이 시작되기 전에 환불을 신청하면 결제 금액 전액을 환불합니다. 인강만 상품은 강의를 한 편도 열지 않은 경우, 화상이 포함된 상품은 화상 수업을 한 번도 시작하지 않고 패키지 인강도 열지 않은 경우에 전액 환불합니다.',
  ),
  _PolicySection(
    '4. 수업 진행 후 남은 회차 환불',
    '수업이 시작된 뒤에는 이미 진행한 회차를 빼고 남은 회차만 환불합니다. 환불액 = 결제 금액 × 남은 회차 ÷ 구매 회차입니다. 남은 회차 = 구매 회차 − 진행한 회차입니다. 원 단위 아래는 버립니다.\n'
        '진행한 회차는 수업이 시작된 회차입니다. 예약 시작 시각이 지났는데 수강생이 들어오지 않은 회차도 진행한 회차로 봅니다.\n'
        '인강+화상 패키지에서 인강만 연 경우에는, 연 인강 편수와 진행한 화상 회차 중 더 큰 수를 진행한 회차로 봅니다. 패키지는 인강 편수와 화상 회차가 같습니다.',
  ),
  _PolicySection(
    '5. 인강의 수강 기간',
    '인강만 상품의 수강 기간은 결제일부터 ${OnlinePlan.lectureAccessWeeks}주입니다. 이 기간 동안 해당 레벨 인강 ${OnlinePlan.lessonsPerLevel}편과 퀴즈를 들을 수 있습니다. 기간이 끝나면 연장을 결제해야 이어서 들을 수 있습니다.\n'
        '인강만 상품을 시작한 뒤의 환불은 남은 수강 기간을 기준으로 합니다. 환불액 = 결제 금액 × 남은 일수 ÷ 전체 수강 일수(${OnlinePlan.lectureAccessWeeks}주)입니다. 남은 일수가 없으면 환불하지 않습니다.\n'
        '인강+화상 패키지의 수강 기간은 결제일부터 구매한 회차마다 ${EnrollmentService.deadlineWeeksPerSession}주입니다. 예를 들어 8회 패키지는 16주입니다. 이 기간 동안 패키지에 포함된 인강과 화상 수업을 이용합니다. 기간이 지난 패키지 인강도 연장을 결제해야 이어서 들을 수 있습니다.',
  ),
  const _PolicySection(
    '6. 예약 취소와 결제 환불',
    '화상 수업 예약은 수업 시작 3시간 전까지 취소하거나 시간을 옮길 수 있습니다. 예약을 취소하면 그 회차를 다시 신청할 수 있습니다. 예약 취소만으로 결제 금액이 환불되지는 않으며, 결제 환불은 이 규정의 남은 회차 기준으로 신청합니다.',
  ),
  const _PolicySection(
    '7. 연장 결제',
    '수강 기간이 끝난 뒤 연장 결제를 하고 추가 수업을 시작하기 전이면, 그 연장 결제 금액은 전액 환불합니다. 연장한 수업을 시작한 뒤에는 남은 회차 또는 남은 기간 기준으로 환불합니다.',
  ),
  _PolicySection(
    '8. 신청 방법과 처리',
    '환불은 결제한 회원 이름, 연락처, 상품명을 적어 이메일 ${BusinessInfo.online.email} 또는 전화 ${BusinessInfo.online.phone}으로 신청합니다. 글림교육은 신청을 확인한 날부터 3영업일 안에 결제 취소를 진행합니다. 카드 결제는 같은 카드로 취소되며, 카드사 반영까지는 카드사 일정에 따라 며칠이 더 걸릴 수 있습니다.',
  ),
];
