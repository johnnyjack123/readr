import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

/// The PDF viewer's menu on selected text: copy and select all.
///
/// Stands in for pdfrx's own menu, which pdfrx builds with Flutter's
/// deprecated copy of Material. That copy finds none of material_ui's
/// localizations, so the menu threw and grayed out the whole viewer.
/// [onCopy] copies the selection.
Widget? pdfContextMenu(PdfViewerContextMenuBuilderParams params, {required VoidCallback onCopy}) {
  final selection = params.textSelectionDelegate;
  final items = [
    if (params.isTextSelectionEnabled && selection.isCopyAllowed && selection.hasSelectedText)
      ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: onCopy),
    if (params.isTextSelectionEnabled && !selection.isSelectingAllText)
      ContextMenuButtonItem(
        type: ContextMenuButtonType.selectAll,
        onPressed: () => unawaited(selection.selectAllText()),
      ),
  ];
  if (items.isEmpty) return null;
  return Align(
    alignment: Alignment.topLeft,
    child: AdaptiveTextSelectionToolbar.buttonItems(
      anchors: TextSelectionToolbarAnchors(primaryAnchor: params.anchorA, secondaryAnchor: params.anchorB),
      buttonItems: items,
    ),
  );
}
