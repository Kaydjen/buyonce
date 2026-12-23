import 'package:flutter/material.dart';

import '../../core/theme/kit_tokens.dart';
import 'kit_buttons.dart';
import 'kit_icons.dart';

/// The bar above the bottom row: a short message, an undo, an offer or a news
/// note. Which one is shown, and for how long, is the caller's business.
///
/// A plain message is a small centred lozenge; with [actionLabel] the bar is
/// wide with a button; with [onTap] it is a note that opens something.
class KitNotice extends StatelessWidget {
  const KitNotice({
    super.key,
    required this.text,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });

  /// How long an undo is offered.
  static const undoDuration = Duration(milliseconds: 4500);

  final String text;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    final note = onTap != null;
    final action = actionLabel;
    final wide = note || action != null || subtitle != null;
    final radius = wide ? KitRadius.notice : KitRadius.toast;

    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: note ? kit.noticeTitle : kit.toast,
        ),
        if (subtitle case final subtitle?)
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: kit.noticeSubtitle,
          ),
      ],
    );

    Widget bar(bool pressed) => Container(
      constraints: BoxConstraints(minHeight: note ? 66 : (wide ? 56 : 48)),
      padding: EdgeInsets.fromLTRB(
        18,
        note ? 11 : 5,
        action != null ? 6 : (note ? 16 : 20),
        note ? 11 : 5,
      ),
      decoration: BoxDecoration(
        color: pressed ? kit.pressedRaised : kit.raised,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: kit.border),
        boxShadow: note ? kit.noticeShadow : kit.toastShadow,
      ),
      child: Row(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        children: [
          KitDot(size: note ? 8 : 7),
          SizedBox(width: note ? 12 : 10),
          if (wide) Expanded(child: words) else Flexible(child: words),
          if (action != null) ...[
            const SizedBox(width: 10),
            _NoticeButton(label: action, onTap: onAction),
          ],
          if (note) ...[
            const SizedBox(width: 12),
            KitIcon(KitIcons.chevron, size: 18, stroke: 1.8, color: kit.muted),
          ],
        ],
      ),
    );

    return Semantics(
      liveRegion: true,
      container: true,
      child: note
          ? KitPressable(
              onTap: onTap,
              scale: 0.98,
              builder: (context, pressed) => bar(pressed),
            )
          : bar(false),
    );
  }
}

class _NoticeButton extends StatelessWidget {
  const _NoticeButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      onTap: onTap,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(
          minHeight: KitSize.target,
          minWidth: KitSize.target,
          maxWidth: 160,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        decoration: BoxDecoration(
          color: pressed ? kit.track : kit.chip,
          borderRadius: BorderRadius.circular(KitRadius.noticeButton),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(label, style: kit.noticeAction),
        ),
      ),
    );
  }
}

/// Places the current notice above the bottom row and animates it in and out.
/// Put it in the screen's `Stack`; [notice] null means nothing to say.
class KitNoticeSlot extends StatelessWidget {
  const KitNoticeSlot({super.key, required this.notice, this.bottom = 90});

  final KitNotice? notice;

  /// Distance from the bottom of the stack (above the bottom row).
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final current = notice;
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: const Cubic(0.22, 1, 0.36, 1),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, 18 * (1 - animation.value)),
              child: child,
            ),
            child: child,
          ),
        ),
        layoutBuilder: (top, leaving) => Stack(
          alignment: Alignment.bottomCenter,
          children: [...leaving, ?top],
        ),
        child: current == null
            ? const SizedBox.shrink()
            : KeyedSubtree(
                key: ValueKey('${current.text}|${current.actionLabel}'),
                child: current,
              ),
      ),
    );
  }
}
