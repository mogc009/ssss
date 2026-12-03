import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/engine/engine.dart';

Future<void> showPlaybackMarkers(BuildContext context, {
  required String uri, required int position, required Future<void> Function(int) seek,
}) {
  return showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true,
    builder: (_) => _Markers(uri: uri, position: position, seek: seek));
}

class _Markers extends StatefulWidget {
  final String uri;
  final int position;
  final Future<void> Function(int) seek;
  const _Markers({required this.uri, required this.position, required this.seek});

  @override
  State<_Markers> createState() => _MarkersState();
}

class _MarkersState extends State<_Markers> {
  static const _channel = MethodChannel('vidora/engine');
  final _label = TextEditingController();
  List<Map<dynamic, dynamic>>? _markers;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _request('list');
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _request(String op, {int? position, String? label}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final entries = await _channel.invokeListMethod<Map>('mediaMarkers', {
        'op': op, 'uri': widget.uri, if (position != null) 'position': position, if (label != null) 'label': label,
      });
      if (!mounted) return;
      setState(() => _markers = entries ?? []);
      if (op == 'add') _label.clear();
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'تعذّر حفظ العلامة');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(child: Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: SizedBox(height: MediaQuery.sizeOf(context).height * .4, child: Column(children: [
      Text('علامات التشغيل', style: Theme.of(context).textTheme.titleLarge),
      Row(children: [
        Expanded(child: TextField(controller: _label, maxLength: 80,
          decoration: InputDecoration(labelText: 'اسم العلامة عند ${fmtDuration(widget.position ~/ 1000)}', counterText: ''))),
        IconButton(tooltip: 'إضافة علامة', icon: const Icon(Icons.bookmark_add_outlined), onPressed: _busy ? null : () {
          final label = _label.text.trim();
          if (label.isNotEmpty) _request('add', position: widget.position, label: label);
        }),
      ]),
      if (_error != null) Text(_error!),
      if (_busy) const LinearProgressIndicator(),
      Expanded(child: ListView(children: [
        if (_markers?.isEmpty == true) const ListTile(title: Text('احفظ نقطة وارجعلها بضغطة')),
        for (final entry in _markers ?? const [])
          ListTile(
            title: Text(entry['label'] as String),
            subtitle: Text(fmtDuration((entry['position'] as int) ~/ 1000)),
            onTap: () async {
              await widget.seek(entry['position'] as int);
              if (context.mounted) Navigator.pop(context);
            },
            trailing: IconButton(tooltip: 'إزالة العلامة', icon: const Icon(Icons.close),
              onPressed: _busy ? null : () => _request('remove', position: entry['position'] as int)),
          ),
      ])),
    ])),
  ));
}
