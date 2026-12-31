/// 사업자등록증에 적는 정보. 온라인 프로그램과 학원은 사업자가 다르다.
class BusinessListing {
  final String name;
  final String representative;
  final String registrationNumber;
  final String address;
  final String phone;
  final String email;

  const BusinessListing({
    required this.name,
    required this.representative,
    required this.registrationNumber,
    required this.address,
    required this.phone,
    required this.email,
  });

  String get footerBlock =>
      '$address\n문의 : $phone\nemail : $email\n사업자명 : $name / 대표자명 : $representative\n사업자등록번호 : $registrationNumber';

  String get compactBlock =>
      '$name\n대표 $representative · 사업자등록번호 $registrationNumber\n$address\n문의 $phone · $email';

  String get policyLabel => '$name · $registrationNumber';
}

class BusinessInfo {
  /// 온라인 프로그램 결제 사업자. 글림교육.
  static const online = BusinessListing(
    name: '글림교육',
    representative: '김남희',
    registrationNumber: '233-08-03258',
    address: '경기도 파주시 해올2길 2 태산 W 타워 7층 701~703호 (다율동 1044)',
    phone: '031 942 0908',
    email: 'gienglish.paju@gmail.com',
  );

  /// 오프라인 학원 사업자. 글림아일랜드 어학원.
  static const academy = BusinessListing(
    name: '글림아일랜드 어학원',
    representative: '김남희',
    registrationNumber: '758-92-01933',
    address: '경기도 파주시 해올2길 2 태산 W 타워 7층 701~703호 (다율동 1044)',
    phone: '031 942 0908',
    email: 'gienglish.paju@gmail.com',
  );

  static const academyPaths = {
    '/academy',
    '/teachers',
    '/map',
    '/consultation',
    '/program',
    '/coding',
    '/nz',
    '/camp',
    '/all-day',
    '/curriculum/ele',
    '/curriculum/middle',
    '/curriculum/high',
    '/gallery',
    '/faq',
    '/board',
  };

  static bool isAcademyPath(String path) {
    final normalized = path.endsWith('/') && path.length > 1
        ? path.substring(0, path.length - 1)
        : path;
    if (normalized == '/notices' || normalized.startsWith('/notices/')) {
      return true;
    }
    return academyPaths.contains(normalized);
  }

  static BusinessListing forPath(String path) =>
      isAcademyPath(path) ? academy : online;
}
