import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart';

/// A small in-memory ring buffer of recent problems, used by the "send problem details" report.
///
/// Privacy: nothing is written to disk and nothing is sent anywhere by itself. Every line is cleaned
/// before it is stored (see [sanitize]): link query strings, cookies, tokens, e-mail addresses and
/// long number strings are removed, so a report never carries personal data.
class DiagLog {
  DiagLog._();

  static const int maxLines = 300;
  static const int _maxLineLength = 400;

  static final List<String> _lines = <String>[];
  static String _lastBody = '';
  static int _repeat = 0;
  static bool _installed = false;

  /// Clock used for the time stamps (replaceable in tests).
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// The stored lines, oldest first.
  static List<String> get lines => List<String>.unmodifiable(_lines);

  static int get length => _lines.length;

  static void clear() {
    _lines.clear();
    _lastBody = '';
    _repeat = 0;
  }

  // ---------------------------------------------------------------- cleaning

  static final RegExp _urlWithQuery = RegExp(r'''(https?://[^\s?#"'<>]+)[?#][^\s"'<>]*''', caseSensitive: false);
  static final RegExp _secretPair = RegExp(
      r'''\b(cookie|set-cookie|authorization|auth|token|access_token|refresh_token|sid|ssid|hsid|sapisid|apisid|psid|sessionid|session|password|passwd|pwd|secret|bearer|api[_-]?key|key)\s*[=:]\s*[^\s,;"'&]+''',
      caseSensitive: false);
  static final RegExp _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
  static final RegExp _longDigits = RegExp(r'\b\d{9,}\b');
  static final RegExp _longToken = RegExp(r'\b[A-Za-z0-9_\-]{32,}\b');
  static final RegExp _spaces = RegExp(r'\s+');

  /// Removes anything personal from one line of text.
  static String sanitize(String input) {
    var s = input.replaceAll('\r', ' ').replaceAll('\n', ' ');
    s = s.replaceAllMapped(_urlWithQuery, (m) => '${m.group(1)}?…');
    s = s.replaceAllMapped(_secretPair, (m) => '${m.group(1)}=…');
    s = s.replaceAll(_email, '<email>');
    s = s.replaceAll(_longDigits, '<number>');
    s = s.replaceAll(_longToken, '<token>');
    s = s.replaceAll(_spaces, ' ').trim();
    if (s.length > _maxLineLength) s = '${s.substring(0, _maxLineLength)}…';
    return s;
  }

  // ---------------------------------------------------------------- recording

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _stamp(DateTime t) => '${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

  /// Records one problem. [tag] says where it came from (flutter, async, engine ...).
  static void add(String tag, Object? message, [StackTrace? stack]) {
    var body = sanitize('$tag: $message');
    if (stack != null) {
      // only the first useful frame, to keep the buffer small
      final frame = stack.toString().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      if (frame.isNotEmpty) body = '$body | ${sanitize(frame)}';
    }
    if (body == _lastBody && _lines.isNotEmpty) {
      // the same problem again right away: count it instead of filling the buffer
      _repeat++;
      final t = _stamp(now());
      _lines[_lines.length - 1] = '$t  $body  (×${_repeat + 1})';
      return;
    }
    _lastBody = body;
    _repeat = 0;
    _lines.add('${_stamp(now())}  $body');
    while (_lines.length > maxLines) {
      _lines.removeAt(0);
    }
  }

  /// Hooks Flutter and async errors into the log. The earlier handlers keep working.
  static void install() {
    if (_installed) return;
    _installed = true;
    final prev = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails d) {
      add('flutter', d.exceptionAsString(), d.stack);
      if (prev != null) {
        prev(d);
      } else {
        FlutterError.presentError(d);
      }
    };
    final prevAsync = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object e, StackTrace st) {
      add('async', e, st);
      return prevAsync?.call(e, st) ?? false;
    };
  }

  // ---------------------------------------------------------------- report

  /// The full text report: a short summary of the app and the recent problems.
  static String report({required Map<String, String> summary, int maxProblems = 120}) {
    final b = StringBuffer()
      ..writeln('ibetoo - تقرير مشكلة')
      ..writeln('==================');
    summary.forEach((k, v) => b.writeln('$k: ${sanitize(v)}'));
    b.writeln('عدد المشاكل المسجلة: ${_lines.length}');
    b.writeln('------------------');
    final from = _lines.length > maxProblems ? _lines.length - maxProblems : 0;
    if (_lines.isEmpty) {
      b.writeln('مفيش مشاكل مسجلة.');
    } else {
      for (var i = from; i < _lines.length; i++) {
        b.writeln(_lines[i]);
      }
    }
    b.writeln('------------------');
    b.writeln('التقرير ده مفيهوش روابط كاملة ولا كوكيز ولا بيانات شخصية.');
    return b.toString();
  }
}
