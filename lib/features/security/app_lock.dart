import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App lock: a PIN (4-6 digits, salted and hashed, never stored as typed), optional fingerprint / face,
/// a wait that grows after wrong attempts, and "hide from screenshots and recent apps".
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock._();
  static final AppLock instance = AppLock._();
  static const _ch = MethodChannel('ibetoo/security');

  /// Lock timeouts offered in settings, in seconds (0 = every time the app goes to the background).
  static const timeouts = <int, String>{0: 'فورًا', 60: 'بعد دقيقة', 300: 'بعد 5 دقايق'};

  bool _inited = false;
  bool enabled = false;
  bool biometric = false;
  bool secureScreen = false;
  int timeoutSec = 60;
  int pinLength = 4;
  bool locked = false;

  String _hash = '';
  String _salt = '';
  int _fails = 0;
  int _blockedUntil = 0;
  DateTime? _leftAt;
  bool? _bioAvailable;
  bool _bioBusy = false;

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    final p = await SharedPreferences.getInstance();
    _hash = p.getString('lock_hash') ?? '';
    _salt = p.getString('lock_salt') ?? '';
    enabled = _hash.isNotEmpty && _salt.isNotEmpty && (p.getBool('lock_enabled') ?? false);
    biometric = p.getBool('lock_bio') ?? false;
    timeoutSec = p.getInt('lock_timeout') ?? 60;
    pinLength = (p.getInt('lock_len') ?? 4).clamp(4, 6);
    secureScreen = p.getBool('secure_screen') ?? false;
    _fails = p.getInt('lock_fails') ?? 0;
    _blockedUntil = p.getInt('lock_block') ?? 0;
    locked = enabled; // a fresh start always asks
    WidgetsBinding.instance.addObserver(this);
  }

  // ---- lifecycle: lock after the app has been away long enough
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!enabled) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && !locked && DateTime.now().difference(left).inSeconds >= timeoutSec) {
        locked = true;
        notifyListeners();
      }
    }
  }

  /// While the lock screen is up, "back" sends the app to the background instead of reaching the pages below.
  @override
  Future<bool> didPopRoute() async {
    if (!locked) return false;
    unawaited(moveToBack());
    return true;
  }

  Future<void> moveToBack() async {
    try {
      await _ch.invokeMethod<void>('moveToBack');
    } catch (_) {
      await SystemNavigator.pop();
    }
  }

  // ---- PIN
  static String _digest(String pin, String salt) {
    final saltBytes = utf8.encode(salt);
    var h = sha256.convert(utf8.encode('$salt:$pin')).bytes;
    for (var i = 0; i < 12000; i++) {
      h = sha256.convert([...h, ...saltBytes]).bytes;
    }
    return base64Url.encode(h);
  }

  Duration get blockedFor {
    final ms = _blockedUntil - DateTime.now().millisecondsSinceEpoch;
    return ms > 0 ? Duration(milliseconds: ms) : Duration.zero;
  }

  bool get isBlocked => blockedFor > Duration.zero;

  static String waitText(Duration d) {
    final s = d.inSeconds + 1;
    if (s < 60) return '$s ثانية';
    return '${(s / 60).ceil()} دقيقة';
  }

  /// Checks a PIN. Returns null when it is right, otherwise a message for the person.
  /// Wrong attempts are counted here, so every place that asks for the PIN shares the same wait.
  Future<String?> check(String pin) async {
    final wait = blockedFor;
    if (wait > Duration.zero) return 'استنى ${waitText(wait)} وجرّب تاني';
    final ok = _digest(pin, _salt) == _hash;
    final p = await SharedPreferences.getInstance();
    if (ok) {
      _fails = 0;
      _blockedUntil = 0;
      await p.setInt('lock_fails', 0);
      await p.setInt('lock_block', 0);
      return null;
    }
    _fails++;
    if (_fails >= 5) {
      const steps = <int>[30, 60, 300, 900];
      final secs = steps[min(_fails - 5, steps.length - 1)];
      _blockedUntil = DateTime.now().millisecondsSinceEpoch + secs * 1000;
    }
    await p.setInt('lock_fails', _fails);
    await p.setInt('lock_block', _blockedUntil);
    if (_fails >= 5) return 'الرقم غلط. استنى ${waitText(blockedFor)}';
    return 'الرقم غلط · فاضل ${5 - _fails} محاولات قبل الإيقاف المؤقت';
  }

  void unlock() {
    if (!locked) return;
    locked = false;
    notifyListeners();
  }

  Future<void> setPin(String pin, {bool? useBiometric}) async {
    final r = Random.secure();
    _salt = base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
    _hash = _digest(pin, _salt);
    pinLength = pin.length.clamp(4, 6);
    enabled = true;
    locked = false;
    _fails = 0;
    _blockedUntil = 0;
    if (useBiometric != null) biometric = useBiometric;
    final p = await SharedPreferences.getInstance();
    await p.setString('lock_hash', _hash);
    await p.setString('lock_salt', _salt);
    await p.setInt('lock_len', pinLength);
    await p.setBool('lock_enabled', true);
    await p.setBool('lock_bio', biometric);
    await p.setInt('lock_fails', 0);
    await p.setInt('lock_block', 0);
    notifyListeners();
  }

  Future<void> disable() async {
    enabled = false;
    biometric = false;
    locked = false;
    _hash = '';
    _salt = '';
    _fails = 0;
    _blockedUntil = 0;
    final p = await SharedPreferences.getInstance();
    await p.remove('lock_hash');
    await p.remove('lock_salt');
    await p.setBool('lock_enabled', false);
    await p.setBool('lock_bio', false);
    await p.setInt('lock_fails', 0);
    await p.setInt('lock_block', 0);
    notifyListeners();
  }

  Future<void> setTimeout(int seconds) async {
    timeoutSec = seconds;
    (await SharedPreferences.getInstance()).setInt('lock_timeout', seconds);
    notifyListeners();
  }

  Future<void> setBiometric(bool v) async {
    biometric = v;
    (await SharedPreferences.getInstance()).setBool('lock_bio', v);
    notifyListeners();
  }

  Future<void> setSecureScreen(bool v) async {
    secureScreen = v;
    (await SharedPreferences.getInstance()).setBool('secure_screen', v);
    try {
      await _ch.invokeMethod<void>('setSecure', {'on': v});
    } catch (_) {}
    notifyListeners();
  }

  // ---- fingerprint / face
  Future<bool> biometricAvailable() async {
    if (_bioAvailable != null) return _bioAvailable!;
    try {
      _bioAvailable = (await _ch.invokeMethod<bool>('biometricAvailable')) ?? false;
    } catch (_) {
      _bioAvailable = false;
    }
    return _bioAvailable!;
  }

  /// Shows the system prompt. Unlocks the app when it succeeds.
  Future<bool> unlockWithBiometric() async {
    if (!enabled || !biometric || _bioBusy || isBlocked) return false;
    _bioBusy = true;
    try {
      final ok = (await _ch.invokeMethod<bool>('biometricAuth', {
            'title': 'فتح ibetoo',
            'subtitle': 'استخدم بصمتك أو وجهك',
            'cancel': 'استخدم الرقم السري',
          })) ??
          false;
      if (ok) unlock();
      return ok;
    } catch (_) {
      return false;
    } finally {
      _bioBusy = false;
    }
  }
}
