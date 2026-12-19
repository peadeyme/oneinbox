import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../widgets.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';

/// Records a round video message (front camera, up to 60 s), like Telegram.
/// Returns (file path, seconds) or null.
class VideoNoteRecorder extends StatefulWidget {
  const VideoNoteRecorder({super.key});

  @override
  State<VideoNoteRecorder> createState() => _VideoNoteRecorderState();
}

class _VideoNoteRecorderState extends State<VideoNoteRecorder> {
  CameraController? _c;
  bool _recording = false;
  int _secs = 0;
  Timer? _timer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cams = await availableCameras();
      final front = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.front, orElse: () => cams.first);
      final c = CameraController(front, ResolutionPreset.medium, enableAudio: true);
      await c.initialize();
      if (!mounted) return;
      setState(() => _c = c);
    } catch (_) {
      if (mounted) setState(() => _error = 'camera');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final c = _c;
    if (c == null) return;
    HapticFeedback.mediumImpact();
    if (!_recording) {
      await c.startVideoRecording();
      _secs = 0;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _secs++);
        if (_secs >= 60) _toggle();
      });
      setState(() => _recording = true);
    } else {
      _timer?.cancel();
      final f = await c.stopVideoRecording();
      if (!mounted) return;
      Navigator.of(context).pop((f.path, _secs.clamp(1, 60)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final size = MediaQuery.sizeOf(context).width * 0.78;
    return Scaffold(
      backgroundColor: const Color(0xF0000000),
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.topStart,
            child: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
          ),
          const Spacer(),
          SizedBox(
            width: size + 10,
            height: size + 10,
            child: Stack(alignment: Alignment.center, children: [
              ClipOval(
                child: SizedBox(
                  width: size,
                  height: size,
                  child: _error != null
                      ? Center(child: AutoText(context.tr('دوربین در دسترس نیست', 'Camera not available'), style: const TextStyle(color: Colors.white)))
                      : (c == null
                          ? const Center(child: CircularProgressIndicator(color: Colors.white))
                          : FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: c.value.previewSize?.height ?? size,
                                height: c.value.previewSize?.width ?? size,
                                child: CameraPreview(c),
                              ),
                            )),
                ),
              ),
              if (_recording)
                SizedBox(
                  width: size + 8,
                  height: size + 8,
                  child: CircularProgressIndicator(value: _secs / 60, strokeWidth: 4, color: C.accent, backgroundColor: const Color(0x33FFFFFF)),
                ),
            ]),
          ),
          const SizedBox(height: 18),
          AutoText(_recording ? '${_secs ~/ 60}:${(_secs % 60).toString().padLeft(2, '0')}' : context.tr('برای شروع بزن', 'Tap to start'),
              style: const TextStyle(color: Colors.white, fontSize: 16)),
          const Spacer(),
          GestureDetector(
            onTap: _toggle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 78,
              height: 78,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
              alignment: Alignment.center,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: _recording ? 30 : 60,
                height: _recording ? 30 : 60,
                decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(_recording ? 8 : 30)),
              ),
            ),
          ),
          const SizedBox(height: 30),
        ]),
      ),
    );
  }
}

/// Opens the recorder and returns (path, seconds).
Future<(String, int)?> recordVideoNote(BuildContext context) {
  HapticFeedback.selectionClick();
  return Navigator.of(context).push<(String, int)>(PageRouteBuilder(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, __, ___) => const VideoNoteRecorder(),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
}

