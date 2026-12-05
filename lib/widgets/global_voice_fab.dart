import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import '../controllers/voice_controller.dart';
import '../theme/app_theme.dart';

class GlobalVoiceFab extends StatefulWidget {
  /// When true the screen has its own mic (customer home header): the
  /// floating button is hidden and only the transcript bubble is shown,
  /// just under the header.
  final bool headerMode;

  const GlobalVoiceFab({super.key, this.headerMode = false});

  @override
  State<GlobalVoiceFab> createState() => _GlobalVoiceFabState();
}

class _GlobalVoiceFabState extends State<GlobalVoiceFab> {
  static const _storage = FlutterSecureStorage();
  static const _xKey = 'voice_fab_x';
  static const _yKey = 'voice_fab_y';
  Offset _position = const Offset(16, 16);
  bool _positionReady = false;

  bool _useDefault = true;

  static const _bottomReserve = 104.0;
  static const _fabSize = 44.0;
  static const _green = Color(0xFF1E7A4C);

  @override
  void initState() {
    super.initState();
    _loadPosition();
  }

  Future<void> _loadPosition() async {
    final x = await _storage.read(key: _xKey);
    final y = await _storage.read(key: _yKey);
    if (!mounted) return;
    setState(() {
      _positionReady = true;
      if (x != null && y != null) {
        _position = Offset(double.tryParse(x) ?? 16, double.tryParse(y) ?? 16);
        _useDefault = false;
      }
    });
  }

  Future<void> _savePosition() async {
    await _storage.write(key: _xKey, value: _position.dx.toStringAsFixed(1));
    await _storage.write(key: _yKey, value: _position.dy.toStringAsFixed(1));
  }

  Offset _clampPosition(Offset next, Size size) {
    const fabSize = _fabSize;
    final maxX = (size.width - fabSize).clamp(0.0, size.width);
    final maxY = (size.height - fabSize - _bottomReserve).clamp(16.0, size.height);
    final dx = next.dx.clamp(8.0, maxX - 8);
    final dy = next.dy.clamp(8.0, maxY - 8);
    return Offset(dx, dy);
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<VoiceController>()) {
      Get.put(VoiceController(), permanent: true);
    }
    final voiceCtrl = VoiceController.to;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (!_positionReady || _useDefault) {
          _position = Offset(
            (size.width - _fabSize - 16).clamp(8.0, size.width),
            (size.height - _fabSize - _bottomReserve - 12).clamp(8.0, size.height),
          );
        } else {
          _position = _clampPosition(_position, size);
        }

        return Obx(() {
          if (!voiceCtrl.isVoiceEnabled.value) return const SizedBox.expand();

          final status = voiceCtrl.status.value;
          final transcript = voiceCtrl.currentTranscript.value;
          final isListening = status == VoiceStatus.listening;
          final isThinking = status == VoiceStatus.thinking;
          final isSpeaking = status == VoiceStatus.speaking;
          final isError = status == VoiceStatus.error;

          final color = isListening
              ? AppColors.success
              : isThinking
              ? AppColors.warning
              : isSpeaking
              ? Colors.blue.shade600
              : isError
              ? AppColors.error
              : _green;
          final icon = isListening
              ? Icons.mic_rounded
              : isThinking
              ? Icons.hourglass_top_rounded
              : isSpeaking
              ? Icons.volume_up_rounded
              : isError
              ? Icons.mic_off_rounded
              : Icons.mic_rounded;

          final active = isListening || isThinking || isSpeaking;
          // Header mode: bubble sits under the header, right-aligned.
          final topInset = MediaQuery.paddingOf(context).top;
          final bubbleTop = widget.headerMode
              ? topInset + 74
              : (_position.dy - 62).clamp(8.0, size.height - 54);
          final bubbleLeft = widget.headerMode
              ? (size.width - 260 - 16).clamp(8.0, size.width)
              : (_position.dx - 100).clamp(8.0, size.width - 268);

          if (widget.headerMode && !active) return const SizedBox.expand();

          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (active)
                Positioned(
                  left: bubbleLeft,
                  top: bubbleTop,
                  width: 260,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                        border: Border.all(color: color.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        transcript.isNotEmpty
                            ? transcript
                            : (isListening
                                  ? 'Listening...'
                                  : (isThinking
                                        ? 'Thinking...'
                                        : 'Speaking...')),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              if (!widget.headerMode)
              Positioned(
                left: _position.dx,
                top: _position.dy,
                child: GestureDetector(
                  onPanUpdate: (details) {
                    setState(() {
                      _useDefault = false;
                      _positionReady = true;
                      _position = _clampPosition(
                        _position.translate(details.delta.dx, details.delta.dy),
                        size,
                      );
                    });
                  },
                  onPanEnd: (_) => _savePosition(),
                  child: SizedBox(
                    width: _fabSize,
                    height: _fabSize,
                    child: FloatingActionButton.small(
                      heroTag: 'global_voice_fab',
                      onPressed: voiceCtrl.toggleListening,
                      backgroundColor: color,
                      elevation: 3,
                      shape: const CircleBorder(),
                      child: Icon(icon, color: Colors.white, size: 20),
                    ),
                  ),
                ),
              ),
            ],
          );
        });
      },
    );
  }
}
