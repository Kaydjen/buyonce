import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../view_models/capture/voice_view_model.dart';
import 'capture_flow.dart';

/// Camera and microphone of the bottom row. While a recording runs the microphone
/// is the check that ends it.
class CaptureButtons extends ConsumerWidget {
  const CaptureButtons({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final phase = ref.watch(voiceViewModelProvider.select((s) => s.phase));
    final voice = ref.read(voiceViewModelProvider.notifier);
    final recording = phase == VoicePhase.recording;
    final busy = recording || phase == VoicePhase.recognizing;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KitTile.fab(
          key: const Key('captureCamera'),
          label: l10n.camera,
          dimmed: busy,
          onTap: busy
              ? null
              : () {
                  // A recording that gave nothing does not outlive another reading.
                  voice.cancel();
                  unawaited(openCameraCapture(context));
                },
          child: const KitIcon(KitIcons.camera),
        ),
        const SizedBox(width: KitSize.fabGap),
        KitTile.fab(
          key: const Key('captureMic'),
          label: recording ? l10n.finishRecording : l10n.microphone,
          dimmed: phase == VoicePhase.recognizing,
          onTap: switch (phase) {
            VoicePhase.recording => voice.finish,
            VoicePhase.recognizing => null,
            VoicePhase.idle || VoicePhase.problem => voice.start,
          },
          child: KitIcon(recording ? KitIcons.check : KitIcons.microphone),
        ),
      ],
    );
  }
}
