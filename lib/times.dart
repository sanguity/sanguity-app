/// A throwaway: how long each step of a start takes, for the timing app only.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

final _marks = <(String, int)>[], _facts = <String>[];

void mark(String what, [int? at]) {
  if (_marks.length < 150) _marks.add((what, at ?? DateTime.now().millisecondsSinceEpoch));
}

void takeTimes(Map<String, Object?> head) {
  for (final it in (head['marks'] as List? ?? const [])) {
    final [what, at] = it as List;
    mark('  py $what', at as int);
  }
  _facts.addAll((head['facts'] as List? ?? const []).cast());
}

String timesSaid() {
  final all = [..._marks]..sort((a, b) => a.$2.compareTo(b.$2));
  if (all.isEmpty) return 'nothing';
  final from = all.first.$2;
  return [
    for (final (what, at) in all) '${((at - from) / 1000).toStringAsFixed(2).padLeft(6)}  $what',
    '',
    ..._facts,
  ].join('\n');
}

Future<void> showTimes(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('How this start went'),
    content: SingleChildScrollView(child: Text(timesSaid(), style: const TextStyle(fontSize: 11))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      TextButton(
        onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: timesSaid()))),
        child: const Text('Copy'),
      ),
    ],
  ),
);
