/// Decides which error texts may be shown to a Liaison Officer. Anything that
/// looks technical is replaced, so screens never expose how the app or the
/// server works.
library;

const String genericErrorMessage = 'Something went wrong. Please try again.';
const String unreachableMessage =
    'Could not connect. Check your internet connection and try again.';
const String slowServerMessage =
    'This is taking longer than usual. Please try again.';
const String serverUnavailableMessage =
    'The service is temporarily unavailable. Please try again in a minute.';

/// Class names, stack traces, SQL, addresses, codes and library text.
final RegExp _technical = RegExp(
  r'[A-Za-z]Exception\b|\bException:|\b[A-Z]\w*Error\b|^error-\d+$'
  r'|\b(java|javax|org|com|dart|package)[.:]\w+[./]\w+'
  r'|https?://|\b\d{1,3}(\.\d{1,3}){3}\b|\blocalhost\b'
  r'|RequestOptions|XMLHttpRequest|SocketConnection|handshake|errno'
  r'|failed host lookup|connection refused|connection reset|OS Error'
  r'|is not a subtype of|Instance of |\bnull\b|stack ?trace'
  r'|\bSQL\b|jdbc|could not execute|violates|duplicate key|deserialize'
  r'|full authentication is required|status code|internal server error'
  r'|[{}<>]|\d:\d\d:\d\d\.\d',
  caseSensitive: false,
);

/// True when [message] is a short, plain sentence meant for people.
bool isUserReadable(String message) {
  final m = message.trim();
  return m.isNotEmpty && m.length <= 300 && !_technical.hasMatch(m);
}
