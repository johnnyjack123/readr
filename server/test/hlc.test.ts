import assert from 'node:assert/strict';
import { test } from 'node:test';
import { formatHlc, HybridLogicalClock, isHlc, MAX_AHEAD_MS, parseHlc } from '../src/sync/hlc.js';
import { clock } from './helpers.js';

const NODE = 'ab12cd34';

function clockAt(wall: { now: number }, last?: string): HybridLogicalClock {
  return new HybridLogicalClock(NODE, () => wall.now, last);
}

test('clocks are fixed width and round-trip through parse', () => {
  const encoded = formatHlc({ ms: 1_766_236_800_000, counter: 7, node: NODE });
  assert.equal(encoded, '001766236800000:00007:ab12cd34');
  assert.deepEqual(parseHlc(encoded), { ms: 1_766_236_800_000, counter: 7, node: NODE });
  assert.ok(isHlc(encoded));
  assert.ok(isHlc('000000000000000:00000:00server'));
});

test('malformed clocks are rejected', () => {
  for (const bad of ['', '1766236800000:0:ab12cd34', '000001766236800000:00000:ab12cd34', '001766236800000:00000:AB12CD34', '001766236800000:00000:ab12cd3']) {
    assert.equal(parseHlc(bad), null, bad);
    assert.equal(isHlc(bad), false, bad);
  }
});

test('now() increments the counter within a millisecond and resets on a new one', () => {
  const wall = { now: 1000 };
  const hlc = clockAt(wall);
  assert.equal(hlc.now(), clock(1000, 0, NODE));
  assert.equal(hlc.now(), clock(1000, 1, NODE));
  wall.now = 1001;
  assert.equal(hlc.now(), clock(1001, 0, NODE));
});

test('now() never goes backwards when the wall clock does', () => {
  const wall = { now: 5000 };
  const hlc = clockAt(wall);
  const first = hlc.now();
  wall.now = 4000;
  const second = hlc.now();
  assert.ok(second > first);
  assert.equal(second, clock(5000, 1, NODE));
});

test('receive(): all three millis equal → max counter + 1', () => {
  const wall = { now: 100 };
  const hlc = clockAt(wall, clock(100, 5, NODE));
  assert.equal(hlc.receive(clock(100, 7, 'ffffffff')), clock(100, 8, NODE));
});

test('receive(): local millis largest → local counter + 1', () => {
  const wall = { now: 100 };
  const hlc = clockAt(wall, clock(200, 3, NODE));
  assert.equal(hlc.receive(clock(150, 9, 'ffffffff')), clock(200, 4, NODE));
});

test('receive(): remote millis largest → remote counter + 1', () => {
  const wall = { now: 200 };
  const hlc = clockAt(wall, clock(100, 3, NODE));
  assert.equal(hlc.receive(clock(300, 9, 'ffffffff')), clock(300, 10, NODE));
});

test('receive(): wall clock largest → counter 0', () => {
  const wall = { now: 500 };
  const hlc = clockAt(wall, clock(100, 3, NODE));
  assert.equal(hlc.receive(clock(150, 9, 'ffffffff')), clock(500, 0, NODE));
});

test('receive() makes later local clocks greater than the received one', () => {
  const wall = { now: 100 };
  const hlc = clockAt(wall);
  const remote = clock(9_999, 42, 'ffffffff');
  hlc.receive(remote);
  assert.ok(hlc.now() > remote);
});

test('string comparison orders clocks causally; missing clocks are oldest', () => {
  const sorted = [clock(2, 0), clock(1, 1), '', clock(1, 0, 'bbbbbbbb'), clock(1, 0, 'aaaaaaaa')].sort();
  assert.deepEqual(sorted, ['', clock(1, 0, 'aaaaaaaa'), clock(1, 0, 'bbbbbbbb'), clock(1, 1), clock(2, 0)]);
});

test('counter overflow carries into the next millisecond and keeps ordering', () => {
  const wall = { now: 100 };
  const hlc = clockAt(wall, clock(100, 99_999, NODE));
  const next = hlc.now();
  assert.equal(next, clock(101, 0, NODE));
  assert.ok(next > clock(100, 99_999, NODE));
});

test('a restored clock continues after the persisted value', () => {
  const wall = { now: 10 };
  const hlc = clockAt(wall, clock(50_000, 4, NODE));
  assert.equal(hlc.now(), clock(50_000, 5, NODE));
});

test('receive() runs at most a day ahead of the wall clock', () => {
  const wall = { now: 1_000_000 };
  const hlc = clockAt(wall);
  assert.equal(hlc.receive(clock(999_999_999_999_999, 99_999, 'ffffffff')), clock(wall.now + MAX_AHEAD_MS, 1, NODE));
  assert.equal(hlc.now(), clock(wall.now + MAX_AHEAD_MS, 2, NODE));
  // Within the day a remote clock is followed exactly.
  assert.equal(hlc.receive(clock(wall.now + MAX_AHEAD_MS, 5, 'ffffffff')), clock(wall.now + MAX_AHEAD_MS, 6, NODE));
});
