import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../imports.dart';
import '../../intake.dart';
import '../../look.dart';
import '../page.dart';

/// Said of an option that's the app's, on a card where the others are names out of the file or the records.
const ownSaid = 'Not a name from your files or records';

/// Up to so many options stand on the card itself.
const _most = 6;

/// A question about the file, with its options. Each tap is sent as it's made; what's marked is what will count.
class AskCard extends StatelessWidget {
  const AskCard(this.ask, this.one, {super.key});
  final Ask ask;
  final OneImport one;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final picked = one.pickOf(ask), isShort = ask.options.length <= _most;
    return Group(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                // (a line either way, so that the options stay under the finger)
                if (ask.must) Text(picked == null ? 'Answer this first' : 'Answered', style: small),
                Heading(ask.said, small: true),
                if (ask.why case final why?) Text(why, style: small),
                if (one.wrongWith(ask) case final said?) Wrong(said),
              ],
            ),
          ),
          if (isShort)
            _Options(ask, one, ask.options)
          else ...[
            _Options(ask, one, [
              for (final option in ask.options)
                if (picked is List ? picked.contains(option.value) : picked == option.value) option,
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 4),
              child: OutlinedButton(
                onPressed: one.canAnswer ? () => unawaited(_pick(context)) : null,
                child: Text('Pick from ${ask.options.length}'),
              ),
            ),
          ],
          // Of the others one is always marked, and any can take its place
          if (ask.must && picked != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(64, 48),
                  padding: const EdgeInsets.symmetric(horizontal: Look.edge),
                ),
                onPressed: one.canAnswer ? () => one.answer(ask, null) : null,
                child: const Text('Take the answer back'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pick(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _OptionSheet(ask.id, one),
  );
}

/// Rows to tap: one of them, or as many as are wanted.
class _Options extends StatelessWidget {
  const _Options(this.ask, this.one, this.options);
  final Ask ask;
  final OneImport one;
  final List<AskOption> options;

  @override
  Widget build(BuildContext context) {
    final can = one.canAnswer, picked = one.pickOf(ask);
    final isMixed = ask.options.any((it) => it.own) && ask.options.any((it) => !it.own);
    Widget? own(AskOption option) => isMixed && option.own ? const Text(ownSaid) : null;
    if (ask.many) {
      final ticked = picked as List<String>?;
      void turn(String value) {
        final now = [...?ticked];
        if (!now.remove(value)) now.add(value);
        one.answer(ask, now.isEmpty && ask.must ? null : now);
      }

      return Column(
        children: [
          for (final option in options)
            CheckboxListTile(
              key: ValueKey(option.value),
              controlAffinity: ListTileControlAffinity.leading,
              value: ticked?.contains(option.value) ?? false,
              onChanged: can ? (_) => turn(option.value) : null,
              title: Text(option.said),
              subtitle: own(option),
            ),
          CheckboxListTile(
            key: const ValueKey(0), // the options' are text, and can be any
            controlAffinity: ListTileControlAffinity.leading,
            value: ticked?.isEmpty ?? false,
            onChanged: can ? (on) => one.answer(ask, on! || !ask.must ? const <String>[] : null) : null,
            title: const Text('None of these'),
          ),
        ],
      );
    }
    return RadioGroup<String>(
      groupValue: picked as String?,
      onChanged: (value) {
        if (value != null) one.answer(ask, value);
      },
      child: Column(
        children: [
          for (final option in options)
            RadioListTile<String>(
              key: ValueKey(option.value),
              enabled: can,
              value: option.value,
              title: Text(option.said),
              subtitle: own(option),
            ),
        ],
      ),
    );
  }
}

/// All the options of a question that has many, and a search among them. It follows the question as the engine has it by now.
class _OptionSheet extends StatefulWidget {
  const _OptionSheet(this.id, this.one);
  final String id;
  final OneImport one;

  @override
  State<_OptionSheet> createState() => _OptionSheetState();
}

class _OptionSheetState extends State<_OptionSheet> {
  String _words = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.one,
    builder: (context, _) {
      final one = widget.one;
      final ask = one.step == AddStep.review
          ? one.review?.asks.where((it) => it.id == widget.id).firstOrNull
          : null;
      final words = _words.trim().toLowerCase();
      final found = [
        for (final option in ask?.options ?? const <AskOption>[])
          if (option.said.toLowerCase().contains(words)) option,
      ];
      return Named(
        ask?.said ?? 'Not asked any more',
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), // the keyboard
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: Look.edge),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: ask == null
                          ? const [Padding(padding: EdgeInsets.all(Look.edge), child: Said("This isn't asked any more."))]
                          : [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  spacing: 12,
                                  children: [
                                    Heading(ask.said, small: true),
                                    TextField(
                                      onChanged: (words) => setState(() => _words = words),
                                      textInputAction: TextInputAction.search,
                                      // What's in a person's file stays here: the keyboard learns nothing from it
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      enableIMEPersonalizedLearning: false,
                                      autofillHints: null,
                                      decoration: const InputDecoration(labelText: 'Search'),
                                    ),
                                    if (one.wrongWith(ask) case final said?) Wrong(said),
                                    if (found.isEmpty) const Said('Nothing found'),
                                  ],
                                ),
                              ),
                              _Options(ask, one, found),
                            ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 0),
                  child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
