import 'dart:async';

import 'package:flutter/widgets.dart';

import '../desktop/desktop_background_service.dart';

/// Rebuilds only its own subtree once per second.
///
/// Screens that show a live countdown or clock used to call `setState` on the
/// whole screen from a one-second timer, which rebuilt every card on the page
/// once a second even though only a few digits had changed. Wrapping just the
/// part that shows time in this widget keeps that tick local, so the rest of
/// the screen keeps its element tree and does not relayout.
///
/// The tick pauses while the desktop window is hidden, matching what the
/// screens did before.
typedef TickingWidgetBuilder = Widget Function(BuildContext context, DateTime now);

class SecondTicker extends StatefulWidget {
  const SecondTicker({super.key, required this.builder});

  final TickingWidgetBuilder builder;

  @override
  State<SecondTicker> createState() => _SecondTickerState();
}

class _SecondTickerState extends State<SecondTicker> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    DesktopBackgroundService.instance.isWindowVisibleNotifier.addListener(
      _syncTicker,
    );
    _syncTicker();
  }

  @override
  void dispose() {
    DesktopBackgroundService.instance.isWindowVisibleNotifier.removeListener(
      _syncTicker,
    );
    _timer?.cancel();
    super.dispose();
  }

  void _syncTicker() {
    final visible =
        DesktopBackgroundService.instance.isWindowVisibleNotifier.value;
    if (visible) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (!DesktopBackgroundService.instance.isWindowVisibleNotifier.value) {
          return;
        }
        setState(() => _now = DateTime.now());
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}
