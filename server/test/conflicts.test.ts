import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { detectConflicts, type SyncRecord } from '../src/sync/merge.js';
import { clock, createTestServer, register, syncCall, type TestServer, type WireRecord } from './helpers.js';

const A = 'aaaaaaaa';
const B = 'bbbbbbbb';

function stored(type: string, field: string, value: unknown, at: string): SyncRecord {
  return { type, id: 'r1', fields: { [field]: value }, clocks: { [field]: at } };
}

test('detectConflicts: every tracked field is detected', () => {
  const cases: [string, string][] = [
    ['annotation', 'text'],
    ['annotation', 'note'],
    ['bookmark', 'label'],
    ['book', 'title'],
    ['book', 'author'],
    ['collection', 'name'],
  ];
  for (const [type, field] of cases) {
    const found = detectConflicts(stored(type, field, 'server', clock(20, 0, B)), {
      type,
      id: 'r1',
      fields: { [field]: 'client' },
      clocks: { [field]: clock(30, 0, A) },
      base: { [field]: clock(10, 0, A) },
    });
    assert.equal(found.length, 1, `${type}.${field}`);
    assert.deepEqual(found[0], {
      field,
      stored: { value: 'server', clock: clock(20, 0, B) },
      pushed: { value: 'client', clock: clock(30, 0, A) },
    });
  }
});

test('detectConflicts: negative cases', () => {
  const server = stored('book', 'title', 'Dune', clock(20, 0, B));
  const push = (fields: Record<string, unknown>, base: Record<string, string | null> | undefined, type = 'book'): number =>
    detectConflicts(type === 'book' ? server : { ...server, type }, {
      type,
      id: 'r1',
      fields,
      clocks: Object.fromEntries(Object.keys(fields).map((k) => [k, clock(30, 0, A)])),
      base,
    }).length;

  assert.equal(push({ title: 'Dune 2' }, { title: clock(20, 0, B) }), 0, 'base equals stored clock');
  assert.equal(push({ title: 'Dune' }, { title: clock(10, 0, A) }), 0, 'same value');
  assert.equal(
    detectConflicts(stored('book', 'title', 'Dune 1', clock(20, 0, A)), {
      type: 'book',
      id: 'r1',
      fields: { title: 'Dune 2' },
      clocks: { title: clock(30, 0, A) },
      base: { title: clock(10, 0, A) },
    }).length,
    0,
    'same device retrying with a stale base',
  );
  assert.equal(push({ description: 'x' }, { description: null }), 0, 'field not tracked');
  assert.equal(push({ title: 'x' }, { title: null }, 'progress'), 0, 'type not tracked');
  assert.equal(detectConflicts(null, { type: 'book', id: 'r1', fields: { title: 'x' }, clocks: { title: clock(1) } }).length, 0, 'new record');
  assert.equal(
    detectConflicts({ type: 'book', id: 'r1', fields: { author: 'X' }, clocks: { author: clock(1) } }, {
      type: 'book',
      id: 'r1',
      fields: { title: 'x' },
      clocks: { title: clock(2) },
      base: { title: null },
    }).length,
    0,
    'stored record has no clock for the field',
  );
});

let server: TestServer;
let token: string;

before(async () => {
  server = await createTestServer();
  token = (await register(server.app)).token;
});

after(async () => {
  await server.close();
});

test('concurrent title edits create a conflict record and still apply LWW', async () => {
  const c0 = clock(1000, 0, A);
  await syncCall(server.app, token, {
    device: A,
    cursor: 0,
    changes: [{ type: 'book', id: 'dune', fields: { title: 'Dune' }, clocks: { title: c0 }, base: { title: null } }],
  });

  // Device B synced c0 and renames the book.
  const cB = clock(2000, 0, B);
  const fromB = await syncCall(server.app, token, {
    device: B,
    cursor: 0,
    changes: [{ type: 'book', id: 'dune', fields: { title: 'Dune (Roman)' }, clocks: { title: cB }, base: { title: c0 } }],
  });
  assert.ok(!fromB.changes.some((r) => r.type === 'conflict'), 'B edited the latest version: no conflict');

  // Device A was offline, also edited from c0.
  const cA = clock(3000, 0, A);
  const fromA = await syncCall(server.app, token, {
    device: A,
    cursor: 0,
    changes: [{ type: 'book', id: 'dune', fields: { title: 'Dune – Der Wüstenplanet' }, clocks: { title: cA }, base: { title: c0 } }],
  });

  const book = fromA.changes.find((r) => r.id === 'dune') as WireRecord;
  assert.equal(book.fields.title, 'Dune – Der Wüstenplanet', 'greater clock wins');

  const conflicts = fromA.changes.filter((r) => r.type === 'conflict');
  assert.equal(conflicts.length, 1);
  const conflict = conflicts[0] as WireRecord;
  assert.equal(conflict.fields.recordType, 'book');
  assert.equal(conflict.fields.recordId, 'dune');
  assert.equal(conflict.fields.field, 'title');
  assert.equal(conflict.fields.resolved, false);
  assert.equal(typeof conflict.fields.createdAt, 'number');
  assert.deepEqual(conflict.fields.candidates, [
    { value: 'Dune (Roman)', clock: cB, device: B },
    { value: 'Dune – Der Wüstenplanet', clock: cA, device: A },
  ]);
  assert.match(conflict.clocks.recordType ?? '', /:00server$/);

  const bookIndex = fromA.changes.indexOf(book);
  assert.ok(fromA.changes.indexOf(conflict) > bookIndex, 'conflict is sequenced after the record');
});

test('an older concurrent edit still raises a conflict but loses LWW', async () => {
  await syncCall(server.app, token, {
    device: A,
    cursor: 0,
    changes: [{ type: 'collection', id: 'col', fields: { name: 'Neu' }, clocks: { name: clock(5000, 0, A) }, base: { name: null } }],
  });
  const res = await syncCall(server.app, token, {
    device: B,
    cursor: 0,
    changes: [{ type: 'collection', id: 'col', fields: { name: 'Alt' }, clocks: { name: clock(4000, 0, B) }, base: { name: null } }],
  });
  const collection = res.changes.find((r) => r.id === 'col') as WireRecord;
  assert.equal(collection.fields.name, 'Neu');
  assert.equal(res.changes.filter((r) => r.type === 'conflict' && r.fields.recordId === 'col').length, 1);
});

test('a retried push of the same change does not create a conflict', async () => {
  const change = {
    type: 'bookmark',
    id: 'bm',
    fields: { label: 'Kapitel 3' },
    clocks: { label: clock(6000, 0, A) },
    base: { label: null },
  };
  const first = await syncCall(server.app, token, { device: A, cursor: 0, changes: [change] });
  const retry = await syncCall(server.app, token, { device: A, cursor: first.cursor, changes: [change] });
  assert.deepEqual(retry.changes, []);
});
