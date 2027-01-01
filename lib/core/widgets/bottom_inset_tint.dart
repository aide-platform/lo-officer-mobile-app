import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Colour of the strip the app leaves free below its content (the iPhone
/// home indicator area). `null` means the page background, as on Android.
final ValueNotifier<Color?> bottomInsetTint = ValueNotifier<Color?>(null);

/// Tells [BottomInsetTint] when another page covers its page. Register it
/// in `MaterialApp.navigatorObservers`.
final RouteObserver<PageRoute<dynamic>> pageRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

bool get _tintsBottomInset =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// iOS only: while the page holding this widget is on top, paints the strip
/// below the home indicator in [color], so a bottom bar reaches the screen
/// edge instead of ending above a band of page colour. Does nothing on
/// Android, where the strip sits under the system navigation buttons.
class BottomInsetTint extends StatefulWidget {
  const BottomInsetTint({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  State<BottomInsetTint> createState() => _BottomInsetTintState();
}

class _BottomInsetTintState extends State<BottomInsetTint> with RouteAware {
  PageRoute<dynamic>? _route;
  bool _covered = false;
  bool _disposed = false;
  Color? _applied;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_tintsBottomInset) return;
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      if (_route != null) pageRouteObserver.unsubscribe(this);
      _route = route;
      pageRouteObserver.subscribe(this, route);
    }
    _sync();
  }

  @override
  void didUpdateWidget(BottomInsetTint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color != widget.color) _sync();
  }

  @override
  void didPush() {
    _covered = false;
    _sync();
  }

  @override
  void didPopNext() {
    _covered = false;
    _sync();
  }

  @override
  void didPushNext() {
    _covered = true;
    _sync();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_route != null) pageRouteObserver.unsubscribe(this);
    _sync();
    super.dispose();
  }

  /// Notifier changes are deferred to after the frame: listeners must not
  /// rebuild while this tree is being built or torn down.
  void _sync() {
    if (!_tintsBottomInset) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final wanted = (_disposed || _covered) ? null : widget.color;
      if (wanted != null) {
        bottomInsetTint.value = wanted;
        _applied = wanted;
      } else if (_applied != null) {
        // Only clear the tint this widget set; another page may own it now.
        if (bottomInsetTint.value == _applied) bottomInsetTint.value = null;
        _applied = null;
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
