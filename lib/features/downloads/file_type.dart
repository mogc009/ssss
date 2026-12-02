import 'package:flutter/material.dart';
import '../../core/engine/file_names.dart';
import '../../core/theme/vk_tokens.dart';

/// Colour family of a file type: pdf red, archives amber, apk green, documents blue, and so on.
Color fileTypeColor(String name, Color fallback) {
  switch (FileNames.extOf(name)) {
    case 'pdf':
      return const Color(0xFFE5484D);
    case 'zip':
    case 'rar':
    case '7z':
    case 'tar':
    case 'gz':
    case 'iso':
      return const Color(0xFFF5A524);
    case 'apk':
    case 'apks':
    case 'xapk':
      return const Color(0xFF30A46C);
    case 'doc':
    case 'docx':
    case 'odt':
    case 'rtf':
      return const Color(0xFF3E63DD);
    case 'xls':
    case 'xlsx':
    case 'csv':
      return const Color(0xFF2FA37A);
    case 'ppt':
    case 'pptx':
      return const Color(0xFFF76B15);
    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'gif':
    case 'webp':
    case 'svg':
      return const Color(0xFF8E4EC6);
    case 'mp3':
    case 'm4a':
    case 'wav':
    case 'flac':
    case 'mp4':
    case 'mkv':
    case 'webm':
      return const Color(0xFF0091FF);
    default:
      return fallback;
  }
}

/// The picture of a downloaded file in the lists: its extension on a tinted tile (PDF, ZIP, APK...).
class FileBadge extends StatelessWidget {
  final String name;
  final double width, height;
  const FileBadge({super.key, required this.name, this.width = 84, this.height = 50});

  @override
  Widget build(BuildContext context) {
    final vk = context.vk;
    final color = fileTypeColor(name, vk.textSecondary);
    final ext = FileNames.extOf(name);
    final label = ext.isEmpty ? '···' : (ext.length > 4 ? ext.substring(0, 4) : ext).toUpperCase();
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withAlpha(36), borderRadius: BorderRadius.circular(Rd.lg)),
      child: Text(
        label,
        textDirection: TextDirection.ltr,
        style: TextStyle(color: color, fontSize: height < 56 ? 14 : 16, fontWeight: FontWeight.w800, letterSpacing: 0.5),
      ),
    );
  }
}
