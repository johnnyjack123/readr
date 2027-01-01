import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { bearer, clock, createTestServer, register, syncCall, type TestServer } from './helpers.js';

let server: TestServer;
let token: string;

before(async () => {
  server = await createTestServer({ allowRegistration: true });
  token = (await register(server.app)).token;
});

after(async () => {
  await server.close();
});

test('pushed changes come back on pull, including the echo to the pushing device', async () => {
  const pushed = await syncCall(server.app, token, {
    device: 'aaaaaaaa',
    cursor: 0,
    changes: [
      {
        type: 'book',
        id: 'book-1',
        fields: { title: 'Dune', deleted: false, 'col.c1': true },
        clocks: { title: clock(1000), deleted: clock(1000), 'col.c1': clock(1000) },
        base: { title: null },
      },
    ],
  });
  assert.equal(pushed.changes.length, 1);
  assert.deepEqual(pushed.changes[0], {
    type: 'book',
    id: 'book-1',
    fields: { title: 'Dune', deleted: false, 'col.c1': true },
    clocks: { title: clock(1000), deleted: clock(1000), 'col.c1': clock(1000) },
  });
  assert.equal(pushed.hasMore, false);
  assert.ok(pushed.cursor > 0);
  assert.equal(typeof pushed.serverTime, 'number');

  const other = await syncCall(server.app, token, { device: 'bbbbbbbb', cursor: 0 });
  assert.deepEqual(other.changes.map((r) => r.id), ['book-1']);

  const again = await syncCall(server.app, token, { device: 'bbbbbbbb', cursor: other.cursor });
  assert.deepEqual(again.changes, []);
  assert.equal(again.cursor, other.cursor);
});

test('field-wise LWW keeps concurrent edits of different fields', async () => {
  await syncCall(server.app, token, {
    device: 'aaaaaaaa',
    cursor: 0,
    changes: [{ type: 'book', id: 'lww', fields: { title: 'Old', favorite: false }, clocks: { title: clock(10), favorite: clock(10) } }],
  });
  await syncCall(server.app, token, {
    device: 'aaaaaaaa',
    cursor: 0,
    changes: [{ type: 'book', id: 'lww', fields: { favorite: true }, clocks: { favorite: clock(20, 0, 'aaaaaaaa') } }],
  });
  await syncCall(server.app, token, {
    device: 'bbbbbbbb',
    cursor: 0,
    changes: [
      { type: 'book', id: 'lww', fields: { 'col.c2': true, favorite: false }, clocks: { 'col.c2': clock(15, 0, 'bbbbbbbb'), favorite: clock(15, 0, 'bbbbbbbb') } },
    ],
  });
  const record = server.services.records.get((await meId()).id, 'book', 'lww');
  assert.deepEqual(record?.fields, { title: 'Old', favorite: true, 'col.c2': true });
});

test('unknown record types and fields are stored and synced unchanged', async () => {
  const change = {
    type: 'futureThing',
    id: 'x1',
    fields: { nested: { a: [1, 2, { b: null }] }, 'weird.key': 'v' },
    clocks: { nested: clock(5), 'weird.key': clock(5) },
  };
  const res = await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [change] });
  const echoed = res.changes.find((r) => r.id === 'x1');
  assert.deepEqual(echoed, change);
});

test('cursor pagination returns pages in seq order with hasMore', async () => {
  const fresh = await createTestServer();
  try {
    const login = await register(fresh.app, 'pager');
    const changes = Array.from({ length: 7 }, (_, i) => ({
      type: 'bookmark',
      id: `bm-${i}`,
      fields: { label: `L${i}` },
      clocks: { label: clock(100 + i) },
    }));
    await syncCall(fresh.app, login.token, { device: 'aaaaaaaa', cursor: 0, changes, limit: 1 });

    const seen: string[] = [];
    let cursor = 0;
    let pages = 0;
    for (;;) {
      const page = await syncCall(fresh.app, login.token, { device: 'bbbbbbbb', cursor, limit: 3 });
      pages++;
      seen.push(...page.changes.map((r) => r.id));
      assert.ok(page.changes.length <= 3);
      cursor = page.cursor;
      if (!page.hasMore) {
        break;
      }
    }
    assert.equal(pages, 3);
    assert.deepEqual(seen, changes.map((c) => c.id));

    // An edit moves the record to the end of the sequence.
    const edited = await syncCall(fresh.app, login.token, {
      device: 'aaaaaaaa',
      cursor,
      changes: [{ type: 'bookmark', id: 'bm-0', fields: { label: 'new' }, clocks: { label: clock(999) }, base: { label: clock(100) } }],
    });
    assert.deepEqual(edited.changes.map((r) => r.id), ['bm-0']);
  } finally {
    await fresh.close();
  }
});

test('a cursor beyond the server state triggers a full resend', async () => {
  const res = await syncCall(server.app, token, { device: 'cccccccc', cursor: 999_999 });
  assert.ok(res.changes.length > 0);
});

test('an unchanged re-push does not bump the sequence', async () => {
  const change = { type: 'collection', id: 'c-same', fields: { name: 'Krimi' }, clocks: { name: clock(77) } };
  const first = await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [change] });
  const second = await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: first.cursor, changes: [change] });
  assert.deepEqual(second.changes, []);
});

test('invalid changes are rejected without applying anything', async () => {
  const cases = [
    { type: 'book', id: 'bad', fields: { title: 'x' }, clocks: {} },
    { type: 'book', id: 'bad', fields: { title: 'x' }, clocks: { title: '1766236800000:0:ab12cd34' } },
    { type: 'book', id: 'bad', fields: {}, clocks: { title: clock(1) } },
  ];
  for (const change of cases) {
    const res = await server.app.inject({
      method: 'POST',
      url: '/api/sync',
      headers: bearer(token),
      payload: {
        device: 'aaaaaaaa',
        cursor: 0,
        changes: [{ type: 'book', id: 'good', fields: { title: 'ok' }, clocks: { title: clock(1) } }, change],
      },
    });
    assert.equal(res.statusCode, 400, JSON.stringify(change));
    assert.ok(['invalid_change', 'invalid_request'].includes(res.json().error));
  }
  assert.equal(server.services.records.get((await meId()).id, 'book', 'good'), null);
});

test('clocks from the future are refused and never reach the shared clock', async () => {
  const mallory = await register(server.app, 'mallory-clock');
  const before = server.services.records.hlc.last;
  for (const ahead of [999_999_999_999_999, Date.now() + 2 * 24 * 60 * 60 * 1000]) {
    const res = await server.app.inject({
      method: 'POST',
      url: '/api/sync',
      headers: bearer(mallory.token),
      payload: { device: 'eeeeeeee', cursor: 0, changes: [{ type: 'book', id: 'poison', fields: { title: 'x' }, clocks: { title: clock(ahead) } }] },
    });
    assert.equal(res.statusCode, 400, res.body);
    assert.equal(res.json().error, 'invalid_change');
  }
  assert.equal(server.services.records.hlc.last, before);

  // A device a few hours ahead still syncs.
  const soon = clock(Date.now() + 3 * 60 * 60 * 1000);
  await syncCall(server.app, mallory.token, { device: 'eeeeeeee', cursor: 0, changes: [{ type: 'book', id: 'fast', fields: { title: 'y' }, clocks: { title: soon } }] });
  assert.ok(server.services.records.hlc.last > soon);
});

test('sync requires authentication and isolates users', async () => {
  const anonymous = await server.app.inject({ method: 'POST', url: '/api/sync', payload: { device: 'aaaaaaaa', cursor: 0 } });
  assert.equal(anonymous.statusCode, 401);
  assert.equal(anonymous.json().error, 'unauthorized');

  const bob = await register(server.app, 'bob');
  const res = await syncCall(server.app, bob.token, { device: 'dddddddd', cursor: 0 });
  assert.deepEqual(res.changes, []);
});

test('GET /records lists non-deleted records of one type', async () => {
  await syncCall(server.app, token, {
    device: 'aaaaaaaa',
    cursor: 0,
    changes: [
      { type: 'collection', id: 'c-live', fields: { name: 'Fantasy', deleted: false }, clocks: { name: clock(1), deleted: clock(1) } },
      { type: 'collection', id: 'c-dead', fields: { name: 'Alt', deleted: true }, clocks: { name: clock(1), deleted: clock(1) } },
    ],
  });
  const res = await server.app.inject({ method: 'GET', url: '/api/records?type=collection', headers: bearer(token) });
  assert.equal(res.statusCode, 200);
  const ids = (res.json().records as { id: string }[]).map((r) => r.id);
  assert.ok(ids.includes('c-live'));
  assert.ok(!ids.includes('c-dead'));
});

async function meId(): Promise<{ id: string }> {
  const res = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) });
  return res.json().user as { id: string };
}
