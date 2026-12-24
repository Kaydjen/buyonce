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

/// Menu, camera and microphone, and on the right the bell.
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
        const _Quiet(child: BellTile()),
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

enum _TileState {
  doneIdle,
  done,
  bellIdle,
  bell;

  bool get live => this == done || this == bell;
}

/// With somebody to tell it is a bell, lit while there are marks of mine or products
/// the group has not been told about. In a personal list, or alone in a group, it is a
/// check that closes my marks, lit while there are any.
class BellTile extends ConsumerStatefulWidget {
  const BellTile({super.key});

  @override
  ConsumerState<BellTile> createState() => _BellTileState();
}

class _BellTileState extends ConsumerState<BellTile>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    // A phone with reduced animations would skip it, and with it the only hint
    // that there is something to tell.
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
  _TileState? _shown;

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  /// Somebody else is in the group.
  bool _partners = false;

  Future<void> _send() async {
    final l10n = context.l10n;
    final notices = ref.read(homeNoticeProvider.notifier);
    final partners = _partners;
    Haptics.send(context);
    final count = await ref.read(listViewModelProvider.notifier).notify();
    if (count > 0) {
      notices.show(
        HomeNotice(
          partners ? l10n.tripSentCount(count) : l10n.doneCount(count),
        ),
      );
    }
  }

  Future<void> _tell() async {
    final l10n = context.l10n;
    final vm = ref.read(listViewModelProvider.notifier);
    final notices = ref.read(homeNoticeProvider.notifier);
    // What the card names is what gets told, whatever changes while it is open. With
    // marks it speaks about them, else about what the group has not been told.
    final state = ref.read(listViewModelProvider).requireValue;
    final marked = state.myMarked;
    final about = marked.isNotEmpty ? marked : state.untold;
    final choice = await showBellCard(
      context,
      names: [for (final p in about) p.name],
      marked: marked.isNotEmpty,
    );
    if (choice == null || !mounted) return;
    final ids = [for (final p in about) p.id];
    switch (choice.kind) {
      case null:
        await _send();
      case SayKind.told:
        await vm.keepQuiet(ids);
        notices.show(
          HomeNotice(
            l10n.notTold,
            actionLabel: l10n.undo,
            onAction: () => vm.undoQuiet(ids),
            duration: HomeNotice.offerDuration,
          ),
        );
      case final kind:
        final count = await vm.tell(kind, text: choice.text, productIds: ids);
        if (count > 0) notices.show(HomeNotice(l10n.toldCount(count)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeId = ref.watch(activeGroupIdProvider);
    final group = ref
        .watch(groupsViewModelProvider)
        .value
        ?.where((g) => g.id == activeId)
        .firstOrNull;
    final partners =
        !(group?.personal ?? false) && (group?.memberIds.length ?? 0) > 1;
    _partners = partners;
    final (marked, untold) = ref.watch(
      listViewModelProvider.select(
        (a) => (
          !a.isLoading && (a.value?.hasUnsent ?? false),
          !a.isLoading && (a.value?.untold.isNotEmpty ?? false),
        ),
      ),
    );
    final state = partners
        ? (marked || untold ? _TileState.bell : _TileState.bellIdle)
        : (marked ? _TileState.done : _TileState.doneIdle);
    // One pop whenever there is something new to do, not on the first frame.
    if (_shown != null && _shown != state && state.live) {
      _pop.forward(from: 0);
    }
    _shown = state;

    final kit = context.kit;
    final live = state.live;
    return ScaleTransition(
      scale: _scale,
      child: KitPressable(
        key: const Key('bellTile'),
        label: partners ? context.l10n.tellTheGroup : context.l10n.done,
        scale: 0.93,
        onTap: switch (state) {
          _TileState.bell => _tell,
          _TileState.done => _send,
          _TileState.bellIdle || _TileState.doneIdle => null,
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
          child: KitIcon(
            partners ? KitIcons.bell : KitIcons.check,
            key: Key(switch (state) {
              _TileState.bell => 'bellIcon',
              _TileState.bellIdle => 'bellIdleIcon',
              _TileState.done => 'checkIcon',
              _TileState.doneIdle => 'checkIdleIcon',
            }),
            size: partners ? 24 : 20,
            color: live ? kit.accent : kit.sendIdle,
            outline: !live && partners,
          ),
        ),
      ),
    );
  }
}
