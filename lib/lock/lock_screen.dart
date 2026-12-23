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
                child: _Page(open: open, child: child),
              ),
            ),
          ),
          if (!open) _LockScreen(lock),
        ],
      );
    },
  );
}

/// What's under the lock. It gets a real keyboard's keys back once it's open, and Back too: from Android 13 on, the phone
/// does Back itself unless the app says it has somewhere to go back to, and then a swipe goes straight to the page. So a
/// locked app says it has nowhere.
class _Page extends StatefulWidget {
  const _Page({required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final _keys = FocusScopeNode();
  bool _canGoBack = false;

  @override
  void didUpdateWidget(_Page old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    SystemNavigator.setFrameworkHandlesBack(widget.open && _canGoBack);
    if (!widget.open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keys.requestFocus(); // refused before
    });
  }

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<NavigationNotification>(
    onNotification: (page) {
      _canGoBack = page.canHandlePop;
      return !widget.open; // held here, or on to the phone
    },
    child: FocusScope(node: _keys, child: widget.child),
  );
}

/// No Scaffold: messages meant for the pages under it would show on that.
class _LockScreen extends StatefulWidget {
  const _LockScreen(this.lock);
  final Lock lock;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final _keys = FocusScopeNode();

  @override
  void initState() {
    super.initState();
    _keys.requestFocus(); // the page under it has the keys, and wouldn't let the button have them by itself
  }

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FocusScope(
    node: _keys,
    child: Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: widget.lock.state == LockState.covered ? null : _locked(context),
    ),
  );

  /// Named as a page is, so a screen reader says it when it comes.
  Widget _locked(BuildContext context) => Semantics(
    scopesRoute: true,
    namesRoute: true,
    explicitChildNodes: true,
    label: 'Sanguity is locked',
    child: SafeArea(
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
            if (widget.lock.said case final said?) Semantics(liveRegion: true, child: Text(said)),
            FilledButton(autofocus: true, onPressed: widget.lock.unlock, child: const Text('Unlock')),
          ],
        ),
      ),
    ),
  );
}
