import assert from 'node:assert/strict';
import { test } from 'node:test';
import { refererFor } from '../src/articles/images.js';

test('image hosts learn the site of an article, not which article', () => {
  const page = 'https://news.example/2026/12/health-diagnosis-of-a-reader.html?utm_source=x#comments';
  assert.equal(refererFor(page, 'https://cdn.example.net/pic.jpg'), 'https://news.example/');
  assert.equal(refererFor(page, 'https://news.example/img/pic.jpg'), 'https://news.example/2026/12/health-diagnosis-of-a-reader.html?utm_source=x');
  assert.equal(refererFor(page, 'http://cdn.example.net/pic.jpg'), undefined, 'nothing from https to http');
  assert.equal(refererFor('https://user:pw@news.example/a', 'https://news.example/b.png'), 'https://news.example/a');
  assert.equal(refererFor('not a url', 'https://cdn.example.net/pic.jpg'), undefined);
});
