/** A text node of the sanitised tree. */
export interface CleanText {
  /** Discriminator. */
  kind: 'text';
  /** Decoded text. */
  text: string;
}

/** An element of the sanitised tree; only allow-listed tags and attributes occur. */
export interface CleanElement {
  /** Discriminator. */
  kind: 'element';
  /** Lower-case tag name from the allow list. */
  tag: string;
  /** Allow-listed attributes with cleaned values. */
  attrs: Record<string, string>;
  /** Child nodes. */
  children: CleanNode[];
}

/** Node of the sanitised article tree. */
export type CleanNode = CleanText | CleanElement;

/** Minimal structural view of a DOM node, so this module does not depend on lib.dom. */
export interface DomNode {
  /** Standard DOM node type (1 element, 3 text, 4 CDATA). */
  nodeType: number;
  /** Text of text nodes. */
  nodeValue: string | null;
  /** Children. */
  childNodes: ArrayLike<DomNode>;
}

interface DomElement extends DomNode {
  tagName: string;
  getAttribute(name: string): string | null;
}

/** Tags allowed in article content (SYNC.md §7 Articles, step 2). */
export const ALLOWED_TAGS: ReadonlySet<string> = new Set([
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'a', 'em', 'strong', 'b', 'i', 'u', 's', 'blockquote',
  'ul', 'ol', 'li', 'pre', 'code', 'figure', 'figcaption', 'img', 'br', 'hr', 'table', 'thead',
  'tbody', 'tr', 'th', 'td', 'sup', 'sub', 'span', 'div',
]);

// Semantic tags outside the allow list that still carry structure worth keeping.
const RENAMED: Readonly<Record<string, string>> = {
  section: 'div', article: 'div', main: 'div', header: 'div', footer: 'div', aside: 'div',
  address: 'div', details: 'div', summary: 'p', center: 'div', dl: 'div', dt: 'p', dd: 'div',
  strike: 's', del: 's', ins: 'u', tt: 'code', kbd: 'code', samp: 'code', var: 'i', tfoot: 'tbody',
  caption: 'p',
};

// Removed together with their content: active content, forms, media we cannot package.
const DROPPED: ReadonlySet<string> = new Set([
  'script', 'style', 'noscript', 'template', 'object', 'embed', 'svg', 'math', 'canvas', 'video',
  'audio', 'source', 'track', 'form', 'input', 'button', 'select', 'option', 'optgroup', 'textarea',
  'nav', 'link', 'meta', 'base', 'head', 'title', 'param', 'map', 'area', 'dialog', 'frame',
  'frameset', 'applet', 'colgroup', 'col', 'datalist', 'output', 'progress', 'meter', 'slot', 'portal',
]);

const VOID_TAGS: ReadonlySet<string> = new Set(['br', 'hr', 'img']);

/** Ideal image width for the 1600 px downscale; avoids fetching 4K originals. */
const TARGET_IMAGE_WIDTH = 1600;

/**
 * Resolves a URL against the page URL and keeps it only for the given schemes.
 *
 * @param value - Raw attribute value.
 * @param baseUrl - Page URL.
 * @param schemes - Allowed protocols including the colon.
 * @returns The absolute URL, or `null` if invalid or not allowed.
 */
export function resolveUrl(value: string | null, baseUrl: string, schemes: readonly string[]): string | null {
  if (!value || value.trim() === '') {
    return null;
  }
  try {
    const url = new URL(value.trim(), baseUrl);
    return schemes.includes(url.protocol) ? url.toString() : null;
  } catch {
    return null;
  }
}

/**
 * Picks the best candidate from a `srcset`: the smallest width descriptor that still covers
 * the 1600 px target, else the largest one available.
 *
 * @param srcset - Raw `srcset` value.
 * @returns The chosen URL (possibly relative) or `null`.
 */
export function pickFromSrcset(srcset: string | null): string | null {
  if (!srcset) {
    return null;
  }
  const candidates = srcset
    .split(/,\s+/)
    .map((part) => part.trim().split(/\s+/))
    .filter((parts) => parts[0])
    .map(([url, descriptor = '1x']) => {
      const value = parseFloat(descriptor);
      const weight = descriptor.endsWith('w') ? value : descriptor.endsWith('x') ? value * 1000 : 1000;
      return { url: url as string, weight: Number.isFinite(weight) ? weight : 0 };
    })
    .sort((a, b) => a.weight - b.weight);
  if (candidates.length === 0) {
    return null;
  }
  return (candidates.find((c) => c.weight >= TARGET_IMAGE_WIDTH) ?? candidates.at(-1))?.url ?? null;
}

// Lazy-loading scripts put 1×1 GIFs or tiny SVGs in `src` and the real URL elsewhere.
function isPlaceholder(src: string | null): boolean {
  return !src || (src.startsWith('data:') && src.length < 400);
}

function imageSource(el: DomElement, baseUrl: string): string | null {
  const candidates = [
    pickFromSrcset(el.getAttribute('srcset') ?? el.getAttribute('data-srcset')),
    el.getAttribute('data-src'),
    isPlaceholder(el.getAttribute('src')) ? null : el.getAttribute('src'),
    el.getAttribute('data-original'),
    el.getAttribute('data-lazy-src'),
  ];
  for (const candidate of candidates) {
    if (candidate?.startsWith('data:image/')) {
      return candidate;
    }
    const resolved = resolveUrl(candidate, baseUrl, ['http:', 'https:']);
    if (resolved) {
      return resolved;
    }
  }
  return null;
}

function isTrackingPixel(el: DomElement): boolean {
  const width = Number(el.getAttribute('width'));
  const height = Number(el.getAttribute('height'));
  return (width > 0 && width <= 2) || (height > 0 && height <= 2);
}

function cleanAttributes(el: DomElement, tag: string, baseUrl: string): Record<string, string> | null {
  const attrs: Record<string, string> = {};
  const title = el.getAttribute('title');
  if (title && title.trim() !== '') {
    attrs.title = title.trim();
  }
  if (tag === 'a') {
    const href = resolveUrl(el.getAttribute('href'), baseUrl, ['http:', 'https:', 'mailto:']);
    if (!href) {
      return null;
    }
    attrs.href = href;
  } else if (tag === 'img') {
    const src = imageSource(el, baseUrl);
    if (!src || isTrackingPixel(el)) {
      return null;
    }
    attrs.src = src;
    attrs.alt = (el.getAttribute('alt') ?? '').trim();
  } else if (tag === 'td' || tag === 'th') {
    for (const name of ['colspan', 'rowspan']) {
      const value = el.getAttribute(name);
      if (value && /^\d{1,3}$/.test(value.trim()) && Number(value) > 1) {
        attrs[name] = String(Number(value));
      }
    }
  }
  return attrs;
}

function element(tag: string, attrs: Record<string, string>, children: CleanNode[]): CleanElement {
  return { kind: 'element', tag, attrs, children };
}

/**
 * Converts a DOM subtree into a sanitised tree that contains only allow-listed tags and
 * attributes. Unknown wrappers are unwrapped (their children kept), dangerous or
 * non-packageable content is dropped, and URLs are made absolute.
 *
 * @param root - Container whose children are sanitised.
 * @param baseUrl - Page URL for resolving relative links and images.
 * @returns The sanitised child nodes.
 */
export function sanitizeDom(root: DomNode, baseUrl: string): CleanNode[] {
  const out: CleanNode[] = [];
  for (const child of Array.from(root.childNodes)) {
    out.push(...sanitizeNode(child, baseUrl));
  }
  return out;
}

function sanitizeNode(node: DomNode, baseUrl: string): CleanNode[] {
  if (node.nodeType === 3 || node.nodeType === 4) {
    return node.nodeValue ? [{ kind: 'text', text: node.nodeValue }] : [];
  }
  if (node.nodeType !== 1) {
    return [];
  }
  const el = node as DomElement;
  const original = el.tagName.toLowerCase();
  if (DROPPED.has(original)) {
    return [];
  }
  if (original === 'iframe') {
    // Embedded players cannot work offline; leave a link to the embedded content instead.
    const src = resolveUrl(el.getAttribute('src'), baseUrl, ['http:', 'https:']);
    if (!src) {
      return [];
    }
    const label = el.getAttribute('title')?.trim() || new URL(src).hostname;
    return [element('p', {}, [element('a', { href: src }, [{ kind: 'text', text: label }])])];
  }

  const tag = ALLOWED_TAGS.has(original) ? original : RENAMED[original];
  const children = sanitizeDom(el, baseUrl);
  if (!tag) {
    return children;
  }
  const attrs = cleanAttributes(el, tag, baseUrl);
  if (attrs === null) {
    // Images without a usable source vanish; links without a usable target keep their text.
    return tag === 'img' ? [] : children;
  }
  if (tag === 'table') {
    // A caption is not allowed inside our tables; show it as a paragraph above instead.
    const captions = children.filter((c): c is CleanElement => c.kind === 'element' && c.tag === 'p');
    const rest = children.filter((c) => !captions.includes(c as CleanElement));
    return [...captions, element('table', attrs, rest)];
  }
  return [element(tag, attrs, VOID_TAGS.has(tag) ? [] : children)];
}

/**
 * Visits every element of the tree (depth first) and lets the callback replace it.
 *
 * @param nodes - Tree to transform.
 * @param fn - Returns replacement nodes for an element, or `undefined` to keep it.
 * @returns The transformed tree.
 */
export function mapElements(nodes: CleanNode[], fn: (el: CleanElement) => CleanNode[] | undefined): CleanNode[] {
  const out: CleanNode[] = [];
  for (const node of nodes) {
    if (node.kind === 'text') {
      out.push(node);
      continue;
    }
    const replaced = fn(node);
    if (replaced !== undefined) {
      out.push(...replaced);
      continue;
    }
    out.push({ ...node, children: mapElements(node.children, fn) });
  }
  return out;
}

/**
 * Collects all elements with the given tag in document order.
 *
 * @param nodes - Tree to search.
 * @param tag - Tag name.
 * @returns Matching elements.
 */
export function findAll(nodes: CleanNode[], tag: string): CleanElement[] {
  const found: CleanElement[] = [];
  for (const node of nodes) {
    if (node.kind === 'element') {
      if (node.tag === tag) {
        found.push(node);
      }
      found.push(...findAll(node.children, tag));
    }
  }
  return found;
}

const BLOCK_TAGS: ReadonlySet<string> = new Set([
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'li', 'pre', 'figure', 'figcaption', 'tr', 'div', 'table', 'br', 'hr',
]);

/**
 * Extracts plain text, separating block elements with newlines.
 *
 * @param nodes - Sanitised tree.
 * @returns Plain text.
 */
export function textContent(nodes: CleanNode[]): string {
  let out = '';
  for (const node of nodes) {
    if (node.kind === 'text') {
      out += node.text;
    } else {
      const inner = textContent(node.children);
      out += BLOCK_TAGS.has(node.tag) ? `\n${inner}\n` : inner;
    }
  }
  return out;
}

// XML 1.0 §2.2: everything else (C0 controls, lone surrogates, U+FFFE/FFFF) makes the
// document not well-formed, and strict EPUB readers refuse to open it.
const INVALID_XML_CHARS = /[^\u0009\u000A\u000D\u0020-\uD7FF\uE000-\uFFFD\u{10000}-\u{10FFFF}]/gu;

/**
 * Escapes text content for XHTML.
 *
 * @param text - Raw text.
 * @returns Escaped text without characters that are illegal in XML.
 */
export function escapeXmlText(text: string): string {
  return text.replace(INVALID_XML_CHARS, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

/**
 * Escapes an attribute value for a double-quoted XHTML attribute.
 *
 * @param value - Raw value.
 * @returns Escaped value.
 */
export function escapeXmlAttr(value: string): string {
  return escapeXmlText(value).replace(/"/g, '&quot;').replace(/\t/g, '&#9;').replace(/\n/g, '&#10;').replace(/\r/g, '&#13;');
}

/**
 * Serialises a sanitised tree as well-formed XHTML.
 *
 * @param nodes - Sanitised tree.
 * @returns XHTML markup (no document wrapper).
 */
export function serializeXhtml(nodes: CleanNode[]): string {
  let out = '';
  for (const node of nodes) {
    if (node.kind === 'text') {
      out += escapeXmlText(node.text);
      continue;
    }
    const attrs = Object.entries(node.attrs)
      .map(([name, value]) => ` ${name}="${escapeXmlAttr(value)}"`)
      .join('');
    out += VOID_TAGS.has(node.tag) ? `<${node.tag}${attrs}/>` : `<${node.tag}${attrs}>${serializeXhtml(node.children)}</${node.tag}>`;
  }
  return out;
}
