import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../look.dart';

/// How somebody is greeted at that [hour] of the phone's clock.
String greetingAt(int hour) => switch (hour) {
  >= 4 && < 12 => 'Good morning',
  >= 12 && < 17 => 'Good afternoon',
  _ => 'Good evening',
};

/// Today's heading, in the bar: a greeting with the name of the person whose records these are, another one as the hours go
/// by. On two lines at most: the rest of a very long name is cut for the eye, not for a screen reader.
class Greeting extends StatefulWidget {
  const Greeting(this.name, {super.key, required this.now, required this.beside});
  final String name;

  /// The phone's clock.
  final DateTime Function() now;

  /// How much narrower than a page its place is.
  final double beside;

  @override
  State<Greeting> createState() => _GreetingState();
}

class _GreetingState extends State<Greeting> with WidgetsBindingObserver {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wait();
  }

  void _wait() {
    _clock?.cancel();
    final now = widget.now();
    final next = [
      for (final hour in const [4, 12, 17, 28]) DateTime(now.year, now.month, now.day, hour),
    ].firstWhere((it) => it.isAfter(now));
    _clock = Timer(next.difference(now) + const Duration(seconds: 1), _drawAnew);
  }

  void _drawAnew() {
    _wait();
    setState(() {});
  }

  /// No timer runs while the phone sleeps.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _drawAnew();
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final said = '${greetingAt(widget.now().hour)}, ${widget.name}';
    // So small that "Good afternoon," is on one line, and the name has the other
    final measured = said.replaceFirst(' ', '_');
    return Semantics(
      header: true,
      child: Text(
        said,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Look.headlineOf(context, measured, beside: widget.beside),
      ),
    );
  }
}
