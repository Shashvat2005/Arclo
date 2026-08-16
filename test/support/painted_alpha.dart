import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// How visible a piece of text actually is, from 0 (invisible) to 1.
///
/// [find.text] only proves a string is in the widget tree. It says nothing
/// about whether the user can see it: an `Opacity` resting at zero, a fade
/// that never resolves, or a fully transparent colour all leave the finder
/// perfectly happy while the screen shows nothing. This walks the render tree
/// from the text up to the root and multiplies every opacity it passes
/// through by the colour's own alpha, which is the number the user sees.
double paintedAlpha(WidgetTester tester, String text) {
  final element = find.text(text).evaluate().single;
  final paragraph = element.renderObject! as RenderParagraph;

  var alpha = paragraph.text.style?.color?.a ?? 1.0;

  for (RenderObject? node = paragraph; node != null; node = node.parent) {
    if (node is RenderOpacity) alpha *= node.opacity;
    if (node is RenderAnimatedOpacity) alpha *= node.opacity.value;
  }

  return alpha;
}
