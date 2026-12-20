import assert from 'node:assert/strict';
import { test } from 'node:test';
import { mergeRecords, type SyncRecord } from '../src/sync/merge.js';
import { clock } from './helpers.js';

// Deterministic PRNG so failures are reproducible.
function prng(seed: number): () => number {
  let state = seed;
  return () => {
    state = (state * 1_103_515_245 + 12_345) & 0x7fffffff;
    return state / 0x7fffffff;
  };
}

const KEYS = ['title', 'author', 'deleted', 'col.x', 'points'];
const NODES = ['aaaaaaaa', 'bbbbbbbb', 'cccccccc'];

function generator(seed: number): () => SyncRecord {
  const random = prng(seed);
  let unique = 0;
  return () => {
    const fields: Record<string, unknown> = {};
    const clocks: Record<string, string> = {};
    for (const key of KEYS) {
      if (random() < 0.6) {
        // A globally unique counter makes every write's clock unique, like real devices.
        clocks[key] = clock(1000 + Math.floor(random() * 5), unique++, NODES[Math.floor(random() * NODES.length)]);
        fields[key] = key === 'points' ? [random(), random()] : `${key}-${unique}`;
      }
    }
    return { type: 'book', id: 'b1', fields, clocks };
  };
}

const merge = (a: SyncRecord, b: SyncRecord): SyncRecord => mergeRecords(a, b).record;

test('merge takes the field with the greater clock and keeps a on ties', () => {
  const a: SyncRecord = { type: 'book', id: 'b', fields: { title: 'A', author: 'X' }, clocks: { title: clock(2), author: clock(5) } };
  const b: SyncRecord = { type: 'book', id: 'b', fields: { title: 'B', author: 'Y' }, clocks: { title: clock(3), author: clock(5) } };
  assert.deepEqual(merge(a, b).fields, { title: 'B', author: 'X' });
});

test('a missing clock is older than any clock', () => {
  const a: SyncRecord = { type: 'book', id: 'b', fields: { title: 'A' }, clocks: { title: clock(1) } };
  const b: SyncRecord = { type: 'book', id: 'b', fields: { author: 'Y' }, clocks: { author: clock(0) } };
  assert.deepEqual(merge(a, b), { type: 'book', id: 'b', fields: { title: 'A', author: 'Y' }, clocks: { title: clock(1), author: clock(0) } });
});

test('merge is commutative', () => {
  const next = generator(1);
  for (let i = 0; i < 500; i++) {
    const a = next();
    const b = next();
    assert.deepEqual(merge(a, b), merge(b, a));
  }
});

test('merge is associative', () => {
  const next = generator(2);
  for (let i = 0; i < 300; i++) {
    const [a, b, c] = [next(), next(), next()];
    assert.deepEqual(merge(merge(a, b), c), merge(a, merge(b, c)));
  }
});

test('merge is idempotent', () => {
  const next = generator(3);
  for (let i = 0; i < 300; i++) {
    const a = next();
    const b = next();
    const once = merge(a, b);
    assert.deepEqual(merge(a, a), a);
    assert.deepEqual(merge(once, b), once);
    assert.equal(mergeRecords(once, b).changed, false);
  }
});

test('keys such as constructor are ordinary fields', () => {
  const a: SyncRecord = { type: 'book', id: 'b', fields: {}, clocks: {} };
  const b: SyncRecord = { type: 'book', id: 'b', fields: { constructor: 'x' }, clocks: { constructor: clock(1) } };
  assert.deepEqual(merge(a, b).fields, { constructor: 'x' });
  assert.deepEqual(merge(b, a).fields, { constructor: 'x' });
});
