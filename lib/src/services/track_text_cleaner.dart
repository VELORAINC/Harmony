class TrackTextCleaner {
  TrackTextCleaner._();

  static final _keywords = <String>{
    'official',
    'video',
    'visualizer',
    'lyrics',
    'lyric',
    'audio',
    'mv',
    'clip',
    'feat',
    'feat.',
    'ft',
    'ft.',
    'featuring',
  };

  static String cleanTitle(String input) {
    var s = input.replaceAll('❌', ' ');
    // Remove bracketed/parenthesized junk segments.
    s = s.replaceAllMapped(RegExp(r'\([^)]*\)'), (m) {
      final inner = m.group(0)!.toLowerCase();
      if (_keywords.any(inner.contains)) return ' ';
      return m.group(0)!;
    });
    s = s.replaceAllMapped(RegExp(r'\[[^\]]*\]'), (m) {
      final inner = m.group(0)!.toLowerCase();
      if (_keywords.any(inner.contains)) return ' ';
      return m.group(0)!;
    });
    // Remove feat. segments even without parentheses.
    s = s.replaceAll(RegExp(r'\bfeat\.?\b.*', caseSensitive: false), ' ');
    s = s.replaceAll(RegExp(r'\bft\.?\b.*', caseSensitive: false), ' ');
    s = s.replaceAll('|', ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Trim trailing separators.
    s = s.replaceAll(RegExp(r'[\s\-–—]+$'), '').trim();
    return s.isEmpty ? input.trim() : s;
  }

  static String cleanArtist(String input) {
    var parts = input
        .split(RegExp(r'[/,&;|]'))
        .expand(
          (p) => p.split(
            RegExp(
              r'\bfeat\.?\b|\bft\.?\b|\bfeaturing\b',
              caseSensitive: false,
            ),
          ),
        )
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    // Deduplicate case-insensitively.
    final seen = <String>{};
    final unique = <String>[];
    for (final p in parts) {
      final key = p.toLowerCase();
      if (seen.add(key)) unique.add(p);
    }
    if (unique.isEmpty) return input.trim();
    return unique.join(' · ');
  }
}
