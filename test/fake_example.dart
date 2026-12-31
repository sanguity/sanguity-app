import 'dart:io';

import 'fake_adding.dart' show FakeAdding, answered, but;
import 'fake_meds.dart' hide answered;
import 'fake_world.dart';

/// An engine that takes the made-up records in, as it did for scripts/make_add_answers.py: read at once, or after [reads]
/// looks, and saved. What a medication's schedule says then is of another one, which nobody here looks at.
FakeAdding takesExample({int reads = 0}) {
  var left = reads, isSaved = false;
  Object now() => isSaved
      ? (200, {...answered('mychart.review.saved')})
      : left-- > 0
      ? (200, answered('mychart.reading'))
      : but('mychart.review', const {});
  return FakeAdding({
    'GET jobs/1/review': now,
    'POST jobs/1/add': () {
      isSaved = true;
      return now();
    },
  });
}

/// The same for all that's asked of it on the way, with Today as Ben's: its doses, and that there's no backup yet.
void playsExample(World world, {int reads = 0}) => world
  ..imports = takesExample(reads: reads)
  ..meds = (FakeMeds({'GET overview': 'bens.overview', 'GET medications': 'ben.list'})
    ..has(page: 'ben.lisinopril', lines: 'ben.lisinopril.schedule')
    ..next.add('plan.added'));

/// What the app keeps of them; null: nothing.
String? keptOf(Directory folder) {
  final file = File('${folder.path}/example.json');
  return file.existsSync() ? file.readAsStringSync() : null;
}
