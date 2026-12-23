import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../data/services/microphone_permission.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../view_models/capture/capture_context.dart';
import '../view_models/capture/voice_view_model.dart';
import 'capture_dialogs.dart';
import 'capture_flow.dart';
import 'capture_parts.dart';
import 'new_product_card.dart';

/// The card of a voice recording above the bottom row; nothing while there is none.
/// It also opens what a recording leads to: the result sheet and the dialogs.
class CaptureLayer extends ConsumerStatefulWidget {
  const CaptureLayer({super.key});

  @override
  ConsumerState<CaptureLayer> createState() => _CaptureLayerState();
}

class _CaptureLayerState extends ConsumerState<CaptureLayer>
    with WidgetsBindingObserver {
  VoiceViewModel get _voice => ref.read(voiceViewModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// `inactive` is left alone: the permission question and the shade cause it too.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _voice.appLeft();
  }

  void _listen(VoiceState? before, VoiceState state) {
    if (state.read case final capture? when before?.read != capture) {
      final draft = state.draft;
      // Not while the providers are still telling their listeners.
      scheduleMicrotask(() {
        if (!mounted) return;
        _voice.readShown();
        unawaited(showCaptureResult(context, capture, draft: draft));
      });
    } else if (state.alert case final alert? when before?.alert != alert) {
      scheduleMicrotask(() => _alert(alert));
    }
  }

  Future<void> _alert(VoiceAlert alert) async {
    if (!mounted) return;
    final draft = ref.read(voiceViewModelProvider).draft;
    _voice.alertShown();
    switch (alert) {
      case MicrophoneDenied(:final permanently):
        if (await _askForMicrophone(permanently, draft)) return;
      case VoiceProblem(:final problem):
        final again = await showCaptureProblem(
          context,
          ref,
          problem,
          voice: true,
        );
        if (again && mounted) unawaited(_voice.retry());
        return;
    }
    _backToCard(draft);
  }

  /// True when recording was started after all.
  Future<bool> _askForMicrophone(
    bool permanently,
    NewProductDraft? draft,
  ) async {
    final l10n = context.l10n;
    final allow = await showCaptureDialog(
      context,
      title: l10n.microphoneDenied,
      action: l10n.allowAccess,
    );
    if (!allow || !mounted) return false;
    if (permanently) {
      await ref.read(microphonePermissionProvider).openSettings();
      return false;
    }
    await _voice.start(draft: draft);
    return true;
  }

  /// A recording started from "New product" and given up leads back to the card.
  void _backToCard(NewProductDraft? draft) {
    if (draft == null || !mounted) return;
    if (ref.read(voiceViewModelProvider).phase == VoicePhase.recording) return;
    unawaited(showNewProductCard(context, draft: draft));
  }

  void _cancel() {
    final draft = ref.read(voiceViewModelProvider).draft;
    _voice.cancel();
    _backToCard(draft);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(voiceViewModelProvider, _listen);
    final state = ref.watch(voiceViewModelProvider);
    if (state.phase == VoicePhase.idle) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: _card(context, state),
    );
  }

  Widget _card(BuildContext context, VoiceState state) {
    final kit = context.kit;
    final l10n = context.l10n;
    final close = KitTile(
      label: l10n.cancelRecording,
      onTap: _cancel,
      child: const KitIcon(KitIcons.close, size: 20),
    );
    final Widget body = switch (state.phase) {
      VoicePhase.recording => Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 32,
              child: CustomPaint(painter: _Levels(state.levels, kit.inkSoft)),
            ),
          ),
          const SizedBox(width: 12),
          Text(_time(state.elapsed), style: kit.amount),
          const SizedBox(width: 4),
        ],
      ),
      VoicePhase.recognizing => Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        children: [
          BusyDots(color: kit.inkSoft),
          Text(l10n.recognizing, style: kit.body),
        ],
      ),
      _ => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Text(switch (state.trouble) {
            VoiceTrouble.offline => l10n.noConnection,
            VoiceTrouble.failed => l10n.couldntRecognizeVoice,
            _ => l10n.nothingHeard,
          }, style: kit.body),
          KitButton(
            label: l10n.tryAgain,
            style: KitButtonStyle.card,
            onTap: _voice.retry,
          ),
        ],
      ),
    };
    return Semantics(
      liveRegion: state.phase != VoicePhase.recording,
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsets.all(12),
        decoration: floatingPanel(context, radius: 22),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              close,
              const SizedBox(width: 12),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }

  String _time(Duration elapsed) =>
      '${elapsed.inMinutes}:${'${elapsed.inSeconds % 60}'.padLeft(2, '0')}';
}

/// The loudness bars, the newest at the right.
class _Levels extends CustomPainter {
  const _Levels(this.levels, this.color);

  final List<double> levels;
  final Color color;

  static const _bar = 3.0;
  static const _step = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = _bar
      ..strokeCap = StrokeCap.round;
    final count = (size.width / _step).floor();
    for (var i = 0; i < count; i++) {
      final at = levels.length - 1 - i;
      final level = at < 0 ? 0.0 : levels[at];
      final half = max(1.0, level * size.height / 2);
      final x = size.width - _bar / 2 - i * _step;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Levels old) => old.levels != levels || old.color != color;
}
