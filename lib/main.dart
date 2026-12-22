import 'package:flutter/widgets.dart';

void main() => runApp(const SanguityApp());

class SanguityApp extends StatelessWidget {
  const SanguityApp({super.key});

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'Sanguity',
    color: const Color(0xFFFFFFFF),
    builder: (context, _) => const ColoredBox(
      color: Color(0xFFFFFFFF),
      child: Center(
        child: Text(
          'Sanguity',
          style: TextStyle(color: Color(0xFF000000), fontSize: 32),
        ),
      ),
    ),
  );
}
