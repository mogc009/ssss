import 'dart:async';
import 'package:flutter/material.dart';

/// Network startup has no known byte total. Show an estimate and the actual elapsed time.
class PreparationProgress extends StatefulWidget {
  final String label;
  final bool opening;
  final int seconds;
  const PreparationProgress(this.label, {super.key, this.opening = false, this.seconds = 12});

  @override
  State<PreparationProgress> createState() => _PreparationProgressState();
}

class _PreparationProgressState extends State<PreparationProgress> {
  final _clock = Stopwatch()..start();
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ms = _clock.elapsedMilliseconds;
    final base = widget.opening ? 70 : 1;
    final ceiling = widget.opening ? 99 : 69;
    final percent = base + ((ceiling - base) * ms / (ms + widget.seconds * 1000)).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
      child: Text('${widget.label} · ≈$percent% · ${ms ~/ 1000} ث',
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13)),
    );
  }
}
