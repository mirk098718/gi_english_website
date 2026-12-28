import 'package:flutter_test/flutter_test.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';

void main() {
  test('스케줄의 학생 이름은 8자까지 보여 준다', () {
    expect(WeekBooking.scheduleStudentName('김유진'), '김유진');
    expect(WeekBooking.scheduleStudentName('가나다라마바사아'), '가나다라마바사아');
    expect(WeekBooking.scheduleStudentName('가나다라마바사아자'), '가나다라마바사아');
    expect(WeekBooking.scheduleStudentName('Alexander'), 'Alexande');
  });
}
