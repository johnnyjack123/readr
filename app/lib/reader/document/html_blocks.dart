import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as hp;
import 'package:path/path.dart' as p;

import 'doc_model.dart';

/// Result of converting one HTML/XHTML document.
class HtmlBlocks {
  HtmlBlocks(this.blocks, this.anchors, this.title);

  final List<DocBlock> blocks;
  final Map<String, int> anchors;
  final String? title;
}

/// Converts HTML into reflowable [DocBlock]s.
///
/// Publisher CSS is deliberately ignored (apart from bold/italic hints):
/// readr renders every book in the reader's own typography, which is what
/// makes themes, font sizes and the PDF reflow look consistent.
/// [basePath] is the document's path inside its container and is used to
/// resolve relative image references.
HtmlBlocks htmlToBlocks(String html, {String basePath = ''}) {
  final doc = hp.parse(html);
  final b = _Builder(basePath);
  final root = doc.body ?? doc.documentElement;
  if (root != null) b.walk(root);
  b.flush();
  final title = doc.querySelector('title')?.text.trim();
  return HtmlBlocks(b.blocks, b.anchors, title == null || title.isEmpty ? null : title);
}

final _ws = RegExp(r'[ \t\n\r\f]+');

const _skip = {
  'script', 'style', 'head', 'noscript', 'template', 'iframe', 'object', 'embed', 'video', //
  'audio', 'button', 'input', 'select', 'textarea', 'form', 'canvas', 'map', 'title', 'link',
  'meta',
};

const _containers = {
  'p', 'div', 'section', 'article', 'header', 'footer', 'main', 'aside', 'nav', 'address', //
  'center', 'dd', 'dt', 'dl', 'body', 'html', 'figure', 'details', 'summary', 'table', 'tbody',
  'thead', 'tfoot', 'hgroup', 'search',
};

class _Builder {
  _Builder(this.basePath);

  final String basePath;
  final blocks = <DocBlock>[];
  final anchors = <String, int>{};

  final _buf = StringBuffer();
  int _lastChar = 0x0A;
  final _runs = <InlineRun>[];

  int _flags = 0;
  String? _href;
  int _runStart = 0;

  BlockKind? _forced;
  int _forcedLevel = 0;
  int _quoteDepth = 0;
  bool _pre = false;
  final _lists = <int?>[];
  int _liDepth = 0;
  String? _pendingMarker;

  void walk(dom.Node node) {
    for (final child in node.nodes) {
      if (child is dom.Text) {
        _addText(child.data);
      } else if (child is dom.Element) {
        _element(child);
      }
    }
  }

  void _element(dom.Element e) {
    final tag = e.localName?.toLowerCase() ?? '';
    if (_skip.contains(tag)) return;
    final epubType = e.attributes['epub:type'] ?? '';
    if (epubType.contains('pagebreak')) return;
    final style = (e.attributes['style'] ?? '').replaceAll(' ', '').toLowerCase();
    if (style.contains('display:none')) return;
    final id = e.attributes['id'];
    if (id != null) anchors.putIfAbsent(id, () => blocks.length);

    switch (tag) {
      case 'br':
        _append('\n');
      case 'hr':
        flush();
        blocks.add(DocBlock(kind: BlockKind.divider));
      case 'img':
        _image(e.attributes['src'], e.attributes['alt']);
      case 'image':
        _image(e.attributes['xlink:href'] ?? e.attributes['href'], null);
      case 'svg':
        for (final im in e.getElementsByTagName('image')) {
          _image(im.attributes['xlink:href'] ?? im.attributes['href'], null);
        }
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _forcedBlock(e, BlockKind.heading, int.parse(tag.substring(1)));
      case 'pre':
        flush();
        _pre = true;
        _forcedBlock(e, BlockKind.pre, 0);
        _pre = false;
      case 'figcaption' || 'caption':
        _forcedBlock(e, BlockKind.caption, 0);
      case 'blockquote':
        flush();
        _quoteDepth++;
        walk(e);
        flush();
        _quoteDepth--;
      case 'ul' || 'ol' || 'menu':
        flush();
        _lists.add(tag == 'ol' ? (int.tryParse(e.attributes['start'] ?? '') ?? 1) : null);
        walk(e);
        flush();
        _lists.removeLast();
      case 'li':
        flush();
        final counter = _lists.isEmpty ? null : _lists.last;
        if (counter != null) {
          _pendingMarker = '$counter.';
          _lists[_lists.length - 1] = counter + 1;
        } else {
          _pendingMarker = _lists.length.isOdd || _lists.isEmpty ? '•' : '◦';
        }
        _liDepth++;
        walk(e);
        flush();
        _liDepth--;
        _pendingMarker = null;
      case 'tr':
        flush();
        var first = true;
        for (final cell in e.children) {
          if (cell.localName != 'td' && cell.localName != 'th') continue;
          if (!first) _append('  ·  ');
          first = false;
          _inline(cell, cell.localName == 'th' ? Inline.bold : 0, null);
        }
        flush();
      default:
        if (_containers.contains(tag)) {
          flush();
          _inline(e, _styleFlags(style), null);
          flush();
        } else {
          _inline(e, _tagFlags(tag) | _styleFlags(style), tag == 'a' ? e.attributes['href'] : null);
        }
    }
  }

  int _tagFlags(String tag) => switch (tag) {
    'b' || 'strong' => Inline.bold,
    'i' || 'em' || 'cite' || 'dfn' || 'var' => Inline.italic,
    'code' || 'kbd' || 'samp' || 'tt' => Inline.code,
    'a' => Inline.link,
    'sup' => Inline.sup,
    'sub' => Inline.sub,
    'u' || 'ins' => Inline.underline,
    's' || 'strike' || 'del' => Inline.strike,
    _ => 0,
  };

  int _styleFlags(String style) {
    var f = 0;
    if (style.contains('font-style:italic')) f |= Inline.italic;
    if (RegExp(r'font-weight:(bold|[6-9]00)').hasMatch(style)) f |= Inline.bold;
    return f;
  }

  void _inline(dom.Element e, int addFlags, String? href) {
    if (addFlags == 0 && href == null) {
      walk(e);
      return;
    }
    final prevFlags = _flags;
    final prevHref = _href;
    _setStyle(_flags | addFlags, href ?? _href);
    walk(e);
    _setStyle(prevFlags, prevHref);
  }

  void _forcedBlock(dom.Element e, BlockKind kind, int level) {
    flush();
    final prevForced = _forced;
    final prevLevel = _forcedLevel;
    _forced = kind;
    _forcedLevel = level;
    walk(e);
    flush();
    _forced = prevForced;
    _forcedLevel = prevLevel;
  }

  void _image(String? src, String? alt) {
    if (src == null || src.isEmpty) return;
    flush();
    String key;
    if (src.startsWith('data:') || src.startsWith('http://') || src.startsWith('https://')) {
      key = src;
    } else {
      final decoded = Uri.decodeFull(src.split('#').first);
      key = p.posix.normalize(p.posix.join(p.posix.dirname(basePath), decoded));
      if (key.startsWith('./')) key = key.substring(2);
    }
    blocks.add(DocBlock(kind: BlockKind.image, src: key, alt: alt));
  }

  void _setStyle(int flags, String? href) {
    if (flags == _flags && href == _href) return;
    _closeRun();
    _flags = flags;
    _href = href;
    _runStart = _buf.length;
  }

  void _closeRun() {
    if (_flags != 0 && _buf.length > _runStart) {
      _runs.add(InlineRun(_runStart, _buf.length, _flags, _href));
    }
    _runStart = _buf.length;
  }

  void _addText(String raw) {
    if (raw.isEmpty) return;
    var s = raw.replaceAll('\u00AD', '');
    if (_pre) {
      _append(s);
      return;
    }
    s = s.replaceAll(_ws, ' ');
    if (s.startsWith(' ') && (_lastChar == 0x20 || _lastChar == 0x0A)) s = s.substring(1);
    if (s.isEmpty) return;
    _append(s);
  }

  void _append(String s) {
    if (s.isEmpty) return;
    _buf.write(s);
    _lastChar = s.codeUnitAt(s.length - 1);
  }

  void flush() {
    _closeRun();
    final raw = _buf.toString();
    final kind =
        _forced ??
        (_liDepth > 0
            ? BlockKind.listItem
            : _quoteDepth > 0
            ? BlockKind.quote
            : BlockKind.paragraph);
    final keepInner = kind == BlockKind.pre;
    final trimmedLeft = keepInner ? raw.replaceFirst(RegExp(r'^\n+'), '') : raw.trimLeft();
    final lead = raw.length - trimmedLeft.length;
    final text = keepInner ? trimmedLeft.replaceFirst(RegExp(r'\s+$'), '') : trimmedLeft.trimRight();
    if (text.isNotEmpty) {
      final runs = <InlineRun>[
        for (final r in _runs)
          if (r.end - lead > 0 && r.start - lead < text.length)
            InlineRun((r.start - lead).clamp(0, text.length), (r.end - lead).clamp(0, text.length), r.flags, r.href),
      ];
      blocks.add(
        DocBlock(
          kind: kind,
          text: text,
          runs: runs,
          level: kind == BlockKind.heading ? _forcedLevel : (kind == BlockKind.listItem ? _liDepth : 0),
          marker: kind == BlockKind.listItem ? _pendingMarker : null,
        ),
      );
      if (kind == BlockKind.listItem) _pendingMarker = null;
    }
    _buf.clear();
    _runs.clear();
    _lastChar = 0x0A;
    _runStart = 0;
  }
}
