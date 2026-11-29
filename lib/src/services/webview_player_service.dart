import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class WebViewPlayerService {
  WebViewPlayerService._();
  static final instance = WebViewPlayerService._();

  InAppWebViewController? controller;
  bool muted = true;
  void Function()? onEnded;
  void Function(Duration position, Duration duration)? onProgress;
  void Function(bool isPlaying)? onStateChanged;
  void Function(bool muted)? onMutedChanged;

  Future<void> loadAndPlay(String url) async {
    final c = controller;
    if (c == null) return;
    await c.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> play() async {
    final c = controller;
    if (c == null) return;
    await c.evaluateJavascript(source: "var v=document.querySelector('video'); if(v){v.play();}");
  }

  Future<void> pause() async {
    final c = controller;
    if (c == null) return;
    await c.evaluateJavascript(source: "var v=document.querySelector('video'); if(v){v.pause();}");
  }

  Future<void> seek(Duration d) async {
    final c = controller;
    if (c == null) return;
    await c.evaluateJavascript(source: "var v=document.querySelector('video'); if(v){v.currentTime=${d.inSeconds};}");
  }

  Future<void> unmute() async {
    final c = controller;
    if (c == null) return;
    await c.evaluateJavascript(source: "var v=document.querySelector('video'); if(v){v.muted=false;v.volume=1;try{v.play();}catch(e){}}");
  }

  Future<void> setMuted(bool m) async {
    final c = controller;
    if (c == null) return;
    muted = m;
    await c.evaluateJavascript(source: "var v=document.querySelector('video'); if(v){v.muted=${m ? 'true' : 'false'};v.volume=1;try{v.play();}catch(e){}}");
    onMutedChanged?.call(m);
  }

  void attachHandlers(InAppWebViewController c) {
    controller = c;
    c.addJavaScriptHandler(handlerName: 'onEnded', callback: (_) {
      onEnded?.call();
      return null;
    });
    c.addJavaScriptHandler(handlerName: 'onTimeUpdate', callback: (args) {
      if (args.isNotEmpty && args.first is Map) {
        final m = args.first as Map;
        final cur = (m['currentTime'] as num?)?.toDouble() ?? 0;
        final dur = (m['duration'] as num?)?.toDouble() ?? 0;
        if (cur.isFinite && dur.isFinite && dur > 0) {
          onProgress?.call(Duration(milliseconds: (cur * 1000).toInt()), Duration(milliseconds: (dur * 1000).toInt()));
        }
      }
      return null;
    });
    c.addJavaScriptHandler(handlerName: 'onPlay', callback: (_) {
      onStateChanged?.call(true);
      return null;
    });
    c.addJavaScriptHandler(handlerName: 'onPause', callback: (_) {
      onStateChanged?.call(false);
      return null;
    });
    c.addJavaScriptHandler(handlerName: 'onMuted', callback: (args) {
      final m = (args.isNotEmpty && args.first == true);
      muted = m;
      onMutedChanged?.call(m);
      return null;
    });
  }

  Future<void> injectListeners() async {
    final c = controller;
    if (c == null) return;
    await c.evaluateJavascript(source: """
      (function() {
        try {
          Object.defineProperty(document, 'hidden', { get: function() { return false; } });
          Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; } });
          document.addEventListener('visibilitychange', function(e){ e.stopImmediatePropagation(); }, true);
        } catch(e) {}
        if (window.__flutterPoll) return;
        window.__flutterPoll = setInterval(function() {
          var videos = Array.from(document.querySelectorAll('video'));
          var v = videos.sort(function(a,b){return (b.videoWidth*b.videoHeight)-(a.videoWidth*a.videoHeight);})[0];
          if (!v) return;
          if (v.__flutterBound) return;
          v.__flutterBound = true;
          clearInterval(window.__flutterPoll);
          window.__flutterPoll = null;
          v.addEventListener('ended', function(){ window.flutter_inappwebview.callHandler('onEnded'); });
          v.addEventListener('timeupdate', function(){
            if (isFinite(v.currentTime) && isFinite(v.duration) && v.duration > 0) {
              window.flutter_inappwebview.callHandler('onTimeUpdate', {currentTime: v.currentTime, duration: v.duration});
            }
          });
          v.addEventListener('play', function(){ window.flutter_inappwebview.callHandler('onPlay'); });
          v.addEventListener('pause', function(){ window.flutter_inappwebview.callHandler('onPause'); });
          try { v.muted = true; v.play().then(function(){ v.muted = false; }).catch(function(){}); } catch(e){}
        }, 500);
      })();
    """);
  }
}
