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

const BLOCK_END = /<\/(p|div|h[1-6]|li|tr|blockquote|pre|section|article|header|footer|figcaption|table|dd|dt)\s*>|<br\s*\/?>|<hr\s*\/?>/gi;

/**
 * Converts an HTML/XHTML document to plain text for search indexing.
 *
 * A regex pass is enough here: the output only feeds the tokenizer, and it avoids
 * spinning up a DOM per spine item during background indexing.
 *
 * @param html - Markup.
 * @returns Text with one line per block element.
 */
export function htmlToText(html: string): string {
  const stripped = html
    .replace(/<!--[\s\S]*?-->/g, ' ')
    .replace(/<head\b[\s\S]*?<\/head\s*>/gi, ' ')
    .replace(/<(script|style|svg|math)\b[\s\S]*?<\/\1\s*>/gi, ' ')
    .replace(BLOCK_END, '\n')
    .replace(/<[^>]*>/g, ' ');
  return decodeEntities(stripped)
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
