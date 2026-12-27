/// Ranking uses only titles already available in the catalogue.
class LibrarySearch {
  LibrarySearch(String query) : query = _normalise(query);

  final String query;
  bool get isEmpty => query.isEmpty;

  static const _numbers = {
    'i': '1',
    'ii': '2',
    'iii': '3',
    'iv': '4',
    'v': '5',
    'vi': '6',
    'vii': '7',
    'viii': '8',
    'ix': '9',
    'x': '10',
    'xi': '11',
    'xii': '12',
    'xiii': '13',
    'xiv': '14',
    'xv': '15',
    'xvi': '16',
  };
  static const _aliases = {
    'rdr2': 'red dead redemption 2',
    'cs2': 'counter strike 2',
    'bg3': 'baldurs gate 3',
    'gta5': 'grand theft auto 5',
    'gtav': 'grand theft auto 5',
  };
  static final _punctuation = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);
  static final _trademarks = RegExp('[™®℠©]');
  static final _apostrophes = RegExp("['’]");
  static final _number = RegExp(r'^\d+$');

  static String _normalise(String title) {
    final clean = title
        .toLowerCase()
        .replaceAll(_trademarks, '')
        .replaceAll(_apostrophes, '')
        .replaceAll(_punctuation, ' ')
        .trim();
    final words = clean.split(' ');
    return [
      for (var i = 0; i < words.length; i++)
        if (i > 0) _numbers[words[i]] ?? words[i] else words[i],
    ].join(' ');
  }

  /// Lower scores rank higher. Null means the title is outside the search.
  int? score(String title) {
    final name = _normalise(title);
    if (name == query) return 0;
    if (name.startsWith(query)) return 1;

    final words = name.split(' ').where((word) => word.isNotEmpty).toList();
    final tokens = query.split(' ');
    final compact = tokens.join();
    final alias = _aliases[compact];
    final acronym = words
        .map((word) => _number.hasMatch(word)
            ? word
            : String.fromCharCode(word.runes.first))
        .join();
    if (compact.length >= 2 &&
        (acronym == compact ||
            (alias != null && (name == alias || name.startsWith('$alias '))))) {
      return 2;
    }

    if (_wordPrefixes(words, tokens)) return 3;
    if (name.contains(query) ||
        (compact.length >= 3 && words.join().contains(compact))) return 4;
    if (compact.runes.length < 3) return null;

    // Match fuzzy words in order. Short tokens must still match literally.
    var next = 0;
    var cost = 0;
    for (final token in tokens) {
      final length = token.runes.length;
      final limit = length >= 7
          ? 2
          : length >= 3
              ? 1
              : 0;
      int? best;
      var index = next;
      for (var i = next; i < words.length; i++) {
        final word = words[i];
        final distance = word.startsWith(token)
            ? 0
            : limit == 0 || (word.runes.length - length).abs() > limit
                ? limit + 1
                : _distance(token, word);
        if (distance <= limit && (best == null || distance < best)) {
          best = distance;
          index = i;
          if (distance == 0) break;
        }
      }
      if (best == null) return null;
      next = index + 1;
      cost += best;
    }
    return 5 + cost;
  }

  static bool _wordPrefixes(List<String> words, List<String> tokens) {
    var position = 0;
    for (final token in tokens) {
      while (position < words.length && !words[position].startsWith(token)) {
        position++;
      }
      if (position == words.length) return false;
      position++;
    }
    return true;
  }

  // Include adjacent transpositions, a common typing error.
  static int _distance(String a, String b) {
    final first = a.runes.toList(), second = b.runes.toList();
    var previous = List.generate(second.length + 1, (index) => index);
    var earlier = previous;
    for (var i = 1; i <= first.length; i++) {
      final current = [i];
      for (var j = 1; j <= second.length; j++) {
        var value = current[j - 1] + 1;
        if (previous[j] + 1 < value) value = previous[j] + 1;
        final replace =
            previous[j - 1] + (first[i - 1] == second[j - 1] ? 0 : 1);
        if (replace < value) value = replace;
        if (i > 1 &&
            j > 1 &&
            first[i - 1] == second[j - 2] &&
            first[i - 2] == second[j - 1] &&
            earlier[j - 2] + 1 < value) {
          value = earlier[j - 2] + 1;
        }
        current.add(value);
      }
      earlier = previous;
      previous = current;
    }
    return previous.last;
  }
}
