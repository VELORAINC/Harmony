import 'dart:io';

import 'package:flutter/material.dart';

class CachedArtwork extends StatefulWidget {
  const CachedArtwork({
    super.key,
    this.path,
    this.width,
    this.height,
    this.borderRadius,
    this.fallback,
  });

  final String? path;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Widget? fallback;

  @override
  State<CachedArtwork> createState() => _CachedArtworkState();
}

class _CachedArtworkState extends State<CachedArtwork> {
  late String? _currentPath;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _currentPath = widget.path;
  }

  @override
  void didUpdateWidget(covariant CachedArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _currentPath = widget.path;
      _attempt = 0;
    }
  }

  List<String> _candidates(String url) {
    // For YouTube thumbnails, try highest quality first, then fall back.
    final m = RegExp(r'i\.ytimg\.com/vi/([^/]+)/').firstMatch(url);
    if (m != null) {
      final id = m.group(1)!;
      return [
        'https://i.ytimg.com/vi/$id/maxresdefault.jpg',
        'https://i.ytimg.com/vi/$id/sddefault.jpg',
        'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      ];
    }
    return [url];
  }

  void _onError() {
    if (_currentPath == null || !_currentPath!.startsWith('http')) return;
    final cands = _candidates(_currentPath!);
    if (_attempt + 1 < cands.length) {
      setState(() {
        _attempt++;
        _currentPath = cands[_attempt];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    final path = _currentPath;
    if (path == null || path.isEmpty) {
      child = widget.fallback ?? const SizedBox.shrink();
    } else if (path.startsWith('http')) {
      child = Image.network(
        path,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _onError());
          return widget.fallback ?? const SizedBox.shrink();
        },
      );
    } else {
      final file = File(path);
      child = file.existsSync()
          ? Image.file(
              file,
              width: widget.width,
              height: widget.height,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  widget.fallback ?? const SizedBox.shrink(),
            )
          : (widget.fallback ?? const SizedBox.shrink());
    }

    if (widget.borderRadius != null) {
      return ClipRRect(borderRadius: widget.borderRadius!, child: child);
    }
    return child;
  }
}
