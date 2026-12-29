part of 'design_system.dart';

class _AudioData {
  const _AudioData(this.data, this.peaks, this.duration);
  final Uint8List data;
  final List<double> peaks;
  final int duration;
}

String _timeCode(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.values, this.fraction);
  final List<double> values;
  final double fraction;
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final step = size.width / values.length;
    final pen = Paint()
      ..strokeWidth = (step * .62).clamp(1.0, 3.5).toDouble()
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < values.length; i++) {
      pen.color = i < fraction * values.length ? teal : const Color(0xff81aca8);
      final x = (i + .5) * step;
      final h = 1 + (size.height / 2 - 3) * values[i].clamp(0.0, 1.0);
      canvas.drawLine(
        Offset(x, size.height / 2 - h),
        Offset(x, size.height / 2 + h),
        pen,
      );
    }
    if (fraction > 0)
      canvas.drawCircle(
        Offset(size.width * fraction, size.height / 2),
        3.5,
        Paint()..color = teal,
      );
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.values != values || old.fraction != fraction;
}

extension _ChatMedia on _CommunicationState {
  Future<_AudioData> decodeMedia(RowData e) async {
    final result = await extra('Media', {'seq': e['seq']});
    if (!mounted || !valid || result['type'] != e['mediaType'])
      throw 'المرفق غير متاح';
    final bytes = base64Decode(result['media']);
    if (result['type'] == 'photo') return _AudioData(bytes, const [], 0);
    try {
      final info = await runtime.invokeMapMethod<String, dynamic>(
        'waveform',
        bytes,
      );
      return _AudioData(
        bytes,
        (info!['peaks'] as List).map((v) => (v as num).toDouble()).toList(),
        info['duration'] as int,
      );
    } catch (_) {
      // If a particular device cannot decode peaks, retain playback.
      return _AudioData(bytes, const [], 0);
    }
  }

  Widget inlineMedia(RowData e) {
    final id = e['seq'] as int;
    if (media.length >= 30 && !media.containsKey(id))
      media.remove(media.keys.first);
    final future = media.putIfAbsent(id, () => decodeMedia(e));
    final image = e['mediaType'] == 'photo';
    return FutureBuilder<_AudioData>(
      key: ValueKey('media-$id'),
      future: future,
      builder: (c, snap) {
        final a = snap.data;
        if (snap.hasError)
          return TextButton.icon(
            onPressed: () => retryMedia(id),
            icon: const Icon(Icons.refresh),
            label: const Text('إعادة تحميل المرفق'),
          );
        if (a == null)
          return SizedBox(
            width: 230,
            height: image ? 174 : 52,
            child: const Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        if (image)
          return GestureDetector(
            onTap: () => zoom(a.data),
            child: ClipRRect(
              borderRadius: radius(13),
              child: Image.memory(
                a.data,
                width: 255,
                height: 190,
                cacheWidth: 640,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                semanticLabel: 'صورة الرسالة',
                errorBuilder: (_, __, ___) => sub('تعذّر عرض الصورة'),
              ),
            ),
          );
        final isPlaying = playing == id;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 258,
            child: Row(
              children: [
                IconButton.filled(
                  tooltip: isPlaying ? 'إيقاف' : 'تشغيل الرسالة الصوتية',
                  onPressed: widget.inMeeting || capturing || busy
                      ? null
                      : () => isPlaying
                            ? adjustAudio('pause', pausedAudio ? 0 : 1)
                            : listen(id, a.data),
                  style: IconButton.styleFrom(
                    backgroundColor: teal,
                    foregroundColor: Colors.white,
                  ),
                  icon: Icon(
                    isPlaying && !pausedAudio
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: ValueListenableBuilder<int>(
                    valueListenable: position,
                    builder: (_, value, __) {
                      final ms = isPlaying ? value : 0;
                      final duration = isPlaying ? playingDuration : a.duration;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LayoutBuilder(
                            builder: (c, box) {
                              void move(double x) {
                                if (isPlaying)
                                  adjustAudio(
                                    'seek',
                                    (duration *
                                            (x / box.maxWidth).clamp(0.0, 1.0))
                                        .round(),
                                  );
                              }

                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapDown: isPlaying
                                    ? (d) => move(d.localPosition.dx)
                                    : null,
                                onHorizontalDragUpdate: isPlaying
                                    ? (d) => move(d.localPosition.dx)
                                    : null,
                                child: a.peaks.isNotEmpty
                                    ? CustomPaint(
                                        size: const Size(double.infinity, 35),
                                        painter: _WavePainter(
                                          a.peaks,
                                          duration > 0
                                              ? (ms / duration).clamp(0.0, 1.0)
                                              : 0,
                                        ),
                                      )
                                    : LinearProgressIndicator(
                                        value: duration > 0 ? ms / duration : 0,
                                      ),
                              );
                            },
                          ),
                          if (duration > 0)
                            Text(
                              isPlaying
                                  ? '${_timeCode(ms)}  −${_timeCode(duration - ms)}'
                                  : _timeCode(duration),
                              style: font(11, FontWeight.w600, teal),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (isPlaying)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(46, 48),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => adjustAudio(
                      'speed',
                      speed == 1
                          ? 1.5
                          : speed == 1.5
                          ? 2
                          : 1,
                    ),
                    child: Text('${speed}×'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
