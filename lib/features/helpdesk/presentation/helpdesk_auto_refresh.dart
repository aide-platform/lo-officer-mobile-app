import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:liaison_officer/features/helpdesk/data/helpdesk_updates.dart';

/// Keeps an open help desk screen current even when no push reaches this
/// phone: refreshes when the app returns from the background and every
/// [interval] while the screen is on top. Stops in the background.
mixin HelpdeskAutoRefresh<T extends StatefulWidget> on State<T> {
  static const interval = Duration(seconds: 30);

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;

  /// Reloads without a spinner and keeps what is on screen if it fails.
  Future<void> refreshQuietly();

  /// A help desk push arrived for [queryId].
  void onHelpdeskPush(String? queryId) => refreshQuietly();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onShow: () {
        _refreshIfOnTop();
        _startTimer();
      },
      onHide: () => _timer?.cancel(),
    );
    HelpdeskUpdates.instance.addListener(_handlePush);
    _startTimer();
  }

  @override
  void dispose() {
    HelpdeskUpdates.instance.removeListener(_handlePush);
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _handlePush() {
    if (mounted) onHelpdeskPush(HelpdeskUpdates.instance.lastQueryId);
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => _refreshIfOnTop());
  }

  void _refreshIfOnTop() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
      refreshQuietly();
    }
  }
}
