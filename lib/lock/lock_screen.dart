import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import 'lock.dart';

/// Over the whole app, in MaterialApp.builder, so above every page and dialog. What's under it is kept, but until the
/// [lock] is open it isn't drawn, read out, tapped or typed in.
class LockCover extends StatelessWidget {
  const LockCover({super.key, required this.lock, required this.child});
  final Lock lock;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lock,
    builder: (context, _) {
      final open = lock.state == LockState.open;
      return Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: !open,
            child: TickerMode(
              enabled: open,
              child: ExcludeFocus(
                excluding: !open,
                child: _HoldsBack(open: open, child: child),
              ),
            ),
          ),
          if (!open) _LockScreen(lock),
        ],
      );
    },
  );
}

/// From Android 13 on, the phone does Back itself unless the app says it has somewhere to go back to, and then a swipe
/// goes straight to the page. So a locked app says it has nowhere.
class _HoldsBack extends StatefulWidget {
  const _HoldsBack({required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  State<_HoldsBack> createState() => _HoldsBackState();
}

class _HoldsBackState extends State<_HoldsBack> {
  bool _canGoBack = false;

  @override
  void didUpdateWidget(_HoldsBack old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) SystemNavigator.setFrameworkHandlesBack(widget.open && _canGoBack);
  }

  @override
  Widget build(BuildContext context) => NotificationListener<NavigationNotification>(
    onNotification: (page) {
      _canGoBack = page.canHandlePop;
      return !widget.open; // held here, or on to the phone
    },
    child: widget.child,
  );
}

/// No Scaffold: messages meant for the pages under it would show on that.
class _LockScreen extends StatelessWidget {
  const _LockScreen(this.lock);
  final Lock lock;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: lock.state == LockState.covered
        ? null
        : SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Semantics(
                    header: true,
                    child: Text('Sanguity is locked', style: Theme.of(context).textTheme.headlineSmall),
                  ),
                  if (lock.said case final said?) Semantics(liveRegion: true, child: Text(said)),
                  FilledButton(autofocus: true, onPressed: lock.unlock, child: const Text('Unlock')),
                ],
              ),
            ),
          ),
  );
}
