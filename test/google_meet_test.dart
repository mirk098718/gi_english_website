import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gi_english_website/util/EnrollmentService.dart';
import 'package:gi_english_website/util/GoogleMeet.dart';
import 'package:gi_english_website/widget/GoogleMeetField.dart';
import 'package:gi_english_website/widget/ProfileEditDialog.dart';

const _link = 'https://meet.google.com/abc-defg-hij';

void main() {
  test('normalizes Google Meet links', () {
    expect(GoogleMeet.normalize('  '), '');
    expect(GoogleMeet.normalize(_link), _link);
    expect(GoogleMeet.normalize('meet.google.com/ABC-defg-hij'), _link);
    expect(GoogleMeet.normalize('abc-defg-hij'), _link);
    expect(GoogleMeet.normalize('$_link?authuser=1'), _link);
    expect(GoogleMeet.normalize('참가: $_link\n전화로 참가'), _link);
  });

  test('rejects links that are not Google Meet', () {
    expect(GoogleMeet.normalize('https://meet.jit.si/room'), isNull);
    expect(
      GoogleMeet.normalize('https://meet.google.com.evil.io/abc-defg-hij'),
      isNull,
    );
    expect(GoogleMeet.normalize('https://meet.google.com/'), isNull);
    expect(
      GoogleMeet.normalize('javascript://meet.google.com/abc-defg-hij'),
      isNull,
    );
    expect(GoogleMeet.linkOf('abc-defg-hij'), '');
  });

  test('picks the teacher who runs the booking', () {
    final booking = WeekBooking.fromMap('b1', {
      'teacherId': 'agnes',
      'nativeTeacherUid': 'agnes',
      'rosterTeacherId': 'owner',
    });
    expect(GoogleMeet.teacherForBooking(booking, staffUid: 'agnes'), 'agnes');
    expect(
      GoogleMeet.teacherForBooking(booking, staffUid: 'owner', isOwner: true),
      'agnes',
    );
    expect(
      GoogleMeet.teacherForBooking(
        booking,
        staffUid: 'owner',
        isOwner: true,
        viewingUid: 'agnes',
      ),
      'agnes',
    );
  });

  Future<void> openDialog(
    WidgetTester tester, {
    String? meet,
    ValueSetter<String>? onMeet,
    required VoidCallback onSaved,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ProfileEditDialog.show(
                context,
                email: 'teacher@example.com',
                googleMeetUrl: meet,
                onGoogleMeetChanged: onMeet,
                onSave:
                    ({required String nickname, Uint8List? photoBytes}) async {
                      onSaved();
                      return null;
                    },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Meet field keeps its label outside and shows save status', (
    tester,
  ) async {
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoogleMeetField(controller: ctrl)),
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.labelText, isNull);
    expect(find.text('아직 등록된 링크가 없습니다.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), _link);
    await tester.pump();
    expect(find.text('저장을 누르면 이 링크가 등록됩니다.'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GoogleMeetField(controller: ctrl, savedUrl: _link),
        ),
      ),
    );
    expect(find.text('저장된 링크입니다.'), findsOneWidget);
    expect(find.text(_link), findsOneWidget);
  });

  testWidgets('student profile dialog has no Meet field', (tester) async {
    await openDialog(tester, onSaved: () {});
    expect(find.byType(GoogleMeetField), findsNothing);
  });

  testWidgets('teacher profile dialog saves a valid Meet link', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? saved;
    var calls = 0;
    await openDialog(
      tester,
      meet: '',
      onMeet: (value) => saved = value,
      onSaved: () => calls++,
    );
    final field = find.descendant(
      of: find.byType(GoogleMeetField),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'https://zoom.us/j/1');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(calls, 0);

    await tester.enterText(field, 'meet.google.com/abc-defg-hij');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(saved, _link);
  });
}
