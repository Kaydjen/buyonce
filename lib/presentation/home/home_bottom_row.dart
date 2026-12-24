import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/product_say.dart';
import '../../l10n/l10n.dart';
import '../capture/capture_buttons.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../menu/menu_panel.dart';
import '../view_models/capture/voice_view_model.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/update/update_view_model.dart';
import '../widgets/haptics.dart';
import 'bell_card.dart';
import 'home_notice.dart';

/// Menu, camera and microphone, and on the right what can be sent.
class HomeBottomRow extends StatelessWidget {
  const HomeBottomRow({super.key, this.onDebugMenu});

  static const height = 10 + KitSize.fab + 22;

  /// Debug builds only: a long press on the menu tile.
  final VoidCallback? onDebugMenu;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.fromLTRB(28, 10, 28, 22),
    child: Row(
      children: [
        _Quiet(child: _debugMenuHold(const _MenuTile())),
        const Expanded(child: Center(child: CaptureButtons())),
        const _Quiet(child: SendTile()),
      ],
    ),
  );

  Widget _debugMenuHold(Widget child) => kDebugMode && onDebugMenu != null
      ? GestureDetector(onLongPress: onDebugMenu, child: child)
      : child;
}

/// The side tiles rest while the voice card is open.
class _Quiet extends ConsumerWidget {
  const _Quiet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.watch(voiceOpenProvider);
    return IgnorePointer(
      ignoring: voice,
      child: AnimatedOpacity(
        opacity: voice ? 0.35 : 1,
        duration: const Duration(milliseconds: 200),
        child: child,
      ),
    );
  }
}

class _MenuTile extends ConsumerWidget {
  const _MenuTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(
      updateViewModelProvider.select((u) => u.hasUpdate),
    );
    return KitTile(
      key: const Key('menuTile'),
      label: update ? context.l10n.menuUpdateAvailable : context.l10n.menu,
      dot: update,
      onTap: () => showMenuPanel(context),
      child: const KitIcon(KitIcons.menu, size: 20),
    );
  }
}

enum _SendState { idle, send, bell }

/// The arrow sends what is bought; with nothing bought, the bell tells the group
/// about what was added to the plan; else the arrow waits, greyed.
class SendTile extends ConsumerStatefulWidget {
  const SendTile({super.key});

  @override
  ConsumerState<SendTile> createState() => _SendTileState();
}

class _SendTileState extends ConsumerState<SendTile>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    // A phone with reduced animations would skip it, and with it the only hint
    // that there is something to send.
    animationBehavior: AnimationBehavior.preserve,
    value: 1,
  );

  // The curve belongs to each step: over the whole it would rush through the
  // growth in a couple of frames.
  static final _ease = CurveTween(curve: const Cubic(.22, 1, .36, 1));
  late final _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 0.88, end: 1.13).chain(_ease),
      weight: 45,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.13, end: 0.97).chain(_ease),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.97, end: 1.0).chain(_ease),
      weight: 25,
    ),
  ]).animate(_pop);
  _SendState? _shown;

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  bool _personal = false;

  Future<void> _send() async {
    final l10n = context.l10n;
    final notices = ref.read(homeNoticeProvider.notifier);
    final personal = _personal;
    Haptics.send(context);
    final count = await ref.read(listViewModelProvider.notifier).notify();
    if (count > 0) {
      notices.show(
        HomeNotice(
          personal ? l10n.doneCount(count) : l10n.tripSentCount(count),
        ),
      );
    }
  }

  Future<void> _tell() async {
    final l10n = context.l10n;
    final vm = ref.read(listViewModelProvider.notifier);
    final notices = ref.read(homeNoticeProvider.notifier);
    // What the card names is what gets told, whatever changes while it is open.
    final untold = ref.read(listViewModelProvider).requireValue.untold;
    final choice = await showBellCard(
      context,
      names: [for (final p in untold) p.name],
    );
    if (choice == null || !mounted) return;
    final ids = [for (final p in untold) p.id];
    if (choice.kind == SayKind.told) {
      await vm.keepQuiet(ids);
      notices.show(
        HomeNotice(
          l10n.notTold,
          actionLabel: l10n.undo,
          onAction: () => vm.undoQuiet(ids),
          duration: HomeNotice.offerDuration,
        ),
      );
      return;
    }
    final count = await vm.tell(
      choice.kind,
      text: choice.text,
      productIds: ids,
    );
    if (count > 0) notices.show(HomeNotice(l10n.toldCount(count)));
  }

  @override
  Widget build(BuildContext context) {
    final activeId = ref.watch(activeGroupIdProvider);
    final group = ref
        .watch(groupsViewModelProvider)
        .value
        ?.where((g) => g.id == activeId)
        .firstOrNull;
    _personal = group?.personal ?? false;
    final partners = !_personal && (group?.memberIds.length ?? 0) > 1;
    final (bought, untold) = ref.watch(
      listViewModelProvider.select(
        (a) => (
          !a.isLoading && (a.value?.hasUnsent ?? false),
          !a.isLoading && (a.value?.untold.isNotEmpty ?? false),
        ),
      ),
    );
    final state = bought
        ? _SendState.send
        : untold && partners
        ? _SendState.bell
        : _SendState.idle;
    // One pop whenever there is something new to do, not on the first frame.
    if (_shown != null && _shown != state && state != _SendState.idle) {
      _pop.forward(from: 0);
    }
    _shown = state;

    final kit = context.kit;
    final live = state != _SendState.idle;
    final label = switch (state) {
      _SendState.bell => context.l10n.tellTheGroup,
      _ => _personal ? context.l10n.done : context.l10n.send,
    };
    return ScaleTransition(
      scale: _scale,
      child: KitPressable(
        key: const Key('sendTile'),
        label: label,
        scale: 0.93,
        onTap: switch (state) {
          _SendState.idle => null,
          _SendState.send => _send,
          _SendState.bell => _tell,
        },
        builder: (context, pressed) => AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          width: KitSize.tile,
          height: KitSize.tile,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: live ? kit.raised : kit.soft,
            borderRadius: BorderRadius.circular(KitRadius.tile),
            border: Border.all(color: live ? kit.cardBorder : kit.borderSoft),
            boxShadow: live ? kit.fabShadow : const [],
          ),
          child: switch (state) {
            _SendState.bell => KitIcon(
              KitIcons.bell,
              key: const Key('bellIcon'),
              size: 20,
              color: kit.accent,
            ),
            _SendState.send => KitIcon(
              KitIcons.send,
              key: const Key('sendIcon'),
              size: 20,
              color: kit.accent,
              behind: kit.raised,
            ),
            _SendState.idle => KitIcon(
              KitIcons.send,
              key: const Key('sendIdleIcon'),
              size: 20,
              color: kit.sendIdle,
              outline: true,
            ),
          },
        ),
      ),
    );
  }
}
