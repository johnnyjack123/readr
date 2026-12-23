import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:readr/features/shell/add_sheet.dart';
import 'package:readr/import/online_covers.dart';
import 'package:readr/reader/document/epub.dart';

void main() {
  group('isbnFrom', () {
    test('reads the usual spellings', () {
      expect(isbnFrom(['urn:isbn:978-3-16-148410-0']), '9783161484100');
      expect(isbnFrom(['urn:uuid:1234', 'ISBN 3-499-13599-x']), '349913599X');
      expect(isbnFrom(['9780441013593']), '9780441013593');
    });

    test('ignores other identifiers', () {
      expect(isbnFrom(['urn:uuid:0b3c5b2c-1d1e-4f6a-9c1a-2b3c4d5e6f70', 'calibre:123']), isNull);
    });
  });

  test('sameTitle ignores case, punctuation and subtitles', () {
    expect(sameTitle('Dune', 'DUNE: Der Wüstenplanet'), isTrue);
    expect(sameTitle('Der Herr der Ringe', 'Herr der Ringe'), isFalse);
    expect(sameTitle('Momo', 'Momo (Roman)'), isTrue);
  });

  test('extractUrl finds the link in shared text', () {
    expect(extractUrl('Spannender Artikel – https://example.org/a?b=1.'), 'https://example.org/a?b=1');
    expect(extractUrl('(see http://example.org/x)'), 'http://example.org/x');
    expect(extractUrl('no link here'), isNull);
  });

  group('OpenLibraryCovers', () {
    final jpeg = Uint8List(5000);

    test('prefers the ISBN and fetches the large cover', () async {
      final asked = <Uri>[];
      final source = OpenLibraryCovers(
        client: MockClient((r) async {
          asked.add(r.url);
          if (r.url.path == '/search.json') {
            return http.Response(
              jsonEncode({
                'docs': [
                  {'cover_i': 42, 'title': 'Dune'},
                ],
              }),
              200,
            );
          }
          return http.Response.bytes(jpeg, 200);
        }),
      );
      final bytes = await source.find(title: 'Dune', author: 'Frank Herbert', isbn: '9780441013593');
      expect(bytes, hasLength(5000));
      expect(asked.first.queryParameters['isbn'], '9780441013593');
      expect(asked.last.toString(), 'https://covers.openlibrary.org/b/id/42-L.jpg');
    });

    test('a title search skips other books and placeholders', () async {
      final source = OpenLibraryCovers(
        client: MockClient((r) async {
          if (r.url.path == '/search.json') {
            return http.Response(
              jsonEncode({
                'docs': [
                  {'cover_i': 1, 'title': 'Something else'},
                  {'title': 'Momo'},
                  {'cover_i': 7, 'title': 'Momo'},
                ],
              }),
              200,
            );
          }
          // A tiny image is Open Library's "no cover" placeholder.
          return http.Response.bytes(r.url.path.contains('/7-') ? Uint8List(100) : jpeg, 200);
        }),
      );
      expect(await source.find(title: 'Momo', author: 'Michael Ende'), isNull);
    });

    test('a title without an author is not searched', () async {
      var calls = 0;
      final source = OpenLibraryCovers(
        client: MockClient((r) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      expect(await source.find(title: 'Notes'), isNull);
      expect(calls, 0);
    });
  });
}
