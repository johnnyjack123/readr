const NAMED_ENTITIES: Readonly<Record<string, string>> = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0', shy: '\u00ad',
  ndash: '–', mdash: '—', hellip: '…', lsquo: '‘', rsquo: '’', sbquo: '‚', ldquo: '“',
  rdquo: '”', bdquo: '„', laquo: '«', raquo: '»', copy: '©', reg: '®', trade: '™',
  euro: '€', deg: '°', middot: '·', bull: '•', times: '×', para: '¶', sect: '§',
  auml: 'ä', ouml: 'ö', uuml: 'ü', Auml: 'Ä', Ouml: 'Ö', Uuml: 'Ü', szlig: 'ß',
  eacute: 'é', egrave: 'è', ecirc: 'ê', aacute: 'á', agrave: 'à', acirc: 'â',
  iacute: 'í', oacute: 'ó', uacute: 'ú', ccedil: 'ç', ntilde: 'ñ', oslash: 'ø',
  aring: 'å', aelig: 'æ', thinsp: '\u2009', ensp: '\u2002', emsp: '\u2003', zwnj: '\u200c', zwj: '\u200d',
};

/**
 * Decodes numeric and common named HTML entities. Unknown entities are left untouched;
 * EPUB XHTML only uses the five XML entities plus numeric references anyway.
 *
 * @param text - Text with entity references.
 * @returns Decoded text.
 */
export function decodeEntities(text: string): string {
  return text.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);/g, (match, ref: string) => {
    if (ref.startsWith('#')) {
      const code = ref[1] === 'x' || ref[1] === 'X' ? parseInt(ref.slice(2), 16) : parseInt(ref.slice(1), 10);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : match;
    }
    return NAMED_ENTITIES[ref] ?? match;
  });
}

/** A tag met by {@link scanMarkup}. */
export interface MarkupTag {
  /** Lower-case name with any prefix (`opf:item`); empty for `<!DOCTYPE>`, `<?xml?>` and a stray `<`. */
  name: string;
  /** Whether it is an end tag (`</p>`). */
  closing: boolean;
  /** The tag as written, from `<` to `>`. */
  raw: string;
}

/** Callbacks of {@link scanMarkup}; all optional. */
export interface MarkupVisitor {
  /** Text between tags, entities still encoded. */
  text?(text: string): void;
  /** Every tag that is not dropped. */
  tag?(tag: MarkupTag): void;
  /** Whether a start tag's element is skipped with everything in it, up to its end tag. */
  drop?(tag: MarkupTag): boolean;
}

const TAG_NAME = /[A-Za-z][\w:.-]*/y;

/**
 * Walks markup once, in time linear in its length.
 *
 * Lazy regexes such as `<script[\s\S]*?</script>` or `<[^>]*>` rescan the rest of the
 * input for every `<` that has no partner, so a few hundred kilobytes of crafted markup
 * (a book or a web page) stalled the server for minutes. Here every search continues where
 * the last one stopped, and a search that found nothing is not repeated.
 *
 * Comments are skipped. An element that {@link MarkupVisitor.drop} picks is skipped up to
 * its end tag; when there is none, only its start tag is reported, like any other tag.
 *
 * @param markup - HTML, XHTML or XML.
 * @param visit - Receives text and tags in document order.
 */
export function scanMarkup(markup: string, visit: MarkupVisitor): void {
  const endTags = new Map<string, RegExp>();
  const unclosed = new Set<string>();
  let at = 0;
  while (at < markup.length) {
    const open = markup.indexOf('<', at);
    if (open === -1) {
      visit.text?.(markup.slice(at));
      return;
    }
    if (open > at) {
      visit.text?.(markup.slice(at, open));
    }
    if (markup.startsWith('<!--', open)) {
      const end = markup.indexOf('-->', open + 4);
      at = end === -1 ? markup.length : end + 3;
      continue;
    }
    const close = markup.indexOf('>', open + 1);
    if (close === -1) {
      // No tag can follow: the rest is text.
      visit.text?.(markup.slice(open));
      return;
    }
    const closing = markup[open + 1] === '/';
    TAG_NAME.lastIndex = open + (closing ? 2 : 1);
    const tag: MarkupTag = { name: TAG_NAME.exec(markup)?.[0].toLowerCase() ?? '', closing, raw: markup.slice(open, close + 1) };
    at = close + 1;
    if (!closing && tag.name !== '' && !tag.raw.endsWith('/>') && !unclosed.has(tag.name) && visit.drop?.(tag) === true) {
      let endTag = endTags.get(tag.name);
      if (!endTag) {
        endTag = new RegExp(`</${tag.name.replaceAll('.', '\\.')}\\s*>`, 'gi');
        endTags.set(tag.name, endTag);
      }
      endTag.lastIndex = at;
      const found = endTag.exec(markup);
      if (found) {
        at = found.index + found[0].length;
        continue;
      }
      // Later elements of this name have no end tag either.
      unclosed.add(tag.name);
    }
    visit.tag?.(tag);
  }
}

/** Elements whose content is never read as text. */
const INVISIBLE = new Set(['head', 'script', 'style', 'svg', 'math']);

/** Elements whose end starts a new line of text. */
const BLOCKS = new Set([
  'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'tr', 'blockquote', 'pre', 'section', 'article',
  'header', 'footer', 'figcaption', 'table', 'dd', 'dt',
]);

/**
 * Converts an HTML/XHTML document to plain text for search indexing.
 *
 * A single {@link scanMarkup} pass is enough here: the output only feeds the tokenizer, and
 * it avoids spinning up a DOM per spine item during background indexing.
 *
 * @param html - Markup.
 * @returns Text with one line per block element.
 */
export function htmlToText(html: string): string {
  const parts: string[] = [];
  scanMarkup(html, {
    text: (text) => parts.push(text),
    tag: ({ name, closing }) => {
      const lineBreak = closing ? BLOCKS.has(name) : name === 'br' || name === 'hr';
      parts.push(lineBreak ? '\n' : ' ');
    },
    drop: ({ name }) => INVISIBLE.has(name),
  });
  return decodeEntities(parts.join(''))
    .split('\n')
    .map((line) => line.replace(/\s+/g, ' ').trim())
    .filter((line) => line.length > 0)
    .join('\n');
}

/**
 * Decodes text files of unknown encoding: UTF-8 when valid, else Windows-1252 (the usual
 * encoding of old German/English `.txt` files).
 *
 * @param data - Raw bytes.
 * @returns Decoded string without BOM.
 */
export function decodeText(data: Buffer): string {
  try {
    return new TextDecoder('utf-8', { fatal: true, ignoreBOM: false }).decode(data);
  } catch {
    return new TextDecoder('windows-1252').decode(data);
  }
}
