import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Limiter } from '../src/util/limiter.js';

test('the limiter counts the tasks waiting for a slot', async () => {
  const limiter = new Limiter(1);
  let release = (): void => undefined;
  const first = limiter.run(() => new Promise<void>((resolve) => (release = resolve)));
  const second = limiter.run(async () => undefined);
  const third = limiter.run(async () => undefined);
  await Promise.resolve();
  assert.equal(limiter.queued, 2);
  release();
  await Promise.all([first, second, third]);
  assert.equal(limiter.queued, 0);
});
