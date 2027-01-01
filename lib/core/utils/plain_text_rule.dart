/// Allow-list for free text typed by the officer: remarks, help desk queries
/// and comments, prior experience (VAPT: special characters were accepted).
/// Same rule as `PlainTextRule` in aide-service, which is the real check;
/// here it only tells the officer before the text is sent.
library;

final RegExp _refused = RegExp(
  '[^'
  r'''\p{L}\p{M}\p{N}\p{Zs}\p{So}\r\n\t.,;:'"()\-_\/&@#%+?!'''
  '\u0964\u0965\u20B9\u2018\u2019\u201C\u201D\u2013\u2014\u2026\u2022'
  '\u200C\u200D\uFE0F'
  r'\u{1F3FB}-\u{1F3FF}'
  ']',
  unicode: true,
);

/// Error text for [text], or null when every character is allowed.
String? plainTextError(String text, String label) {
  final refused = _refused.allMatches(text).map((m) => m[0]!).toSet().take(5);
  if (refused.isEmpty) return null;
  return '$label can contain letters, numbers and common punctuation only. '
      'Please remove: ${refused.join(' ')}';
}
