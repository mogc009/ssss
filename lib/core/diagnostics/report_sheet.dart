import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/media_tools/share_sheet.dart';
import '../icons/vk_icons.dart';
import '../theme/vk_tokens.dart';
import '../widgets/components.dart';
import 'logger.dart';

/// App and phone details that are safe to share.
Map<String, String> reportSummary() {
  const code = String.fromEnvironment('RELEASE_CODE');
  const repo = String.fromEnvironment('RELEASE_REPO');
  return <String, String>{
    'الإصدار': code.isEmpty ? 'تجريبي' : code,
    if (repo.isNotEmpty) 'المصدر': repo,
    'النظام': Platform.operatingSystemVersion,
    'اللغة': Platform.localeName,
    'الوقت': DateTime.now().toIso8601String(),
  };
}

/// "أرسل تفاصيل المشكلة": shows what will be sent, and lets the person copy or share it.
Future<void> showReportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ReportSheet(),
  );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet();
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  late final Map<String, String> _summary = reportSummary();

  String get _text => DiagLog.report(summary: _summary);

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    _toast('اتنسخ التقرير');
  }

  Future<void> _share() async {
    try {
      final f = File('${Directory.systemTemp.path}/ibetoo-report.txt');
      await f.writeAsString(_text, flush: true);
      if (!mounted) return;
      await showShareSheet(context, paths: [f.path], title: 'تقرير ibetoo');
    } catch (_) {
      _toast('معرفتش أجهّز ملف التقرير. جرّب «نسخ».');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final lines = DiagLog.lines;
    final recent = lines.length > 12 ? lines.sublist(lines.length - 12) : lines;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
      padding: EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg + MediaQuery.of(context).viewPadding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.borderStrong, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: Sp.lg),
        Text('أرسل تفاصيل المشكلة', style: context.tt.titleMedium),
        const SizedBox(height: Sp.xs),
        Text('ده كل اللي هيتبعت: إصدار التطبيق ونظام الجهاز وآخر الأخطاء. من غير روابط كاملة ولا كوكيز ولا بيانات شخصية.',
            style: context.tt.bodySmall?.copyWith(color: vk.textSecondary, height: 1.6)),
        const SizedBox(height: Sp.md),
        Flexible(
          child: ListView(shrinkWrap: true, children: [
            Container(
              padding: const EdgeInsets.all(Sp.md),
              decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in _summary.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('${e.key}: ${DiagLog.sanitize(e.value)}', style: context.tt.bodySmall),
                  ),
              ]),
            ),
            const SizedBox(height: Sp.md),
            Text('آخر الأخطاء (${lines.length})', style: context.tt.titleSmall),
            const SizedBox(height: Sp.sm),
            if (recent.isEmpty)
              Container(
                padding: const EdgeInsets.all(Sp.md),
                decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
                child: Row(children: [
                  Ico(VI.check_rounded, color: vk.success, size: 20),
                  const SizedBox(width: Sp.sm),
                  Expanded(child: Text('مفيش أخطاء مسجلة لحد دلوقتي.', style: context.tt.bodySmall)),
                ]),
              )
            else
              Container(
                padding: const EdgeInsets.all(Sp.md),
                decoration: BoxDecoration(color: vk.surfaceAlt, borderRadius: BorderRadius.circular(Rd.lg)),
                child: SelectableText(
                  recent.join('\n'),
                  textDirection: TextDirection.ltr,
                  style: context.tt.bodySmall?.copyWith(fontSize: 11, height: 1.5, fontFamily: 'monospace'),
                ),
              ),
          ]),
        ),
        const SizedBox(height: Sp.lg),
        Row(children: [
          Expanded(child: VkButton(label: 'نسخ', icon: VI.copy_rounded, mode: VkButtonMode.outline, onPressed: _copy)),
          const SizedBox(width: Sp.sm),
          Expanded(child: VkButton(label: 'مشاركة', icon: VI.share_rounded, onPressed: _share)),
        ]),
        if (lines.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () {
                DiagLog.clear();
                setState(() {});
              },
              child: const Text('مسح السجل'),
            ),
          ),
      ]),
    );
  }
}
