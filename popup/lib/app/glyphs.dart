import 'package:flutter/services.dart';

import 'glyph_coverage.g.dart';

/// Text the bundled Roboto can't draw would make CanvasKit fetch a fallback
/// font from the network. The extension doesn't (privacy, and the fetch is
/// blocked anyway), so text from feeds, imports and typing is filtered to the
/// covered set: emoji and scripts outside Roboto (e.g. CJK) are dropped.

/// Whether [codePoint] is drawable. Control characters (newline, tab) are
/// always kept: they don't need a glyph.
bool canRender(int codePoint) {
  if (codePoint < 0x20) return true;
  var lo = 0;
  var hi = robotoCoverage.length ~/ 2 - 1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (codePoint < robotoCoverage[2 * mid]) {
      hi = mid - 1;
    } else if (codePoint > robotoCoverage[2 * mid + 1]) {
      lo = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

final _spaces = RegExp(r' {2,}');

/// [text] without code points Roboto can't draw. Returns [text] itself when
/// nothing needs removing (the common case).
String renderable(String text) {
  var clean = true;
  for (final r in text.runes) {
    if (!canRender(r)) {
      clean = false;
      break;
    }
  }
  if (clean) return text;
  final kept = String.fromCharCodes(text.runes.where(canRender));
  return kept.replaceAll(_spaces, ' ').trim();
}

/// Drops undrawable characters as they are typed or pasted.
class RenderableTextFormatter extends TextInputFormatter {
  const RenderableTextFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = String.fromCharCodes(newValue.text.runes.where(canRender));
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

const renderableInput = [RenderableTextFormatter()];
