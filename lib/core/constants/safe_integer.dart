/// Largest integer that can be represented exactly by JavaScript numbers.
///
/// Keep Dart Web values at or below this bound when they cross JSON/JS
/// boundaries so integer precision is not silently lost.
const int maxSafeJavaScriptInteger = 9007199254740991;
