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
    return format(_ms, _counter, node);
  }

  /// Advances this clock past a [remote] clock so later local edits win over
  /// everything already seen.
  void receive(String remote) {
    final r = parse(remote);
    if (r == null) return;
    final wall = wallClock();
    final ms = [wall, _ms, r.ms].reduce((a, b) => a > b ? a : b);
    if (ms == _ms && ms == r.ms) {
      _counter = (_counter > r.counter ? _counter : r.counter) + 1;
    } else if (ms == _ms) {
      _counter++;
    } else if (ms == r.ms) {
      _counter = r.counter + 1;
    } else {
      _counter = 0;
    }
    _ms = ms;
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
