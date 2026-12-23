import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ensureAdmin, generatePassword } from '../src/auth/bootstrap.js';
import { createTestServer } from './helpers.js';

test('a fresh server gets an admin with a generated password, once', async () => {
  const server = await createTestServer();
  try {
    const { users, admin } = server.services;
    const created = await ensureAdmin(users, admin, { username: 'admin', password: null });
    assert.ok(created);
    assert.equal(created.username, 'admin');
    assert.match(created.generatedPassword ?? '', /^[a-zA-Z2-9]{16}$/);
    assert.equal(users.findByUsername('admin')?.user.isAdmin, true);

    const login = await server.app.inject({
      method: 'POST',
      url: '/api/auth/login',
      payload: { username: 'admin', password: created.generatedPassword },
    });
    assert.equal(login.statusCode, 200);
    // Nobody can claim the server by registering first any more.
    const health = await server.app.inject({ method: 'GET', url: '/api/health' });
    assert.equal(health.json().registrationOpen, false);

    assert.equal(await ensureAdmin(users, admin, { username: 'admin', password: null }), null);
    assert.equal(users.count(), 1);
  } finally {
    await server.close();
  }
});

test('ADMIN_PASSWORD is used and never reported back', async () => {
  const server = await createTestServer();
  try {
    const created = await ensureAdmin(server.services.users, server.services.admin, {
      username: 'chef',
      password: 'a long admin password',
    });
    assert.deepEqual(created, { username: 'chef', generatedPassword: null });
    const login = await server.app.inject({
      method: 'POST',
      url: '/api/auth/login',
      payload: { username: 'chef', password: 'a long admin password' },
    });
    assert.equal(login.statusCode, 200);
  } finally {
    await server.close();
  }
});

test('generated passwords avoid look-alike characters', () => {
  const all = Array.from({ length: 50 }, () => generatePassword()).join('');
  assert.doesNotMatch(all, /[01OlI]/);
});
