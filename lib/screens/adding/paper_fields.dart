import 'dart:async';

import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../when.dart';
import '../choose.dart';
import '../frame.dart';
import '../page.dart';
import 'add_page.dart' show WithFoot;

/// What a paper is called.
class PaperTitle extends StatelessWidget {
  const PaperTitle(this.controller, {super.key, this.enabled = true});
  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    textCapitalization: TextCapitalization.sentences,
    maxLength: 200,
    // As high as a long one needs, and still one line
    maxLines: null,
    keyboardType: TextInputType.text,
    textInputAction: TextInputAction.done,
    inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
    enableIMEPersonalizedLearning: false, // it's of a person's records
    decoration: const InputDecoration(labelText: 'Title', counterText: ''),
  );
}

/// The day that's written on it; null until one is chosen.
class PaperDay extends StatelessWidget {
  const PaperDay(this.day, {super.key, required this.now, required this.choose});
  final DateTime? day;
  final DateTime Function() now;

  /// null: not just now.
  final void Function(DateTime? day)? choose;

  Future<void> _ask(BuildContext context) async {
    final now = this.now(), today = DateTime(now.year, now.month, now.day);
    final chosen = await chooseDay(context, day ?? today, first: DateTime(1900), last: today);
    if (chosen != null && context.mounted) choose?.call(chosen);
  }

  @override
  Widget build(BuildContext context) => Chosen(
    label: 'The date on the paper',
    value: day == null ? "Not set. Today's date will be used." : When(isoDay(day!)).said(context),
    choose: choose == null ? null : () => unawaited(_ask(context)),
    clear: day == null || choose == null ? null : () => choose!(null),
    clears: 'Clear the date',
  );
}

/// That papers are documents of [who]'s now.
class PapersSaved extends StatelessWidget {
  const PapersSaved(this.titles, {super.key, this.said, required this.who, required this.see, required this.done});
  final List<String> titles;

  /// What was saved in the engine's words, which has the title of a single one; null: it told none.
  final String? said;
  final String who;

  /// To the one it is; null: there are several, or nobody knows which.
  final VoidCallback? see;
  final VoidCallback done;

  @override
  Widget build(BuildContext context) => WithFoot(
    foot: [
      if (see != null) FilledButton(onPressed: see, child: const Text('See it')),
      see == null
          ? FilledButton(onPressed: done, child: const Text('Done'))
          : OutlinedButton(onPressed: done, child: const Text('Done')),
    ],
    children: [
      const Heading('Saved'),
      if (said case final said?) Text(said),
      if (said == null || titles.length > 1)
        for (final title in titles) Text(title),
      Text("In $who's documents now. To take ${titles.length > 1 ? 'them' : 'it'} out again, $toAddedSaid."),
    ],
  );
}
