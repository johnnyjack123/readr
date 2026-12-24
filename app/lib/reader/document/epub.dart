import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as hp;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'doc_model.dart';
import 'html_blocks.dart';
import 'zip_access.dart';

/// Bump when block parsing changes in a way that moves text offsets; cached
/// layouts of older versions are rebuilt.
const kParserVersion = 1;

String decodeText(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

class EpubMeta {
  EpubMeta({
    this.title,
    this.authors = const [],
    this.date,
    this.publisher,
    this.language,
    this.description,
    this.subjects = const [],
    this.isbn,
  });

  final String? title;
  final List<String> authors;
  final String? date;
  final String? publisher;
  final String? language;
  final String? description;
  final List<String> subjects;

  /// ISBN-13 or ISBN-10 from `dc:identifier`, digits only.
  final String? isbn;
}

/// The first identifier that reads as an ISBN ("urn:isbn:978…",
/// "978-3-…", or one marked `opf:scheme="ISBN"`), digits (and a final X).
String? isbnFrom(Iterable<String> identifiers) {
  for (final raw in identifiers) {
    final digits = raw
        .replaceFirst(RegExp(r'^\s*(urn:)?isbn:?', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^(97[89]\d{10}|\d{9}[\dXx])$').hasMatch(digits)) return digits.toUpperCase();
  }
  return null;
}

class _Item {
  _Item(this.id, this.path, this.mediaType, this.properties);

  final String id;
  final String path;
  final String mediaType;
  final String properties;
}

/// Parsed OPF package: metadata, spine, cover and raw table of contents.
class EpubPackage {
  EpubPackage._(this.zip, this.meta, this.spine, this.coverPath, this.rawToc);

  final ZipAccess zip;
  final EpubMeta meta;

  /// Content documents in reading order (paths inside the zip).
  final List<String> spine;
  final String? coverPath;

  /// (title, path#fragment, depth)
  final List<(String, String, int)> rawToc;

  static EpubPackage open(ZipAccess zip) {
    final container = zip.read('META-INF/container.xml');
    if (container == null) throw const FormatException('Not a valid EPUB (container.xml missing)');
    final cdoc = XmlDocument.parse(decodeText(container));
    final opfPath = _all(cdoc, 'rootfile').first.getAttribute('full-path') ?? '';
    final opfBytes = zip.read(opfPath);
    if (opfBytes == null) throw const FormatException('Not a valid EPUB (OPF missing)');
    final opf = XmlDocument.parse(decodeText(opfBytes));
    final opfDir = p.posix.dirname(opfPath);
    String resolve(String href) => p.posix.normalize(p.posix.join(opfDir, Uri.decodeFull(href.split('#').first)));

    String? text(String local) {
      final e = _all(opf, local).firstOrNull;
      final t = e?.innerText.trim();
      return t == null || t.isEmpty ? null : t;
    }

    final desc = text('description');
    final meta = EpubMeta(
      title: text('title'),
      authors: [
        for (final e in _all(opf, 'creator'))
          if (e.innerText.trim().isNotEmpty) e.innerText.trim(),
      ],
      date: text('date'),
      publisher: text('publisher'),
      language: text('language'),
      description: desc == null ? null : hp.parseFragment(desc).text?.trim(),
      subjects: [
        for (final e in _all(opf, 'subject'))
          if (e.innerText.trim().isNotEmpty) e.innerText.trim(),
      ],
      isbn: isbnFrom(_all(opf, 'identifier').map((e) => e.innerText)),
    );

    final items = <String, _Item>{};
    for (final e in _all(opf, 'item')) {
      final id = e.getAttribute('id');
      final href = e.getAttribute('href');
      if (id == null || href == null) continue;
      items[id] = _Item(id, resolve(href), e.getAttribute('media-type') ?? '', e.getAttribute('properties') ?? '');
    }

    final spineEl = _all(opf, 'spine').firstOrNull;
    final spine = <String>[
      for (final ref in _all(opf, 'itemref'))
        if (items[ref.getAttribute('idref')] case final item?)
          if (item.mediaType.contains('html') || item.mediaType.contains('xml')) item.path,
    ];

    // Cover: EPUB3 property, EPUB2 meta, then naming conventions.
    String? cover = items.values.where((i) => i.properties.contains('cover-image')).firstOrNull?.path;
    if (cover == null) {
      for (final m in _all(opf, 'meta')) {
        if (m.getAttribute('name') == 'cover') {
          final item = items[m.getAttribute('content')];
          if (item != null && item.mediaType.startsWith('image/')) cover = item.path;
        }
      }
    }
    cover ??= items.values
        .where((i) => i.mediaType.startsWith('image/') && i.id.toLowerCase().contains('cover'))
        .firstOrNull
        ?.path;

    // Table of contents: EPUB3 nav first, NCX as fallback.
    final toc = <(String, String, int)>[];
    final nav = items.values.where((i) => i.properties.split(' ').contains('nav')).firstOrNull;
    if (nav != null) {
      final bytes = zip.read(nav.path);
      if (bytes != null) _parseNav(decodeText(bytes), p.posix.dirname(nav.path), toc);
    }
    if (toc.isEmpty) {
      final ncx =
          items[spineEl?.getAttribute('toc')] ?? items.values.where((i) => i.mediaType.contains('ncx')).firstOrNull;
      if (ncx != null) {
        final bytes = zip.read(ncx.path);
        if (bytes != null) _parseNcx(decodeText(bytes), p.posix.dirname(ncx.path), toc);
      }
    }
    return EpubPackage._(zip, meta, spine, cover, toc);
  }

  Uint8List? coverBytes() {
    if (coverPath != null) return zip.read(coverPath!);
    // Some books only have an XHTML cover page that wraps an image.
    if (spine.isEmpty) return null;
    final first = zip.read(spine.first);
    if (first == null) return null;
    final blocks = htmlToBlocks(decodeText(first), basePath: spine.first).blocks;
    final img = blocks.where((b) => b.kind == BlockKind.image).firstOrNull;
    final textChars = blocks.fold<int>(0, (a, b) => a + b.length);
    if (img?.src == null || textChars > 200) return null;
    return zip.read(img!.src!);
  }

  static Iterable<XmlElement> _all(XmlNode node, String local) =>
      node.descendants.whereType<XmlElement>().where((e) => e.name.local == local);

  static void _parseNav(String html, String dir, List<(String, String, int)> out) {
    final doc = hp.parse(html);
    final navs = doc.getElementsByTagName('nav');
    final toc = navs.where((n) => (n.attributes['epub:type'] ?? '').contains('toc')).firstOrNull ?? navs.firstOrNull;
    if (toc == null) return;
    void walkList(dom.Element ol, int depth) {
      for (final li in ol.children.where((c) => c.localName == 'li')) {
        final a = li.children.where((c) => c.localName == 'a' || c.localName == 'span').firstOrNull;
        if (a != null) {
          final href = a.attributes['href'];
          final title = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (title.isNotEmpty) out.add((title, href == null ? '' : _join(dir, href), depth));
        }
        for (final sub in li.children.where((c) => c.localName == 'ol')) {
          walkList(sub, depth + 1);
        }
      }
    }

    final ol = toc.getElementsByTagName('ol').firstOrNull;
    if (ol != null) walkList(ol, 0);
  }

  static void _parseNcx(String xml, String dir, List<(String, String, int)> out) {
    final doc = XmlDocument.parse(xml);
    final navMap = _all(doc, 'navMap').firstOrNull;
    if (navMap == null) return;
    void walk(XmlElement parent, int depth) {
      for (final np in parent.childElements.where((e) => e.name.local == 'navPoint')) {
        final label = _all(np, 'text').firstOrNull?.innerText.trim() ?? '';
        final src = np.childElements.where((e) => e.name.local == 'content').firstOrNull?.getAttribute('src');
        if (label.isNotEmpty && src != null) out.add((label, _join(dir, src), depth));
        walk(np, depth + 1);
      }
    }

    walk(navMap, 0);
  }

  static String _join(String dir, String href) {
    final parts = href.split('#');
    final path = p.posix.normalize(p.posix.join(dir, Uri.decodeFull(parts.first)));
    return parts.length > 1 ? '$path#${parts[1]}' : path;
  }
}

/// Section layout of an EPUB: which spine document and block range forms
/// each section. Computing it parses the whole book once, so it is cached.
class EpubLayout {
  EpubLayout(this.sections, this.toc);

  /// (spine index, first block, end block, chars)
  final List<(int, int, int, int)> sections;
  final List<TocEntry> toc;

  String toJson() => jsonEncode({
    'v': kParserVersion,
    's': [
      for (final s in sections) [s.$1, s.$2, s.$3, s.$4],
    ],
    't': [for (final t in toc) t.toJson()],
  });

  static EpubLayout? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, Object?>;
      if (j['v'] != kParserVersion) return null;
      return EpubLayout(
        [
          for (final s in (j['s']! as List).cast<List<dynamic>>())
            ((s[0] as num).toInt(), (s[1] as num).toInt(), (s[2] as num).toInt(), (s[3] as num).toInt()),
        ],
        [for (final t in (j['t']! as List)) TocEntry.fromJson((t as Map).cast())],
      );
    } on Object {
      return null;
    }
  }

  /// Parses every spine document once. Yields to the event loop between
  /// documents so a progress indicator keeps animating.
  static Future<EpubLayout> build(EpubPackage pkg, {void Function(double)? onProgress}) async {
    final sections = <(int, int, int, int)>[];
    // spine path → (first section index, block offsets per section, anchors)
    final spineFirst = <String, int>{};
    final anchorsBySpine = <String, Map<String, int>>{};
    final blockOffsets = <int, List<int>>{};
    for (var i = 0; i < pkg.spine.length; i++) {
      final path = pkg.spine[i];
      final bytes = pkg.zip.read(path);
      final parsed = bytes == null
          ? HtmlBlocks(const [], const {}, null)
          : htmlToBlocks(decodeText(bytes), basePath: path);
      spineFirst[path] = sections.length;
      anchorsBySpine[path] = parsed.anchors;
      var from = 0;
      for (final chunk in splitBlocks(parsed.blocks)) {
        final chars = chunk.fold<int>(0, (a, b) => a + b.length);
        final offsets = <int>[];
        var o = 0;
        for (final b in chunk) {
          offsets.add(o);
          o += b.length;
        }
        blockOffsets[sections.length] = offsets;
        sections.add((i, from, from + chunk.length, chars));
        from += chunk.length;
      }
      onProgress?.call((i + 1) / pkg.spine.length);
      await Future<void>.delayed(Duration.zero);
    }

    final toc = <TocEntry>[];
    for (final (title, href, depth) in pkg.rawToc) {
      final parts = href.split('#');
      final first = spineFirst[parts.first];
      if (first == null) continue;
      var section = first;
      var offset = 0;
      if (parts.length > 1) {
        final block = anchorsBySpine[parts.first]?[parts[1]];
        if (block != null) {
          // Find the section of this spine document containing the block.
          for (var s = first; s < sections.length && sections[s].$1 == sections[first].$1; s++) {
            if (block >= sections[s].$2 && block < sections[s].$3) {
              section = s;
              offset = blockOffsets[s]![block - sections[s].$2];
              break;
            }
          }
        }
      }
      toc.add(TocEntry(title: title, section: section, depth: depth, offset: offset));
    }
    return EpubLayout(sections, toc);
  }
}

/// Reflow source for EPUB files (books and saved web articles).
class EpubSource extends ReflowSource {
  EpubSource(this.pkg, this.layout);

  final EpubPackage pkg;
  final EpubLayout layout;

  // Tiny cache: the current and the neighbouring spine document.
  final _parsed = <int, HtmlBlocks>{};
  final _order = <int>[];

  @override
  int get sectionCount => layout.sections.length;

  @override
  late final List<int> sectionChars = [for (final s in layout.sections) s.$4];

  @override
  List<TocEntry> get toc => layout.toc;

  @override
  Future<DocSection> section(int index) async {
    final (spineIdx, from, to, _) = layout.sections[index];
    final parsed = _spine(spineIdx);
    final end = to.clamp(0, parsed.blocks.length);
    final start = from.clamp(0, end);
    final blocks = [
      for (final b in parsed.blocks.sublist(start, end))
        DocBlock(
          kind: b.kind,
          text: b.text,
          runs: b.runs,
          level: b.level,
          marker: b.marker,
          src: b.src,
          alt: b.alt,
          page: b.page,
        ),
    ];
    final anchors = <String, int>{
      for (final e in parsed.anchors.entries)
        if (e.value >= start && e.value < end) e.key: e.value - start,
    };
    final title = layout.toc
        .lastWhere((t) => t.section <= index, orElse: () => const TocEntry(title: '', section: 0))
        .title;
    return DocSection(index: index, blocks: blocks, title: title.isEmpty ? null : title, anchors: anchors);
  }

  HtmlBlocks _spine(int i) {
    final cached = _parsed[i];
    if (cached != null) return cached;
    final path = pkg.spine[i];
    final bytes = pkg.zip.read(path);
    final parsed = bytes == null
        ? HtmlBlocks(const [], const {}, null)
        : htmlToBlocks(decodeText(bytes), basePath: path);
    _parsed[i] = parsed;
    _order.add(i);
    if (_order.length > 3) _parsed.remove(_order.removeAt(0));
    return parsed;
  }

  @override
  Future<Uint8List?> resource(String key) async {
    if (key.startsWith('data:')) return UriData.parse(key).contentAsBytes();
    return pkg.zip.read(key);
  }

  @override
  void dispose() => pkg.zip.close();
}
