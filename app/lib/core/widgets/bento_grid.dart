import 'package:flutter/widgets.dart';

/// Footprint of a [BentoTile] in grid cells.
enum TileSpan {
  /// 1 × 1
  square(1, 1),

  /// 2 columns × 1 row
  wide(2, 1),

  /// 1 column × 2 rows
  tall(1, 2);

  const TileSpan(this.columns, this.rows);

  final int columns;
  final int rows;
}

class BentoTile {
  const BentoTile({required this.span, required this.child});

  final TileSpan span;
  final Widget child;
}

/// A grid of square cells that tiles may span (square, wide, tall), packed
/// densely: every tile takes the first free spot from the top left, so
/// later small tiles fill holes left by larger ones (CSS
/// `grid-auto-flow: dense`). Cells stay square at every width.
class BentoGrid extends StatelessWidget {
  const BentoGrid({super.key, required this.tiles, required this.columns, required this.gap});

  final List<BentoTile> tiles;
  final int columns;
  final double gap;

  /// Top-left cell (column, row) of each tile.
  static List<(int, int)> pack(List<TileSpan> spans, int columns) {
    final taken = <List<bool>>[];
    bool free(int col, int row, TileSpan s) {
      if (col + s.columns > columns) return false;
      for (var r = row; r < row + s.rows; r++) {
        if (r >= taken.length) continue;
        for (var c = col; c < col + s.columns; c++) {
          if (taken[r][c]) return false;
        }
      }
      return true;
    }

    final out = <(int, int)>[];
    for (final s in spans) {
      // A tile wider than the grid is clamped to it.
      final span = s.columns > columns ? TileSpan.square : s;
      var placed = false;
      for (var row = 0; !placed; row++) {
        for (var col = 0; col < columns && !placed; col++) {
          if (!free(col, row, span)) continue;
          while (taken.length < row + span.rows) {
            taken.add(List.filled(columns, false));
          }
          for (var r = row; r < row + span.rows; r++) {
            for (var c = col; c < col + span.columns; c++) {
              taken[r][c] = true;
            }
          }
          out.add((col, row));
          placed = true;
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cell = (box.maxWidth - gap * (columns - 1)) / columns;
        final spans = [for (final t in tiles) t.span.columns > columns ? TileSpan.square : t.span];
        final spots = pack(spans, columns);
        var rows = 0;
        for (var i = 0; i < spots.length; i++) {
          final end = spots[i].$2 + spans[i].rows;
          if (end > rows) rows = end;
        }
        double extent(int n) => n * cell + (n - 1) * gap;
        return SizedBox(
          height: rows == 0 ? 0 : extent(rows),
          child: Stack(
            children: [
              for (var i = 0; i < tiles.length; i++)
                Positioned(
                  left: spots[i].$1 * (cell + gap),
                  top: spots[i].$2 * (cell + gap),
                  width: extent(spans[i].columns),
                  height: extent(spans[i].rows),
                  child: tiles[i].child,
                ),
            ],
          ),
        );
      },
    );
  }
}
