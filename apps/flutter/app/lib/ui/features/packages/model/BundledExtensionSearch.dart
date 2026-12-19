// ignore_for_file: file_names

import '../../../../core/proxy/generated/CoreProxyModels.g.dart';

final _fullWidthAscii = RegExp(r'[！-～]');
final _separators = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);
final _whitespace = RegExp(r'\s+', unicode: true);

String _key(String text) => text
    .replaceAllMapped(
      _fullWidthAscii,
      (match) => String.fromCharCode(match[0]!.codeUnitAt(0) - 0xfee0),
    )
    .toLowerCase()
    .replaceAll(_separators, '');

final _index = Expando<_Fields>();

class _Fields {
  _Fields(ExtensionCatalogCandidate entry)
    : names = {_key(entry.displayName), _key(entry.id)}..remove(''),
      authors = entry.authors.map(_key).toSet()..remove(''),
      summary = _key(entry.description);

  final Set<String> names;
  final Set<String> authors;
  final String summary;

  /// Scores identities above incidental mentions in descriptions.
  int score(String term) {
    if (names.contains(term)) return 7;
    if (authors.contains(term)) return 6;
    var weight = 0;
    for (final name in names) {
      final position = name.indexOf(term);
      if (position == 0) return 5;
      if (position > 0) weight = 4;
    }
    if (weight != 0) return weight;
    for (final author in authors) {
      final position = author.indexOf(term);
      if (position == 0) return 3;
      if (position > 0) weight = 2;
    }
    if (weight != 0) return weight;
    return summary.contains(term) ? 1 : 0;
  }
}

/// Matches all terms and preserves catalog order on ties.
List<ExtensionCatalogCandidate> searchBundledExtensions(
  String query,
  Iterable<ExtensionCatalogCandidate> entries,
) {
  final terms = query
      .split(_whitespace)
      .map(_key)
      .where((term) => term.isNotEmpty)
      .toList();
  if (terms.isEmpty) return [];
  final phrase = terms.join();
  final hits = <({ExtensionCatalogCandidate entry, int score, int order})>[];
  for (final entry in entries) {
    final fields = _index[entry] ??= _Fields(entry);
    var score = 0;
    for (final term in terms) {
      final weight = fields.score(term);
      if (weight == 0) {
        score = 0;
        break;
      }
      score += weight;
    }
    if (score == 0) continue;
    if (terms.length > 1) score += fields.score(phrase) * terms.length;
    hits.add((entry: entry, score: score, order: hits.length));
  }
  hits.sort(
    (left, right) => left.score == right.score
        ? left.order.compareTo(right.order)
        : right.score.compareTo(left.score),
  );
  return [for (final hit in hits) hit.entry];
}
