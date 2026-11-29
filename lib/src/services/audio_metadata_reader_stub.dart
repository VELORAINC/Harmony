dynamic readMetadata(Object file, {bool getImage = false}) => _EmptyMetadata();

class _EmptyMetadata {
  String? get title => null;
  String? get artist => null;
  String? get album => null;
  Duration? get duration => null;
  List<Object> get pictures => const [];
}