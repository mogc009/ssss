import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/passwords.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import '../security/app_lock.dart';
import '../security/pin_sheet.dart';

/// Asks for the app lock (fingerprint, then the PIN) before a password is shown or copied.
/// Returns true at once when the app lock is off.
Future<bool> authorizeSecretAccess(BuildContext context) async {
  final lock = AppLock.instance;
  if (!lock.enabled) return true;
  if (lock.biometric && await lock.unlockWithBiometric()) return true;
  if (!context.mounted) return false;
  final pin = await showPinEntry(
    context,
    title: 'أدخل الرقم السري',
    subtitle: 'علشان تشوف كلمة السر أو تنسخها',
    validate: (p) => lock.check(p),
  );
  return pin != null;
}

/// The browser's saved logins: host and user name, with show / copy / delete.
class PasswordsScreen extends StatefulWidget {
  const PasswordsScreen({super.key});
  @override
  State<PasswordsScreen> createState() => _PasswordsScreenState();
}

class _PasswordsScreenState extends State<PasswordsScreen> {
  List<SavedLogin>? _items;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = List<SavedLogin>.of(await Passwords.list());
      l.sort((a, b) => a.host.compareTo(b.host));
      if (mounted) setState(() => _items = l);
    } catch (_) {
      if (mounted) setState(() => _items = <SavedLogin>[]);
    }
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _copy(String text, String done, {bool secret = false}) async {
    await Clipboard.setData(ClipboardData(text: text));
    _toast(done);
    if (secret) {
      // a copied password does not stay on the clipboard
      Timer(const Duration(seconds: 30), () async {
        final cur = await Clipboard.getData(Clipboard.kTextPlain);
        if (cur?.text == text) await Clipboard.setData(const ClipboardData(text: ''));
      });
    }
  }

  Future<void> _delete(String host, String user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف كلمة السر؟'),
        content: Text('هتتمسح كلمة السر المحفوظة لـ $host.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    await Passwords.delete(host: host, user: user);
    await _load();
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح كل كلمات المرور؟'),
        content: const Text('كل الحسابات المحفوظة في المتصفح هتتمسح ومش هترجع.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مسح الكل')),
        ],
      ),
    );
    if (ok != true) return;
    await Passwords.clear();
    await _load();
  }

  /// Reads the password of one saved login after the person proves it is them:
  /// the app lock when it is on, otherwise the phone's own fingerprint / screen lock.
  Future<String?> _secret(BuildContext ctx, SavedLogin e) async {
    try {
      final lock = AppLock.instance;
      if (lock.enabled) {
        if (!await authorizeSecretAccess(ctx)) return null;
        return _pick(await Passwords.find(e.host), e);
      }
      return _pick(await Passwords.find(e.host, requireAuth: true), e);
    } catch (_) {
      return null;
    }
  }

  String? _pick(List<SavedLogin> found, SavedLogin e) {
    for (final f in found) {
      if (f.host == e.host && f.user == e.user) return f.pass;
    }
    for (final f in found) {
      if (f.user == e.user) return f.pass;
    }
    return null;
  }

  Future<void> _open(SavedLogin e) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _DetailSheet(
        host: e.host,
        user: e.user,
        loadPass: () => _secret(ctx, e),
        onCopyUser: () => _copy(e.user, 'اتنسخ اسم المستخدم'),
        onCopyPass: (pass) => _copy(pass, 'اتنسخت كلمة السر', secret: true),
        onDelete: () {
          Navigator.pop(ctx);
          _delete(e.host, e.user);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final all = _items;
    final q = _query.trim().toLowerCase();
    final list = all == null ? <SavedLogin>[] : all.where((e) => q.isEmpty || e.host.toLowerCase().contains(q) || e.user.toLowerCase().contains(q)).toList();
    return Scaffold(
      backgroundColor: vk.bg,
      body: Column(children: [
        PanelHeader(
          title: 'كلمات المرور المحفوظة',
          leading: IconButton(icon: const Ico(VI.arrow_back_rounded, size: 20), onPressed: () => Navigator.pop(context)),
          trailing: (all?.isNotEmpty ?? false) ? IconButton(tooltip: 'مسح الكل', icon: const Ico(VI.delete_outline_rounded, size: 20), onPressed: _clearAll) : null,
        ),
        if (all == null)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (all.isEmpty)
          const Expanded(
            child: EmptyState(
              icon: VI.lock_rounded,
              title: 'مفيش كلمات مرور محفوظة',
              subtitle: 'لما تسجل دخول في أي موقع من المتصفح هنسألك لو عايز تحفظ كلمة السر.',
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.xs),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'ابحث بالموقع أو الاسم',
                prefixIcon: const Padding(padding: EdgeInsets.all(10), child: Ico(VI.search_rounded, size: 18)),
                prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 36),
                filled: true,
                fillColor: vk.surfaceAlt,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.pill), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final e = list[i];
                final user = e.user;
                return ListTile(
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: vk.primaryTint, shape: BoxShape.circle),
                    child: Center(child: Text(e.host.isEmpty ? '?' : e.host[0].toUpperCase(), style: TextStyle(color: vk.accent, fontWeight: FontWeight.w800))),
                  ),
                  title: Text(e.host, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                  subtitle: Text(user.isEmpty ? '(بدون اسم مستخدم)' : user, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                  trailing: Ico(VI.chevron_left_rounded, color: vk.textTertiary, size: 18),
                  onTap: () => _open(e),
                );
              },
            ),
          ),
        ],
      ]),
    );
  }
}

class _DetailSheet extends StatefulWidget {
  final String host, user;
  final VoidCallback onCopyUser, onDelete;
  final Future<String?> Function() loadPass;
  final void Function(String pass) onCopyPass;
  const _DetailSheet({required this.host, required this.user, required this.loadPass, required this.onCopyUser, required this.onCopyPass, required this.onDelete});
  @override
  State<_DetailSheet> createState() => _DetailSheetState();
}

class _DetailSheetState extends State<_DetailSheet> {
  String? _pass; // read only after the person proved it is them
  bool _shown = false;
  bool _busy = false;

  Future<String?> _ensure() async {
    if (_pass != null) return _pass;
    if (_busy) return null;
    setState(() => _busy = true);
    final p = await widget.loadPass();
    if (!mounted) return null;
    setState(() {
      _busy = false;
      _pass = p;
    });
    if (p == null) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر قراءة كلمة السر')));
    return p;
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final pass = _pass;
    return Container(
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: Sp.md),
          Text(widget.host, textDirection: TextDirection.ltr, style: context.tt.titleMedium),
          const SizedBox(height: Sp.md),
          _field(context, 'اسم المستخدم', widget.user.isEmpty ? '—' : widget.user, copy: widget.user.isEmpty ? null : widget.onCopyUser),
          const SizedBox(height: Sp.sm),
          _field(
            context,
            'كلمة السر',
            _shown && pass != null ? pass : '••••••••',
            action: TextButton(
              onPressed: () async {
                if (_shown) {
                  setState(() => _shown = false);
                } else if (await _ensure() != null && mounted) {
                  setState(() => _shown = true);
                }
              },
              child: Text(_shown ? 'إخفاء' : 'إظهار'),
            ),
            copy: () async {
              final p = await _ensure();
              if (p != null) widget.onCopyPass(p);
            },
          ),
          const SizedBox(height: Sp.md),
          VkButton(label: 'حذف', icon: VI.delete_outline_rounded, mode: VkButtonMode.outline, height: 44, onPressed: widget.onDelete),
        ]),
      ),
    );
  }

  Widget _field(BuildContext context, String label, String value, {Widget? action, VoidCallback? copy}) {
    final vk = context.vk;
    return Container(
      padding: const EdgeInsetsDirectional.only(start: Sp.md, end: Sp.xs, top: Sp.xs, bottom: Sp.xs),
      decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: context.tt.bodyLarge),
          ]),
        ),
        if (action != null) action,
        if (copy != null) IconButton(tooltip: 'نسخ', icon: const Ico(VI.copy_rounded, size: 18), onPressed: copy),
      ]),
    );
  }
}
