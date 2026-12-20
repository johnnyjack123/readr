import 'package:flutter_test/flutter_test.dart';
import 'package:readr/core/widgets/bento_grid.dart';

void main() {
  const s = TileSpan.square;
  const w = TileSpan.wide;
  const t = TileSpan.tall;

  int rowsOf(List<TileSpan> spans, List<(int, int)> spots) {
    var rows = 0;
    for (var i = 0; i < spans.length; i++) {
      final end = spots[i].$2 + spans[i].rows;
      if (end > rows) rows = end;
    }
    return rows;
  }

  void expectNoHoles(List<TileSpan> spans, int columns) {
    final spots = BentoGrid.pack(spans, columns);
    final area = spans.fold(0, (a, x) => a + x.columns * x.rows);
    expect(rowsOf(spans, spots) * columns, area, reason: 'grid has holes');
  }

  test('fills holes with later tiles', () {
    // Three columns: the second wide tile does not fit next to the first,
    // so it starts row 1 and the square fills the hole it left in row 0.
    expect(BentoGrid.pack([w, w, s], 3), [(0, 0), (0, 1), (2, 0)]);
    // A tall tile takes the first column where both of its cells are free.
    expect(BentoGrid.pack([w, s, t, s], 4), [(0, 0), (2, 0), (3, 0), (0, 1)]);
  });

  test('stats layout packs without holes in 4 and 2 columns', () {
    final spans = [w, w, t, w, s, s, s, s, s, s, s, s];
    expectNoHoles(spans, 4);
    expectNoHoles(spans, 2);
  });

  test('tiles never overlap', () {
    final spans = [t, w, s, t, w, s, s, w, t, s];
    for (final columns in [2, 3, 4]) {
      final spots = BentoGrid.pack(spans, columns);
      final used = <(int, int)>{};
      for (var i = 0; i < spans.length; i++) {
        for (var r = 0; r < spans[i].rows; r++) {
          for (var c = 0; c < spans[i].columns; c++) {
            final cell = (spots[i].$1 + c, spots[i].$2 + r);
            expect(used.add(cell), isTrue, reason: 'overlap at $cell with $columns columns');
            expect(cell.$1, lessThan(columns));
          }
        }
      }
    }
  });
}
