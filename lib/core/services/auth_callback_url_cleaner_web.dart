import 'dart:js_interop';

@JS('window')
external _BrowserWindow? get _browserWindow;

extension type _BrowserWindow._(JSObject _) implements JSObject {
  external _BrowserLocation? get location;
  external _BrowserHistory? get history;
}

extension type _BrowserLocation._(JSObject _) implements JSObject {
  external String get href;
}

extension type _BrowserHistory._(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, String unused, String url);
}

Uri? readCurrentBrowserUri() {
  try {
    final href = _browserWindow?.location?.href;
    if (href == null || href.isEmpty) return null;
    return Uri.tryParse(href);
  } on Object {
    return null;
  }
}

void replaceBrowserUrl(Uri uri) {
  try {
    final history = _browserWindow?.history;
    if (history == null) return;
    final path = uri.path.isEmpty
        ? '/'
        : (uri.path.startsWith('/') ? uri.path : '/${uri.path}');
    final relative = StringBuffer(path);
    if (uri.hasQuery && uri.query.isNotEmpty) {
      relative
        ..write('?')
        ..write(uri.query);
    }
    if (uri.hasFragment && uri.fragment.isNotEmpty) {
      relative
        ..write('#')
        ..write(uri.fragment);
    }
    history.replaceState(null, '', relative.toString());
  } on Object {
    // Restricted browser contexts (such as sandboxed iframes) may deny history
    // updates; fail silently without interrupting authentication.
  }
}
