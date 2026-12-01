dynamic readMetadata(Object file, {bool getImage = false}) => _EmptyMetadata();

class _EmptyMetadata {
  String? get title => null;
  String? get artist => null;
  String? get album => null;
  List<String> get performers => const [];
  Duration? get duration => null;
  List<Object> get pictures => const [];
}

class MP3Parser {
  MP3Parser({bool fetchImage = false});

  dynamic parse(Object reader) => null;
}

class FlacParser {
  FlacParser({bool fetchImage = false});

  dynamic parse(Object reader) => null;
}

class OGGParser {
  OGGParser({bool fetchImage = false});

  dynamic parse(Object reader) => null;
}

class WebmParser {
  WebmParser({bool fetchImage = false});

  dynamic parse(Object reader) => null;
}
