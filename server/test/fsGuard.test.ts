import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readdirSync, readFileSync, symlinkSync, writeFileSync as plainWrite } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, relative } from 'node:path';
import { test } from 'node:test';
import { allowRoot, FsGuardError, mkdir, rename, rm, unlink, writeFile } from '../src/util/fsGuard.js';

test('changes inside the data directory go through, everything else is refused', async () => {
  const data = mkdtempSync(join(tmpdir(), 'readr-guard-data-'));
  const outside = mkdtempSync(join(tmpdir(), 'readr-guard-outside-'));
  const precious = join(outside, 'precious.txt');
  plainWrite(precious, 'keep me');
  allowRoot(data);

  await mkdir(join(data, 'users', 'u1'), { recursive: true });
  await writeFile(join(data, 'users', 'u1', 'a.txt'), 'ok');
  await rename(join(data, 'users', 'u1', 'a.txt'), join(data, 'users', 'u1', 'b.txt'));
  await unlink(join(data, 'users', 'u1', 'b.txt'));

  const refused = async (what: Promise<unknown>) => assert.rejects(what, FsGuardError);
  await refused(rm(precious));
  await refused(writeFile(precious, 'overwritten'));
  // Climbing out with "..", from a path that starts inside.
  await refused(rm(join(data, 'users', '..', '..', relative(join(data, '..'), outside)), { recursive: true }));
  await refused(rename(precious, join(data, 'stolen.txt')));
  await refused(rename(join(data, 'users'), join(outside, 'moved')));
  // The data directory itself is never deleted through here.
  await refused(rm(data, { recursive: true }));
  assert.equal(readFileSync(precious, 'utf8'), 'keep me');
  assert.ok(existsSync(data));
});

test('a link inside the data directory that leads outside is judged by its target', async (t) => {
  const data = mkdtempSync(join(tmpdir(), 'readr-guard-data-'));
  const outside = mkdtempSync(join(tmpdir(), 'readr-guard-outside-'));
  allowRoot(data);
  try {
    symlinkSync(outside, join(data, 'link'), 'junction');
  } catch {
    t.skip('symbolic links not allowed here');
    return;
  }
  await assert.rejects(writeFile(join(data, 'link', 'x.txt'), 'nope'), FsGuardError);
  assert.equal(existsSync(join(outside, 'x.txt')), false);
});

test('only the guard imports the functions that change files', () => {
  const mutating = /\b(rm|rmSync|rmdir|rmdirSync|unlink|unlinkSync|rename|renameSync|writeFile|writeFileSync|appendFile|appendFileSync|mkdir|mkdirSync|copyFile|copyFileSync|cp|cpSync|link|linkSync|symlink|symlinkSync|truncate|truncateSync|createWriteStream)\b/;
  const offenders: string[] = [];
  const walk = (dir: string) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const path = join(dir, entry.name);
      if (entry.isDirectory()) {
        walk(path);
      } else if (entry.name.endsWith('.ts') && !path.endsWith(join('util', 'fsGuard.ts'))) {
        const source = readFileSync(path, 'utf8');
        for (const m of source.matchAll(/import\s*\{([^}]*)\}\s*from\s*'node:fs(?:\/promises)?'/g)) {
          if (mutating.test(m[1]!)) {
            offenders.push(`${relative(process.cwd(), path)}: ${m[1]!.trim()}`);
          }
        }
        if (/import\s+\*\s+as\s+\w+\s+from\s*'node:fs/.test(source) || /require\('node:fs/.test(source)) {
          offenders.push(`${relative(process.cwd(), path)}: whole fs module`);
        }
      }
    }
  };
  walk(join(process.cwd(), 'src'));
  assert.deepEqual(offenders, []);
});
