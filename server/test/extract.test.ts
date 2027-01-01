import assert from 'node:assert/strict';
import { test } from 'node:test';
import { extractArticle } from '../src/articles/extract.js';
import { findAll } from '../src/articles/sanitize.js';

const prose = Array.from(
  { length: 6 },
  (_, i) =>
    `<p>Absatz ${i + 1}: Ein Quarzoszillator schwingt, weil Quarz ein piezoelektrisches Material ist. ` +
    'Legt man eine elektrische Spannung an, verformt sich der Kristall mechanisch und umgekehrt.</p>',
).join('\n');

test('a page full of unclosed scripts and styles is read quickly', () => {
  // Stripping these with the lazy regexes used before took about half a minute.
  const junk = '<style>'.repeat(100_000) + '<script>'.repeat(100_000);
  const page = `<html><head><title>Walfang</title></head><body><article><h1>Walfang</h1>${prose}</article>${junk}</body></html>`;
  const started = performance.now();
  const article = extractArticle(page, 'https://example.com/walfang');
  assert.ok(performance.now() - started < 5_000, `took ${Math.round(performance.now() - started)} ms`);
  assert.ok(article);
  assert.equal(findAll(article.content, 'p').length, 6);
});

test('image components hand their real URL to the placeholder inside', () => {
  const placeholder = `data:image/svg+xml;base64,${'PHN2Zz4'.repeat(100)}`;
  const html = `<!doctype html><html lang="de"><head><title>Quarz</title></head><body><article>
    <h1>Quarz</h1>
    ${prose}
    <figure><a-img width="1920" height="1080" src="https://www.heise.de/imgs/18/1/foto.jpeg" alt="Ein Kristall">
      <img src="${placeholder}" width="1920" height="1080" alt="Ein Kristall">
    </a-img><figcaption>Ein Kristall</figcaption></figure>
    ${prose}
    <figure><amp-img src="/bilder/zwei.jpg" width="400" height="300" alt="Zwei"></amp-img></figure>
    <a-iframe src="https://video.example/embed/1"></a-iframe>
    ${prose}
  </article></body></html>`;

  const article = extractArticle(html, 'https://www.heise.de/hintergrund/quarz-1.html');
  assert.ok(article);
  const sources = findAll(article.content, 'img').map((img) => img.attrs.src);
  assert.deepEqual(sources, ['https://www.heise.de/imgs/18/1/foto.jpeg', 'https://www.heise.de/bilder/zwei.jpg']);
  assert.equal(findAll(article.content, 'img')[0]?.attrs.alt, 'Ein Kristall');
});
