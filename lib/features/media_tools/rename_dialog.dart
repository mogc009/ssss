import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/engine/engine.dart';
import '../../core/theme/vk_tokens.dart';
import '../downloads/downloads_provider.dart';

/// Asks for a new name (without the extension, which is kept). Returns null when cancelled or unchanged.
Future<String?> showRenameDialog(BuildContext context, {required String current}) {
  final c = TextEditingController(text: current);
  c.selection = TextSelection(baseOffset: 0, extentOffset: current.length);
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final vk = ctx.vk;
      return AlertDialog(
        backgroundColor: vk.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Rd.dialog)),
        title: const Text('إعادة تسمية'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 120,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\\/:*?"<>|\n\r]'))],
          decoration: const InputDecoration(hintText: 'الاسم الجديد', counterText: ''),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('حفظ')),
        ],
      );
    },
  ).then((v) => (v == null || v.isEmpty || v == current) ? null : v);
}

/// Renames the file on disk and in the list. The list updates by itself when the engine reports the new row.
Future<bool> renameDownload(BuildContext context, WidgetRef ref, DownloadItem item) async {
  if (item.path == null) return false;
  final name = await showRenameDialog(context, current: item.title);
  if (name == null) return false;
  try {
    await const MethodChannel('vidora/engine').invokeMethod('renameFile', {'id': item.id, 'uri': item.path, 'name': name});
    await ref.read(downloadsProvider.notifier).refresh();
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتغير الاسم')));
    return true;
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    return false;
  }
}
