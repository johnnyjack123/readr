import 'package:flutter_test/flutter_test.dart';
import 'package:readr/data/sync/hlc.dart';

void main() {
  const node = 'ab12cd34';
  const wall = 1000000;
  final realClock = Hlc.wallClock;
  setUp(() => Hlc.wallClock = () => wall);
  tearDown(() => Hlc.wallClock = realClock);

  test('a clock from the far future moves this one at most a day ahead', () {
    final hlc = Hlc(node);
    hlc.receive(Hlc.format(999999999999999, 99999, 'ffffffff'));
    expect(hlc.last, Hlc.format(wall + Hlc.maxAheadMs, 1, node));
    expect(hlc.now(), Hlc.format(wall + Hlc.maxAheadMs, 2, node));
  });

  test('clocks within the day are followed exactly', () {
    final hlc = Hlc(node);
    hlc.receive(Hlc.format(wall + 5000, 7, 'ffffffff'));
    expect(hlc.now(), Hlc.format(wall + 5000, 9, node));
  });

  test('a full counter carries into the next millisecond', () {
    final hlc = Hlc(node, last: Hlc.format(wall, 99999, node));
    expect(hlc.now(), Hlc.format(wall + 1, 0, node));
    hlc.receive(Hlc.format(wall + 1, 99999, 'ffffffff'));
    expect(hlc.last, Hlc.format(wall + 2, 0, node));
  });
}
