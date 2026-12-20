import 'dart:typed_data';

import 'package:markdown/markdown.dart' as md;

import 'doc_model.dart';
import 'epub.dart' show decodeText;
import 'html_blocks.dart';

/// Source for single-file documents that are small enough to parse at once
/// (TXT, Markdown, HTML).
class BlocksSource extends ReflowSource {
  BlocksSource(List<DocBlock> blocks, {Map<String, int> anchors = const {}}) {
    final chunks = splitBlocks(blocks);
    var start = 0;
    for (var i = 0; i < chunks.length; i++) {
      final end = start + chunks[i].length;
      _sections.add(
        DocSection(
          index: i,
          blocks: chunks[i],
          anchors: {
            for (final e in anchors.entries)
              if (e.value >= start && e.value < end) e.key: e.value - start,
          },
        ),
      );
      start = end;
    }
    toc = [
      for (final s in _sections)
        for (final b in s.blocks)
          if (b.kind == BlockKind.heading && b.level <= 3)
            TocEntry(title: b.text, section: s.index, depth: b.level - 1, offset: b.offset),
    ];
  }

  final _sections = <DocSection>[];

  @override
  late final List<TocEntry> toc;

  @override
  int get sectionCount => _sections.length;

  @override
  late final List<int> sectionChars = [for (final s in _sections) s.charCount];

  @override
  Future<DocSection> section(int index) async => _sections[index];

  @override
  Future<Uint8List?> resource(String key) async => key.startsWith('data:') ? UriData.parse(key).contentAsBytes() : null;

  factory BlocksSource.html(Uint8List bytes) {
    final parsed = htmlToBlocks(decodeText(bytes));
    return BlocksSource(parsed.blocks, anchors: parsed.anchors);
  }

  factory BlocksSource.markdown(Uint8List bytes) {
    final html = md.markdownToHtml(decodeText(bytes), extensionSet: md.ExtensionSet.gitHubWeb);
    final parsed = htmlToBlocks(html);
    return BlocksSource(parsed.blocks, anchors: parsed.anchors);
  }

  factory BlocksSource.plainText(Uint8List bytes) => BlocksSource(plainTextBlocks(decodeText(bytes)));
}

final _chapterLine = RegExp(
  r'^(kapitel|chapter|teil|part|buch|book|prolog|epilog|prologue|epilogue|vorwort|nachwort)\b.{0,60}$',
  caseSensitive: false,
);

/// Splits plain text into paragraphs, recognising chapter lines as headings.
List<DocBlock> plainTextBlocks(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  var paras = normalized.split(RegExp(r'\n\s*\n'));
  final lineCount = '\n'.allMatches(normalized).length;
  // Files without blank lines use one line per paragraph.
  if (paras.length < 3 && lineCount > 20) paras = normalized.split('\n');
  final out = <DocBlock>[];
  for (final raw in paras) {
    final t = raw.replaceAll(RegExp(r'[ \t]*\n[ \t]*'), ' ').replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    if (t.isEmpty) continue;
    final letters = t.replaceAll(RegExp(r'[^A-Za-zÄÖÜäöüß]'), '');
    final shouty = t.length < 60 && letters.length >= 3 && letters == letters.toUpperCase();
    if (_chapterLine.hasMatch(t) || shouty) {
      out.add(DocBlock(kind: BlockKind.heading, text: t, level: 2));
    } else {
      out.add(DocBlock(kind: BlockKind.paragraph, text: t));
    }
  }
  return out;
}
