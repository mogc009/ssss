import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/engine/engine.dart';
import '../../core/icons/vk_icons.dart';
import '../../core/theme/vk_tokens.dart';
import '../../core/widgets/components.dart';
import 'blob_script.dart';
import 'file_detect.dart';

/// The compact "تحميل ملف" sheet. Returns the file name to save under, or null when cancelled.
Future<String?> showFileDownloadSheet(BuildContext context, WebDownload d) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _FileSheet(d: d),
  );
}

class _FileSheet extends StatefulWidget {
  final WebDownload d;
  const _FileSheet({required this.d});
  @override
  State<_FileSheet> createState() => _FileSheetState();
}

class _FileSheetState extends State<_FileSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.d.suggestedName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go() {
    final n = sanitizeFileName(_name.text.trim());
    Navigator.pop(context, n.isEmpty ? widget.d.suggestedName : n);
  }

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final d = widget.d;
    final kind = kindOf(_name.text, d.mimeType);
    final size = formatFileSize(d.contentLength);
    final meta = [kindLabel(kind), if (size.isNotEmpty) size, if (d.host.isNotEmpty) d.host].join(' · ');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(color: vk.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(Rd.sheet))),
        padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.lg),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: vk.separator, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: Sp.md),
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: vk.primaryTint, borderRadius: BorderRadius.circular(Rd.lg)),
                child: Center(child: Ico(kindIcon(kind), size: 20, color: vk.accent)),
              ),
              const SizedBox(width: Sp.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('تحميل ملف', style: context.tt.titleMedium),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall?.copyWith(color: vk.textSecondary)),
                ]),
              ),
            ]),
            const SizedBox(height: Sp.md),
            TextField(
              controller: _name,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _go(),
              style: context.tt.bodyMedium,
              decoration: InputDecoration(
                isDense: true,
                labelText: 'اسم الملف',
                filled: true,
                fillColor: vk.surfaceAlt,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Rd.lg), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: Sp.md),
            Row(children: [
              Expanded(child: VkButton(label: 'إلغاء', mode: VkButtonMode.secondary, height: 44, onPressed: () => Navigator.pop(context))),
              const SizedBox(width: Sp.sm),
              Expanded(flex: 2, child: VkButton(label: 'تحميل', icon: VI.download_rounded, height: 44, onPressed: _go)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Receives the pieces of a blob from the page, in order, and hands them to the engine one by one.
class BlobReceiver {
  BlobReceiver({required this.onDone, required this.onError});
  final void Function(String name) onDone;
  final void Function(String message) onError;
  Future<void> _chain = Future<void>.value();
  bool _failed = false;

  void handle(String raw) {
    final m = BlobMessage.tryParse(raw);
    if (m == null) return;
    if (m.type == 'err') {
      _failed = true;
      onError(m.msg.isEmpty ? 'تعذر قراءة الملف من الصفحة' : m.msg);
      return;
    }
    _chain = _chain.then((_) async {
      if (_failed) return;
      try {
        await Engine.saveBytes(name: m.name, mime: m.mime, base64: m.b64, append: m.index > 0, done: m.last);
        if (m.last) onDone(m.name);
      } catch (e) {
        _failed = true;
        onError(rawError(e).split('<-').first);
      }
    });
  }

  /// A new transfer starts clean.
  void reset() => _failed = false;
}

/// Sends a "data:" file straight to the engine in pieces.
Future<void> saveDataUrl(WebDownload d, String name) async {
  final p = parseDataUrl(d.url);
  if (p == null) throw 'رابط الملف غير صالح';
  final parts = chunkBase64(p.b64);
  for (var i = 0; i < parts.length; i++) {
    await Engine.saveBytes(name: name, mime: p.mime, base64: parts[i], append: i > 0, done: i == parts.length - 1);
  }
}

/// Starts a normal http(s) file download in the engine.
Future<void> startFileDownload(WebDownload d, String name) {
  return Engine.fileDownload(url: d.url, filename: name, userAgent: d.userAgent, referer: d.referer, mime: d.mimeType);
}
