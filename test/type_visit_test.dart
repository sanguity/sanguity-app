import 'package:flutter_test/flutter_test.dart';

import 'fake_typing.dart';
import 'may_be_saved.dart';
import 'small_phone.dart';
import 'typing_app.dart';

void main() {
  Future<void> visit(WidgetTester tester) async {
    await tester.toType('A visit');
    await tester.chooseDay('Day', 18);
    await tester.type('What it was for', 'Checkup');
    await tester.type('Who it was with', 'Dr. Ada Quorvane');
    await tester.type('Where', 'Riverbend Clinic');
    await tester.type('Diagnosis', 'Low iron');
    await tester.type('Note', 'Come back in May.\nBring the iron tablets.');
    await tester.readBack();
  }

  testWidgets('one that may be saved, and is changed: it asks before it saves another', (tester) async {
    await openTyping(tester);
    await visit(tester);
    typing.next['save'] = [maybeSaid];
    await tester.on('Save this visit');
    typing.next['read'] = ['ben.visit'];
    await tester.type('What it was for', 'Checkup, yearly');
    await tester.readBack();
    expect(there(maybeSaid), isTrue);
    await tester.on('Save this visit');
    expect(there(againAsked), isTrue);
    await tester.on('Cancel');
    expect(typing.all('save'), hasLength(1));
    typing.next['save'] = ['ben.visit.saved'];
    await tester.on('Save this visit');
    await tester.on(again);
    expect({for (final ask in typing.all('save')) ask.once}, hasLength(2));
    expect(there('Saved'), isTrue);
  });

  testWidgets('a visit is read back above the button, saved as it was read, and undone', (tester) async {
    await openTyping(tester);
    await visit(tester);
    final said = [...recordedTyping['ben.visit']!['answer']['said'] as List].cast<String>();
    for (final line in said) {
      expect(find.text(line), findsAtLeast(1));
    }
    await tester.on('Save this visit');
    expect(typing.all('save').single.body, recordedTyping['ben.visit.saved']!['body']);
    expect(there('Saved'), isTrue);
    await tester.on('Undo');
    expect(there('Undone'), isTrue);
    await tester.on('Done');
    expect(there('Type in a visit'), isFalse);
  });

  testWidgets('with a day alone the engine says what is missing, at its field', (tester) async {
    await openTyping(tester);
    await tester.toType('A visit');
    await tester.chooseDay('Day', 18);
    await tester.readBack();
    await tester.on('Save');
    expect(wrongAt(tester, 'What it was for'), 'Write what the visit was for, or who it was with.');
    expect(there("Look at what's marked first. Nothing was saved."), isTrue);
  });

  everyoneCanUse(
    'the form for a visit',
    last: 'Cancel',
    show: (tester) async {
      await openTyping(tester);
      await visit(tester);
    },
  );
  everyoneCanUse(
    'what a visit was saved as',
    last: 'Undo',
    show: (tester) async {
      await openTyping(tester);
      await visit(tester);
      await tester.on('Save this visit');
    },
  );
}
