/// 사업자등록증에 적는 학원 정보. 하단과 약관이 같은 값을 쓴다.
class BusinessInfo {
  static const name = '글림아일랜드 어학원';
  static const representative = '김남희';
  static const registrationNumber = '758-92-01933';
  static const address =
      '경기도 파주시 해올2길 2 태산 W 타워 7층 701~703호 (다율동 1044)';
  static const phone = '031 942 0908';
  static const email = 'gienglish.paju@gmail.com';

  static const footerBlock =
      '$address\n문의 : $phone\nemail : $email\n사업자명 : $name / 대표자명 : $representative\n사업자등록번호 : $registrationNumber';

  static const compactBlock =
      '$name\n대표 $representative · 사업자등록번호 $registrationNumber\n$address\n문의 $phone · $email';
}
