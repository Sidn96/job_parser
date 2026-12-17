/// Extractive (non-AI) job summaries.
library;

import 'models/scored_job.dart';
import 'tokenizer.dart';

/// Maximum characters of the lead, and of each highlight sentence.
const int maxSummaryChars = 220;

/// Sentences in the lead.
const int leadSentences = 2;

/// Maximum highlight sentences.
const int maxHighlights = 3;

final _sentenceBreak = RegExp(r'(?<=[.!?])\s+(?=["“‘(\[]?[A-Z0-9])');

/// Splits [text] into sentences: each line (paragraph / bullet) is split
/// on `.`, `!` or `?` followed by whitespace and a capital letter or digit.
List<String> splitSentences(String text) => [
      for (final line in text.split('\n'))
        for (final s in line.split(_sentenceBreak))
          if (s.trim().isNotEmpty) s.trim(),
    ];

/// Shortens [text] to at most [max] characters, cutting at a word boundary
/// and appending `…` when anything was removed.
String truncate(String text, [int max = maxSummaryChars]) {
  if (text.length <= max) return text;
  final cut = text.substring(0, max - 1);
  // If the cut already falls on a word boundary, keep the last word whole.
  final atBoundary = text[max - 1] == ' ';
  final lastSpace = cut.lastIndexOf(' ');
  final base =
      atBoundary || lastSpace <= max ~/ 2 ? cut : cut.substring(0, lastSpace);
  return '${base.replaceAll(RegExp(r'[\s,;:.\-–—]+$'), '')}…';
}

/// Builds a [JobSummary] from [descriptionText].
///
/// The lead is the first [leadSentences] sentences, truncated to
/// [maxSummaryChars]. Highlights are up to [maxHighlights] further sentences,
/// picked by walking [skillVariants] in priority order (highest weight first)
/// and taking the first unused sentence that contains any variant phrase of
/// that skill (phrases in `phraseOf` form). Highlights keep document order.
JobSummary summarize(
  String descriptionText, {
  List<Set<String>> skillVariants = const [],
}) {
  final sentences = splitSentences(descriptionText);
  if (sentences.isEmpty) return JobSummary.empty;

  final lead = truncate(sentences.take(leadSentences).join(' '));

  final picked = <int>{};
  if (skillVariants.isNotEmpty && sentences.length > leadSentences) {
    final tokenized = <int, TokenizedText>{};
    TokenizedText tokensAt(int i) =>
        tokenized.putIfAbsent(i, () => TokenizedText(sentences[i]));

    for (final variants in skillVariants) {
      if (picked.length >= maxHighlights) break;
      for (var i = leadSentences; i < sentences.length; i++) {
        if (picked.contains(i)) continue;
        final tokens = tokensAt(i);
        if (variants.any(tokens.containsPhrase)) {
          picked.add(i);
          break;
        }
      }
    }
  }

  final highlights = (picked.toList()..sort())
      .map((i) => truncate(sentences[i]))
      .toList(growable: false);
  return JobSummary(lead: lead, highlights: highlights);
}
