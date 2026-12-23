import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../domain/models/plan.dart';
import '../../domain/models/product.dart';
import '../../l10n/l10n.dart';
import '../home/home_notice.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_panel.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/templates/templates_view_model.dart';

/// The templates of the group. True: back to the menu.
Future<bool> showTemplatesSheet(BuildContext context) async =>
    await showKitPanel<bool>(
      context,
      side: KitPanelSide.centre,
      builder: (_) => const _TemplatesSheet(),
    ) ??
    false;

const _rowHeight = 54.0;

class _TemplatesSheet extends ConsumerStatefulWidget {
  const _TemplatesSheet();

  @override
  ConsumerState<_TemplatesSheet> createState() => _TemplatesSheetState();
}

class _TemplatesSheetState extends ConsumerState<_TemplatesSheet> {
  final _scroll = ScrollController();
  final _listKey = GlobalKey();

  /// The second sheet: what a new template can be made from.
  var _adding = false;

  /// The ids as arranged under the finger; null while nothing is dragged.
  List<String>? _drag;
  var _dropOnDelete = false;

  /// The template just added blinks once.
  String? _flash;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(listViewModelProvider).value;
    final templates = ref.watch(templatesViewModelProvider);
    final names = {
      for (final p in state?.products ?? const <Product>[]) p.id: p.name,
    };
    String textOf(Plan plan) =>
        [for (final id in plan.productIds) ?names[id]].join(', ');
    final gone = templates.deleted;
    final plans = [
      for (final p in orderTemplates(state?.plans ?? const [], templates.order))
        if (p.id != gone?.id && textOf(p).isNotEmpty) p,
    ];
    final media = MediaQuery.of(context);
    // The sheet never leaves the screen; the list inside takes what is left.
    final maxHeight =
        media.size.height -
        media.padding.vertical -
        media.viewInsets.bottom -
        64;

    return PopScope(
      canPop: !_adding,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _adding = false);
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: _adding
            ? _addSheet(context, state?.plans ?? const [], plans, names)
            : _listSheet(context, plans, textOf, gone, templates.deletedAt),
      ),
    );
  }

  Widget _listSheet(
    BuildContext context,
    List<Plan> plans,
    String Function(Plan) textOf,
    Plan? gone,
    int goneAt,
  ) {
    final kit = context.kit;
    final l10n = context.l10n;
    final byId = {for (final p in plans) p.id: p};
    final shown = [for (final p in plans) p.id];
    final order = _drag ?? shown;
    final rows = <Widget>[
      for (final id in order)
        if (byId[id] case final plan?) _row(context, plan, textOf(plan), shown),
    ];
    if (gone != null) {
      rows.insert(goneAt.clamp(0, rows.length), _undoRow(context));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitPanelHeader(
          title: l10n.templatesTitle,
          buttonLabel: l10n.backToMenu,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        Flexible(
          child: _Card(
            child: SingleChildScrollView(
              key: _listKey,
              controller: _scroll,
              child: rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 26,
                      ),
                      child: Text(
                        l10n.noTemplates,
                        textAlign: TextAlign.center,
                        style: kit.quietRow.copyWith(color: kit.muted),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < rows.length; i++)
                          DecoratedBox(
                            key: rows[i].key,
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : Border(
                                      top: BorderSide(color: kit.borderSoft),
                                    ),
                            ),
                            child: rows[i],
                          ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_drag == null)
          KitButton(
            label: '+ ${l10n.addTemplate}',
            style: KitButtonStyle.large,
            onTap: () => setState(() => _adding = true),
          )
        else
          DragTarget<String>(
            onAcceptWithDetails: (_) => _dropOnDelete = true,
            builder: (context, over, _) => Container(
              key: const Key('deleteZone'),
              constraints: const BoxConstraints(minHeight: 52),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: over.isEmpty ? kit.chip : kit.ink,
                borderRadius: BorderRadius.circular(KitRadius.templates),
              ),
              child: Text(
                l10n.delete,
                style: over.isEmpty
                    ? kit.largeButton
                    : kit.largeButton.copyWith(color: kit.raised),
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    Plan plan,
    String text,
    List<String> shown,
  ) {
    final kit = context.kit;
    final vm = ref.read(templatesViewModelProvider.notifier);

    Widget face({Color? color}) => Container(
      constraints: const BoxConstraints(minHeight: _rowHeight),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      alignment: Alignment.centerLeft,
      color: color ?? kit.card,
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: kit.choice.copyWith(color: kit.ink),
      ),
    );

    return Dismissible(
      key: ValueKey(plan.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => vm.delete(plan, shown),
      background: Container(
        color: kit.chip,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        child: KitIcon(KitIcons.trash, size: 20, color: kit.inkSoft),
      ),
      child: DragTarget<String>(
        onMove: (details) => _moveOver(details.data, plan.id),
        builder: (context, _, _) => LayoutBuilder(
          builder: (context, constraints) => LongPressDraggable<String>(
            data: plan.id,
            delay: const Duration(milliseconds: 280),
            onDragStarted: () => setState(() {
              _drag = [...shown];
              _dropOnDelete = false;
            }),
            onDragUpdate: _autoScroll,
            onDragEnd: (_) => _drop(plan, shown),
            feedback: SizedBox(
              width: constraints.maxWidth,
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  decoration: BoxDecoration(
                    color: kit.card,
                    borderRadius: BorderRadius.circular(KitRadius.lifted),
                    boxShadow: kit.liftedShadow,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: face(),
                ),
              ),
            ),
            childWhenDragging: face(color: kit.soft),
            child: KitPressable(
              scale: 1,
              onTap: () => _apply(plan),
              builder: (context, pressed) => TweenAnimationBuilder<double>(
                tween: Tween(begin: plan.id == _flash ? 1 : 0, end: 0),
                duration: const Duration(milliseconds: 900),
                builder: (context, flash, _) => face(
                  color: pressed
                      ? kit.pressed
                      : Color.lerp(kit.card, kit.track, flash),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _undoRow(BuildContext context) {
    final kit = context.kit;
    return Container(
      key: const ValueKey('undoRow'),
      constraints: const BoxConstraints(minHeight: _rowHeight),
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
      color: kit.soft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.deleted,
              style: kit.quietRow.copyWith(color: kit.muted),
            ),
          ),
          KitButton(
            label: context.l10n.undo,
            style: KitButtonStyle.raised,
            onTap: ref.read(templatesViewModelProvider.notifier).undo,
          ),
        ],
      ),
    );
  }

  void _moveOver(String dragged, String target) {
    final order = _drag;
    if (order == null || dragged == target) return;
    final from = order.indexOf(dragged);
    final to = order.indexOf(target);
    if (from < 0 || to < 0) return;
    final next = [...order]..removeAt(from);
    setState(() => _drag = next..insert(to, dragged));
  }

  /// Near the top or bottom edge the list follows the finger.
  void _autoScroll(DragUpdateDetails details) {
    final box = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scroll.hasClients) return;
    final y = box.globalToLocal(details.globalPosition).dy;
    final step = y > 0 && y < 36
        ? -8.0
        : y > box.size.height - 36 && y < box.size.height
        ? 8.0
        : 0.0;
    if (step == 0) return;
    final position = _scroll.position;
    _scroll.jumpTo(
      (position.pixels + step).clamp(0, position.maxScrollExtent).toDouble(),
    );
  }

  void _drop(Plan plan, List<String> shown) {
    final order = _drag;
    if (!mounted || order == null) return;
    setState(() => _drag = null);
    final vm = ref.read(templatesViewModelProvider.notifier);
    if (_dropOnDelete) {
      vm.delete(plan, shown);
    } else {
      vm.reorder(order);
    }
  }

  /// The products of the template go to the plan.
  Future<void> _apply(Plan plan) async {
    final list = ref.read(listViewModelProvider.notifier);
    final notices = ref.read(homeNoticeProvider.notifier);
    final l10n = context.l10n;
    Navigator.of(context).pop(false);
    final added = await list.applyPlan(plan);
    if (added > 0) notices.show(HomeNotice(l10n.addedCount(added)));
  }

  Widget _addSheet(
    BuildContext context,
    List<Plan> all,
    List<Plan> templates,
    Map<String, String> names,
  ) {
    final kit = context.kit;
    final l10n = context.l10n;
    final state = ref.watch(listViewModelProvider).value;
    final current = [for (final p in state?.toBuy ?? const <Product>[]) p.id];
    final groupId = ref.watch(activeGroupIdProvider);
    final offset =
        ref
            .watch(groupsViewModelProvider)
            .value
            ?.where((g) => g.id == groupId)
            .firstOrNull
            ?.utcOffset ??
        DateTime.now().timeZoneOffset;
    final locale = Localizations.localeOf(context).toString();

    Widget source(String label, List<String> ids) {
      final saved = templates.any((t) => sameProducts(t, ids.toSet()));
      return _Source(
        label: saved ? '$label · ${l10n.inTemplates}' : label,
        text: [for (final id in ids) ?names[id]].join(', '),
        saved: saved,
        onTap: () => _save(ids, [for (final t in templates) t.id]),
      );
    }

    final recent = [
      for (final p in recentPurchases(all, current.toSet()))
        if (p.productIds.any(names.containsKey)) p,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitPanelHeader(
          title: l10n.addTemplate,
          buttonLabel: l10n.templatesTitle,
          onPressed: () => setState(() => _adding = false),
        ),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (current.isNotEmpty)
                  _Card(child: source(l10n.currentPlan, current)),
                if (recent.isNotEmpty)
                  _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                          child: Text(l10n.recentPurchases, style: kit.note),
                        ),
                        for (final plan in recent)
                          source(
                            purchaseDayLabel(
                              plan.createdAt,
                              offset,
                              DateTime.now(),
                              locale: locale,
                              today: l10n.today,
                              yesterday: l10n.yesterday,
                            ),
                            plan.productIds,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _save(List<String> ids, List<String> shown) async {
    final id = await ref
        .read(templatesViewModelProvider.notifier)
        .add(ids, shown);
    if (!mounted) return;
    setState(() {
      _adding = false;
      _flash = id;
    });
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: kit.card,
        borderRadius: BorderRadius.circular(KitRadius.rows),
        boxShadow: kit.quietShadow,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KitRadius.rows),
        border: Border.all(color: kit.cardBorder),
      ),
      child: child,
    );
  }
}

/// One purchase a template can be made from; one already saved is greyed out.
class _Source extends StatelessWidget {
  const _Source({
    required this.label,
    required this.text,
    required this.saved,
    required this.onTap,
  });

  final String label;
  final String text;
  final bool saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      onTap: saved ? null : onTap,
      scale: 0.99,
      builder: (context, pressed) => Opacity(
        opacity: saved ? 0.42 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: pressed ? kit.pressed : null,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: kit.note),
                    const SizedBox(height: 2),
                    Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: kit.choice.copyWith(color: kit.ink),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              KitIcon(
                saved ? KitIcons.check : KitIcons.plus,
                size: 19,
                color: kit.inkSoft,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
