/// Hybrid logical clock producing fixed-width, lexicographically sortable
/// strings: `<ms:15>:<counter:5>:<node:8>` (see docs/SYNC.md §2).
class Hlc {
  Hlc(this.node, {String? last}) {
    final parsed = last == null ? null : parse(last);
    if (parsed != null) {
      _ms = parsed.ms;
      _counter = parsed.counter;
    }
  }

  /// 8 lowercase hex chars identifying this device.
  final String node;
  int _ms = 0;
  int _counter = 0;

  /// Injectable for tests.
  static int Function() wallClock = () => DateTime.now().millisecondsSinceEpoch;

  /// How far a received clock may move this one past the wall clock (as on
  /// the server, SYNC.md §2): a record with a clock from the far future must
  /// not drag every later edit of this device along.
  static const maxAheadMs = 24 * 60 * 60 * 1000;

  static const _maxCounter = 99999;

  /// The most recent clock issued or observed.
  String get last => format(_ms, _counter, node);

  /// A new clock strictly greater than every clock issued or received so far.
  String now() {
    final wall = wallClock();
    if (wall > _ms) {
      _ms = wall;
      _counter = 0;
    } else {
      _counter++;
    }
    _carry();
    return format(_ms, _counter, node);
  }

  /// Advances this clock past a [remote] clock so later local edits win over
  /// everything already seen.
  void receive(String remote) {
    final r = parse(remote);
    if (r == null) return;
    final wall = wallClock();
    // A clock cut back to the limit brings no counter of its own.
    final seen = r.ms > wall + maxAheadMs ? (ms: wall + maxAheadMs, counter: 0) : (ms: r.ms, counter: r.counter);
    final ms = [wall, _ms, seen.ms].reduce((a, b) => a > b ? a : b);
    if (ms == _ms && ms == seen.ms) {
      _counter = (_counter > seen.counter ? _counter : seen.counter) + 1;
    } else if (ms == _ms) {
      _counter++;
    } else if (ms == seen.ms) {
      _counter = seen.counter + 1;
    } else {
      _counter = 0;
    }
    _ms = ms;
    _carry();
  }

  /// A counter past five digits carries into the next millisecond, so the
  /// clock keeps its width (the server refuses anything else) and its order.
  void _carry() {
    if (_counter <= _maxCounter) return;
    _ms++;
    _counter = 0;
  }

  static String format(int ms, int counter, String node) =>
      '${ms.toString().padLeft(15, '0')}:${counter.toString().padLeft(5, '0')}:$node';

  static ({int ms, int counter, String node})? parse(String s) {
    final parts = s.split(':');
    if (parts.length != 3) return null;
    final ms = int.tryParse(parts[0]);
    final counter = int.tryParse(parts[1]);
    if (ms == null || counter == null) return null;
    return (ms: ms, counter: counter, node: parts[2]);
  }

  /// Millisecond part of a clock, or 0 when unparsable.
  static int millisOf(String clock) => parse(clock)?.ms ?? 0;
}
