import 'dart:async';
import 'package:flutter/material.dart';

/// Network startup has no known byte total. Shows the actual elapsed time, not a synthetic percentage.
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
      child: Text('${widget.label} · ${ms ~/ 1000} ث',
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13)),
    );
  }
}
