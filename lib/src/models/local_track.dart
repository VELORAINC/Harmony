class LocalTrack {
  const LocalTrack({
    required this.path,
    required this.title,
    required this.artist,
    this.album = '',
    this.durationMs = 0,
    this.coverPath,
    this.modifiedAt,
  });

  final String path;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? coverPath;
  final DateTime? modifiedAt;
}

String trackPathKey(String path) {
  final normalized = path.replaceAll(r'\', '/');
  return normalized.replaceFirst(
    RegExp(r'^/sdcard(?=/|$)', caseSensitive: false),
    '/storage/emulated/0',
  );
}

List<LocalTrack> uniqueTracksByPath(Iterable<LocalTrack> tracks) {
  final seen = <String>{};
  return tracks.where((track) {
    if (track.path.isEmpty) return false;
    return seen.add(trackPathKey(track.path));
  }).toList();
}

List<LocalTrack> sortTracksAlphabetically(Iterable<LocalTrack> tracks) {
  final sorted = tracks.toList();
  sorted.sort(compareTracksAlphabetically);
  return sorted;
}

List<LocalTrack> sortTracksNewestFirst(Iterable<LocalTrack> tracks) {
  final sorted = tracks.toList();
  sorted.sort((a, b) {
    final dateComparison = (b.modifiedAt?.millisecondsSinceEpoch ?? -1)
        .compareTo(a.modifiedAt?.millisecondsSinceEpoch ?? -1);
    if (dateComparison != 0) return dateComparison;
    return compareTracksAlphabetically(a, b);
  });
  return sorted;
}

int compareTracksAlphabetically(LocalTrack a, LocalTrack b) {
  final titleComparison = _alphabeticalKey(a.title)
      .compareTo(_alphabeticalKey(b.title));
  if (titleComparison != 0) return titleComparison;
  return a.path.compareTo(b.path);
}

String _alphabeticalKey(String title) => title
    .trim()
    .toLowerCase()
    .replaceAll(RegExp('[áàâäãå]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôöõ]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ñ', 'n\u{10ffff}');
