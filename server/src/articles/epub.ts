import { writeZip, type ZipEntryInput } from '../util/zip.js';
import { escapeXmlAttr, escapeXmlText } from './sanitize.js';

/** A resource packaged into the EPUB. */
export interface EpubImage {
  /** Path relative to the OPF directory, e.g. `images/img-001.jpg`. */
  href: string;
  /** Bytes. */
  data: Buffer;
  /** MIME type. */
  mediaType: string;
}

/** Everything needed to build an article EPUB. */
export interface EpubInput {
  /** UUID used as `dc:identifier`. */
  id: string;
  /** Article title. */
  title: string;
  /** Byline (`dc:creator`). */
  author: string | null;
  /** Site name (`dc:publisher`). */
  publisher: string | null;
  /** Publication date as `YYYY`, `YYYY-MM` or `YYYY-MM-DD`. */
  date: string | null;
  /** BCP 47 language tag. */
  language: string;
  /** Source URL (`dc:source`). */
  source: string;
  /** Excerpt (`dc:description`). */
  description: string | null;
  /** Sanitised XHTML body content. */
  bodyXhtml: string;
  /** Content images. */
  images: EpubImage[];
  /** Optional cover image (also flagged as `cover-image` in the manifest). */
  cover: EpubImage | null;
  /** Build time, used for `dcterms:modified`. */
  modified: Date;
}

const STYLESHEET = `body { margin: 0 5%; line-height: 1.55; }
h1.title { font-size: 1.6em; line-height: 1.2; margin: 1em 0 0.3em; }
p.meta { color: #666; font-size: 0.9em; margin: 0 0 1.5em; }
img { max-width: 100%; height: auto; }
figure { margin: 1em 0; }
figcaption { font-size: 0.85em; color: #666; }
pre { white-space: pre-wrap; }
blockquote { margin: 1em 0; padding-left: 1em; border-left: 3px solid #ccc; }
table { border-collapse: collapse; }
td, th { border: 1px solid #ccc; padding: 0.2em 0.4em; }
`;

function xhtmlDocument(title: string, language: string, body: string, extraHead = ''): string {
  const lang = escapeXmlAttr(language);
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="${lang}" lang="${lang}">
<head>
<meta charset="UTF-8"/>
<title>${escapeXmlText(title)}</title>
${extraHead}</head>
<body>
${body}
</body>
</html>
`;
}

function articleDocument(input: EpubInput): string {
  const metaParts = [input.author, input.publisher, input.date].filter((part): part is string => Boolean(part));
  const header =
    `<h1 class="title">${escapeXmlText(input.title)}</h1>\n` +
    (metaParts.length > 0 ? `<p class="meta">${escapeXmlText(metaParts.join(' · '))}</p>\n` : '');
  return xhtmlDocument(
    input.title,
    input.language,
    `${header}<div class="content">${input.bodyXhtml}</div>`,
    '<link rel="stylesheet" type="text/css" href="style.css"/>\n',
  );
}

function navDocument(input: EpubInput): string {
  return xhtmlDocument(
    input.title,
    input.language,
    `<nav epub:type="toc" id="toc"><ol><li><a href="article.xhtml">${escapeXmlText(input.title)}</a></li></ol></nav>`,
  );
}

function packageDocument(input: EpubInput): string {
  const dc = (name: string, value: string | null): string => (value ? `    <dc:${name}>${escapeXmlText(value)}</dc:${name}>\n` : '');
  const modified = input.modified.toISOString().replace(/\.\d{3}Z$/, 'Z');
  const items = [
    '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
    '    <item id="article" href="article.xhtml" media-type="application/xhtml+xml"/>',
    '    <item id="css" href="style.css" media-type="text/css"/>',
    ...input.images.map(
      (image, i) => `    <item id="img-${i + 1}" href="${escapeXmlAttr(image.href)}" media-type="${escapeXmlAttr(image.mediaType)}"/>`,
    ),
  ];
  if (input.cover) {
    items.push(
      `    <item id="cover-image" href="${escapeXmlAttr(input.cover.href)}" media-type="${escapeXmlAttr(input.cover.mediaType)}" properties="cover-image"/>`,
    );
  }
  return `<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid" xml:lang="${escapeXmlAttr(input.language)}">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">urn:uuid:${escapeXmlText(input.id)}</dc:identifier>
${dc('title', input.title)}${dc('creator', input.author)}${dc('publisher', input.publisher)}${dc('date', input.date)}${dc('language', input.language)}${dc('source', input.source)}${dc('description', input.description)}    <meta property="dcterms:modified">${modified}</meta>
${input.cover ? '    <meta name="cover" content="cover-image"/>\n' : ''}  </metadata>
  <manifest>
${items.join('\n')}
  </manifest>
  <spine>
    <itemref idref="article"/>
  </spine>
</package>
`;
}

const CONTAINER_XML = `<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
`;

/**
 * Builds a single-chapter EPUB 3 (OCF zip) for a web article.
 *
 * Layout: `mimetype` (first, stored, no extra field), `META-INF/container.xml`,
 * `OEBPS/content.opf`, `OEBPS/nav.xhtml`, `OEBPS/article.xhtml`, `OEBPS/style.css`,
 * `OEBPS/images/*`.
 *
 * @param input - Article content and metadata.
 * @returns The EPUB bytes.
 */
export async function buildEpub(input: EpubInput): Promise<Buffer> {
  const text = (name: string, content: string): ZipEntryInput => ({ name, data: Buffer.from(content, 'utf8'), compress: true });
  const entries: ZipEntryInput[] = [
    { name: 'mimetype', data: Buffer.from('application/epub+zip', 'ascii'), compress: false },
    text('META-INF/container.xml', CONTAINER_XML),
    text('OEBPS/content.opf', packageDocument(input)),
    text('OEBPS/nav.xhtml', navDocument(input)),
    text('OEBPS/article.xhtml', articleDocument(input)),
    text('OEBPS/style.css', STYLESHEET),
    // Images are already compressed; deflating them again only burns CPU.
    ...input.images.map((image) => ({ name: `OEBPS/${image.href}`, data: image.data, compress: false })),
  ];
  if (input.cover) {
    entries.push({ name: `OEBPS/${input.cover.href}`, data: input.cover.data, compress: false });
  }
  return (await writeZip(entries)) as Buffer;
}
