import 'package:flutter/widgets.dart';

import '../../app/repositories.dart';

/// Measures one sitting with a book for the statistics. Leaving the app
/// closes the running session and coming back opens a new one, so time in
/// the background never counts as reading.
class SessionTracker {
  SessionTracker(this._repo, this._bookId, double Function() percent) : _percentNow = percent {
    _begin();
    _lifecycle = AppLifecycleListener(onHide: () => _close(), onShow: _begin);
  }

  final ReadingRepo _repo;
  final String _bookId;
  final double Function() _percentNow;
  late final AppLifecycleListener _lifecycle;
  DateTime? _start;
  double _startPercent = 0;
  int _turns = 0;

  void _begin() {
    _start = DateTime.now();
    _startPercent = _percentNow();
    _turns = 0;
  }

  void pageTurned() => _turns++;

  void _close([double? percent]) {
    final start = _start;
    if (start == null) return;
    _start = null;
    _repo.logSession(
      bookId: _bookId,
      start: start,
      end: DateTime.now(),
      pagesTurned: _turns,
      startPercent: _startPercent,
      endPercent: percent ?? _percentNow(),
    );
  }

  void end(double percent) {
    _close(percent);
    _lifecycle.dispose();
  }
}
