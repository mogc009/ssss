import '../../core/icons/vk_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';

const _native = MethodChannel('vidora/engine');

/// Shows where the app's space goes and removes whatever can be recreated.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});
  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  Map<String, int>? _usage;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await _native.invokeMapMethod<String, int>('storageUsage');
      if (mounted) setState(() => _usage = m ?? <String, int>{});
    } catch (_) {
      if (mounted) setState(() => _usage = <String, int>{});
    }
  }

  Future<void> _clean() async {
    setState(() => _busy = true);
    final before = _sum(const ['cache', 'updates', 'orphan']);
    try {
      PaintingBinding.instance.imageCache.clear();
      await _native.invokeMethod('cleanStorage');
      await _load();
      final freed = before - _sum(const ['cache', 'updates', 'orphan']);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(freed > 0 ? 'وفّرنا ${fmtBytes(freed)} ✅' : 'المساحة نضيفة بالفعل ✅')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(rawError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _sum(List<String> keys) => keys.fold<int>(0, (s, k) => s + (_usage?[k] ?? 0));

  Widget _row(String key, String title, String subtitle, VIcon icon) => VkCell(
        leading: Ico(icon, color: context.vk.accent),
        title: title,
        subtitle: subtitle,
        trailing: Text(
          switch (_usage?[key]) {
            null || < 0 => 'غير متاح',
            0 => '0 B',
            final bytes => fmtBytes(bytes),
          },
          textDirection: TextDirection.ltr,
          style: context.tt.labelLarge,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(children: [
        PanelHeader(
          title: 'مساحة التطبيق',
          leading: IconButton(icon: const Ico(VI.arrow_back_rounded), onPressed: () => Navigator.pop(context)),
        ),
        Expanded(
          child: _usage == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xl), children: [
                  VkGroup(header: 'تثبيت التطبيق', children: [
                    _row('apk', 'ملفات APK المثبّتة', 'حجم حزمة التطبيق على الجهاز', VI.downloading_rounded),
                    _row('appBytes', 'حجم التطبيق حسب أندرويد', 'بيشمل حزم التطبيق والمكتبات المدمجة وملفات التثبيت', VI.memory_rounded),
                    _row('dataBytes', 'بيانات التطبيق', 'يشمل الملفات المؤقتة وبيانات التشغيل', VI.cached_rounded),
                    _row('native', 'المكتبات الأصلية', 'جزء من حجم التطبيق، مش مساحة إضافية', VI.memory_rounded),
                    _row('freeBytes', 'المساحة الفاضية للجهاز', 'على مساحة تخزين التطبيق', VI.cleaning_services_rounded),
                  ]),
                  VkGroup(header: 'تقدر تنضفها', children: [
                    _row('cache', 'الملفات المؤقتة', 'صور مصغرة وبيانات تصفح مؤقتة', VI.cached_rounded),
                    _row('updates', 'ملفات التحديث', 'نسخ APK اتنزلت للتحديث', VI.system_update_rounded),
                    _row('orphan', 'بقايا تحميلات', 'ملفات من تحميلات اتلغت', VI.delete_sweep_rounded),
                  ]),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.lg),
                    child: VkButton(
                      label: _busy ? 'بننضف…' : 'نظّف دلوقتي',
                      icon: VI.cleaning_services_rounded,
                      onPressed: _busy ? null : _clean,
                    ),
                  ),
                  VkGroup(header: 'أساسية (مش هتتمسح)', children: [
                    _row('engine', 'ملفات تشغيل المحرك', 'جزء من بيانات التطبيق. ممكن تزيد بعد أول تشغيل للمحرك', VI.memory_rounded),
                    _row('partial', 'تحميلات غير مكتملة', 'محفوظة عشان تكمّل من مكانك', VI.downloading_rounded),
                    _row('vault', 'الخزنة الخاصة', 'ملفاتك المشفرة', VI.shield_outlined),
                  ]),
                ]),
        ),
      ]),
    );
  }
}
