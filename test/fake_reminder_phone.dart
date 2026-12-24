import 'dart:async';

import 'package:sanguity_app/reminders.dart';

typedef Told = ({List<Reminder> all, List<Reminder> due, Set<int> unsure, String? zone});

/// The phone's side of the reminders, played by the test.
class FakeReminderPhone implements ReminderPhone {
  /// What it was told to set, each time.
  final told = <Told>[];
  List<String> get last => idsOf(told.last.all);

  Allowed answer = Allowed.yes;

  /// What the person says to the phone's question.
  Allowed says = Allowed.yes;
  int asked = 0, settings = 0;
  Tap? tap;

  /// While it's set, setting them takes that long; with [fails] it goes wrong.
  Completer<void>? takes;
  bool fails = false;
  late void Function() tapped, clock;

  @override
  void listen({required void Function() tapped, required void Function() clock}) {
    this.tapped = tapped;
    this.clock = clock;
  }

  @override
  Future<void> set(
    List<Reminder> all, {
    List<Reminder> due = const [],
    Set<int> unsure = const {},
    String? zone,
  }) async {
    told.add((all: all, due: due, unsure: unsure, zone: zone));
    await takes?.future;
    if (fails) throw StateError('/data/user/0');
  }

  @override
  Future<Allowed> allowed() async => answer;

  @override
  Future<Allowed> ask() async {
    asked++;
    return answer = says;
  }

  @override
  Future<void> openSettings() async => settings++;

  /// It never says which was tapped.
  bool isSilent = false;

  @override
  Future<Tap?> takeTap() async {
    if (isSilent) await Completer<void>().future;
    final it = tap;
    tap = null;
    return it;
  }
}

List<String> idsOf(List<Reminder> all) => [for (final one in all) one.id];

/// An answer's reminder, as the engine writes one.
Map<String, Object?> due(String id, String at, {String name = 'Ben', int? profile = 1}) => {
  'id': id,
  'at': at,
  'said': 'Sanguity: a dose is due for $name',
  'profile': profile,
};
Map<String, Object?> answerOf(
  List<Object?> reminders, {
  List<Object?> due = const [],
  List<Object?> notices = const [],
  List<Object?> unsure = const [],
}) => {'reminders': reminders, 'due': due, 'notices': notices, 'unsure': unsure};
