// No silent failures: every error lands here, is shown once as a toast and
// kept in a log the user can open (Kitaplık → Ayarlar → Hata günlüğü) and copy.
import 'package:flutter/material.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

class LoggedError {
  LoggedError(this.when, this.where, this.message, this.stack);
  final DateTime when;
  final String where;
  final String message;
  final String stack;

  @override
  String toString() {
    final t = '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}:${when.second.toString().padLeft(2, '0')}';
    return '[$t] $where: $message${stack.isEmpty ? '' : '\n$stack'}';
  }
}

class ErrorLog extends ChangeNotifier {
  ErrorLog._();
  static final ErrorLog instance = ErrorLog._();

  final List<LoggedError> items = [];
  String _lastToast = '';
  DateTime _lastToastAt = DateTime(2000);

  /// Records [error]; [quiet] skips the toast (background polling).
  void report(Object error, {StackTrace? stack, String where = 'uygulama', bool quiet = false}) {
    final msg = error.toString().replaceFirst('Exception: ', '');
    final st = stack == null ? '' : stack.toString().split('\n').take(6).join('\n');
    items.insert(0, LoggedError(DateTime.now(), where, msg, st));
    if (items.length > 200) items.removeRange(200, items.length);
    debugPrint('aniclitr hata [$where]: $msg\n$st');
    notifyListeners();
    if (quiet) return;
    // the same message twice within a few seconds is shown once
    final now = DateTime.now();
    if (msg == _lastToast && now.difference(_lastToastAt).inSeconds < 8) return;
    _lastToast = msg;
    _lastToastAt = now;
    final m = messengerKey.currentState;
    if (m == null) return;
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('$where: $msg', maxLines: 4, overflow: TextOverflow.ellipsis),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 104),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        duration: const Duration(seconds: 5),
      ));
  }

  String dump() => items.map((e) => e.toString()).join('\n\n');

  void clear() {
    items.clear();
    notifyListeners();
  }
}

/// Runs [f]; any error is reported (never swallowed) and null returned.
Future<T?> guard<T>(String where, Future<T> Function() f, {bool quiet = false}) async {
  try {
    return await f();
  } catch (e, st) {
    ErrorLog.instance.report(e, stack: st, where: where, quiet: quiet);
    return null;
  }
}
