import assert from 'node:assert/strict';
import { test } from 'node:test';
import { htmlToText, scanMarkup } from '../src/util/html.js';

/** Runs `run` and fails if it takes longer than `ms` (the old regexes took minutes). */
function fast(label: string, ms: number, run: () => void): void {
  const start = performance.now();
  run();
  const took = performance.now() - start;
  assert.ok(took < ms, `${label} took ${Math.round(took)} ms`);
}

test('htmlToText keeps the visible text, one line per block', () => {
  const html =
    '<?xml version="1.0"?><!DOCTYPE html><html><head><title>Kopf</title></head><body>' +
    '<h1>Titel</h1><p>Ein <b>fetter</b> Satz.<br class="x">Zweite Zeile</p>' +
    '<script>var p = "<p>nie</p>";</script><style>p { color: red }</style><!-- <p>Kommentar</p> -->' +
    '<svg><text>Bild</text></svg><P>A &amp; B &#228; &auml;</P><HEADER>Kopfzeile</HEADER></body></html>';
  assert.equal(htmlToText(html), 'Titel\nEin fetter Satz.\nZweite Zeile\nA & B ä ä\nKopfzeile');
});

test('htmlToText keeps text that only looks like markup', () => {
  assert.equal(htmlToText('1 < 2 > 0'), '1 0', 'a stray pair still reads as a tag');
  assert.equal(htmlToText('a < b'), 'a < b', 'a lone < stays text');
  assert.equal(htmlToText('<p>a</p><script>b'), 'a\nb', 'an unclosed script keeps its text');
  assert.equal(htmlToText('<p>a</p><!-- offen'), 'a', 'an unclosed comment runs to the end');
});

test('scanMarkup drops chosen elements and reports every other tag', () => {
  const tags: string[] = [];
  let text = '';
  scanMarkup('<a href="x">eins<script type="application/ld+json">{}</script><script>x()</script></A><br/>', {
    text: (t) => (text += t),
    tag: ({ name, closing, raw }) => tags.push(`${closing ? '/' : ''}${name}:${raw}`),
    drop: ({ name, raw }) => name === 'script' && !raw.includes('ld+json'),
  });
  assert.equal(text, 'eins{}');
  assert.deepEqual(tags, [
    'a:<a href="x">',
    'script:<script type="application/ld+json">',
    '/script:</script>',
    '/a:</A>',
    'br:<br/>',
  ]);
});

test('crafted markup is read in linear time', () => {
  // Each of these took minutes to hours with the lazy regexes used before (a 1 MB run of
  // "<" about 20 minutes); a scan is milliseconds.
  const crafted: Record<string, string> = {
    'lone <': '<'.repeat(1_000_000),
    'unclosed <script>': '<script>'.repeat(150_000),
    'unclosed <style>': '<style>'.repeat(150_000),
    'unclosed <head>': '<head>'.repeat(150_000),
    'unclosed comments': '<!--'.repeat(250_000),
    'tags without >': '<p a=b'.repeat(150_000),
  };
  for (const [label, markup] of Object.entries(crafted)) {
    fast(label, 2_000, () => htmlToText(markup));
  }
});
