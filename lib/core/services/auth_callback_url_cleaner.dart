import '../../features/auth/domain/auth_callback.dart';
import 'auth_callback_url_cleaner_stub.dart'
    if (dart.library.js_interop) 'auth_callback_url_cleaner_web.dart'
    as platform;

/// Reads and cleans sensitive authentication callback parameters from the
/// browser URL after callback processing completes.
///
/// Cleanup is idempotent per callback URI and preserves origin, route path,
/// unrelated query parameters, and Flutter hash routes (`/#/...`).
class AuthCallbackUrlCleaner {
  AuthCallbackUrlCleaner({
    Uri? Function()? readUri,
    void Function(Uri uri)? replaceUrl,
  }) : _readUri = readUri ?? platform.readCurrentBrowserUri,
       _replaceUrl = replaceUrl ?? platform.replaceBrowserUrl;

  final Uri? Function() _readUri;
  final void Function(Uri uri) _replaceUrl;
  final Set<String> _cleanedKeys = <String>{};

  static Uri? defaultReadCurrentUri() => platform.readCurrentBrowserUri();

  /// Returns the active browser URI on Web, or `null` on non-Web platforms.
  Uri? readCurrentUri() => _readUri();

  /// Scrubs sensitive auth callback parameters from [incoming] (or the current
  /// browser URI when omitted). Returns `true` only when a replacement ran.
  bool cleanIfNeeded([Uri? incoming]) {
    final target = incoming ?? _readUri();
    if (target == null) return false;
    final scrubbed = scrubAuthCallbackUri(target);
    if (scrubbed == null) return false;
    final dedupeKey = AuthCallbackClassifier.fingerprintFor(target);
    if (_cleanedKeys.contains(dedupeKey)) return false;
    _cleanedKeys.add(dedupeKey);
    if (_cleanedKeys.length > 16) {
      _cleanedKeys.remove(_cleanedKeys.first);
    }
    _replaceUrl(scrubbed);
    return true;
  }
}
