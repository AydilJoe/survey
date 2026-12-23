/// What a crash report may say. An error's own message can quote what the
/// person typed (a FormatException prints the text it could not read), so the
/// message is never sent. It is only looked at here, on the phone, to pick one
/// of a fixed list of reasons. The rest is the error's type and stack lines
/// that hold code names.
///
/// Keep [kCrashReasons] and [kCrashScreens] in step with the server's list,
/// api/_lib/intake/crash-shape.js, which drops anything else.
library;

const kCrashReasons = {
  'null_check',
  'wrong_type',
  'no_method',
  'index_range',
  'no_element',
  'too_many_elements',
  'late_not_set',
  'late_already_set',
  'bad_state',
  'bad_format',
  'timeout',
  'file',
  'network',
  'plugin_missing',
  'platform',
  'out_of_memory',
  'stack_overflow',
  'after_dispose',
  'layout_overflow',
  'concurrent_change',
  'unsupported',
  'assertion',
  'other',
};

const kCrashScreens = {
  'home',
  'monthly',
  'debts',
  'savings',
  'search',
  'kira_hub',
  'settings',
  'all_entries',
  'reports',
  'tax',
  'wallets',
  'lock',
  'setup',
  'unknown',
};

/// At most this many stack lines go in one report.
const int kCrashFrames = 20;

final _typeRe = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]{0,60}$');

/// The error's class name, without type arguments: "TypeError".
String crashType(Object error) {
  final name = '${error.runtimeType}'.split('<').first;
  return _typeRe.hasMatch(name) ? name : 'Error';
}

/// One of [kCrashReasons].
String crashReason(Object error) {
  final type = crashType(error);
  String said() {
    try {
      return '$error';
    } catch (_) {
      return '';
    }
  }

  if (error is TypeError) {
    return said().contains('Null check operator') ? 'null_check' : 'wrong_type';
  }
  if (error is NoSuchMethodError) return 'no_method';
  if (error is RangeError) return 'index_range';
  if (error is ConcurrentModificationError) return 'concurrent_change';
  if (error is OutOfMemoryError) return 'out_of_memory';
  if (error is StackOverflowError) return 'stack_overflow';
  if (error is UnsupportedError) return 'unsupported';
  if (error is FormatException) return 'bad_format';
  if (type.contains('LateError') || type == 'LateInitializationError') {
    return said().contains('already') ? 'late_already_set' : 'late_not_set';
  }
  if (error is StateError) {
    final m = error.message;
    if (m == 'No element') return 'no_element';
    if (m == 'Too many elements') return 'too_many_elements';
    return 'bad_state';
  }
  if (type == 'FlutterError') {
    final m = said();
    if (m.contains('overflowed by')) return 'layout_overflow';
    if (m.contains('dispose')) return 'after_dispose';
    return 'assertion';
  }
  if (error is AssertionError) return 'assertion';
  return switch (type) {
    'TimeoutException' => 'timeout',
    'FileSystemException' ||
    'PathNotFoundException' ||
    'PathAccessException' ||
    'PathExistsException' => 'file',
    'SocketException' ||
    'HttpException' ||
    'HandshakeException' ||
    'TlsException' ||
    'ClientException' ||
    '_ClientSocketException' => 'network',
    'MissingPluginException' => 'plugin_missing',
    'PlatformException' => 'platform',
    _ => 'other',
  };
}

final _lineRe = RegExp(
  r'^#\d+\s+(.+?) \(((?:package:[a-z0-9_]+/[A-Za-z0-9_\-/.]{1,120}|dart:[a-z0-9_\-/.]{1,60})(?::\d{1,6}){0,2})\)$',
);
final _symbolRe = RegExp(r'^[A-Za-z0-9_$.<>=\[\]+\-*/~%&|^ ]{1,120}$');

/// "HomeScreen.build (package:duitful/home/home_screen.dart:120:7)" for each
/// stack line that is code; every other line is left out.
List<String> crashFrames(StackTrace? stack) {
  if (stack == null) return const [];
  final out = <String>[];
  for (final line in '$stack'.split('\n')) {
    final m = _lineRe.firstMatch(line.trim());
    if (m == null || !_symbolRe.hasMatch(m[1]!)) continue;
    out.add('${m[1]} (${m[2]})');
    if (out.length == kCrashFrames) break;
  }
  return out;
}
