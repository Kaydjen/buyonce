import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../data/services/identity.dart';
import '../../domain/models/group.dart';
import '../../domain/models/notice.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_names.dart';
import '../../core/utils/clip.dart';
import '../../l10n/l10n.dart';
import '../capture/amount_card.dart';
import '../capture/capture_layer.dart';
import '../capture/new_product_card.dart';
import '../kit/deck/card_deck.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_icons.dart';
import '../kit/kit_row_menu.dart';
import '../kit/kit_still.dart';
import '../screens/product_photo_screen.dart';
import '../view_models/capture/voice_view_model.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/list/list_state.dart';
import '../view_models/list/list_view_model.dart';
import '../view_models/list/sync_state.dart';
import '../view_models/session/session.dart';
import '../view_models/users/user_names_view_model.dart';
import '../widgets/debug_user_sheet.dart';
import '../widgets/haptics.dart';
import 'home_bottom_row.dart';
import 'home_cards.dart';
import 'home_layout.dart';
import 'home_notice.dart';
import 'home_notice_slot.dart';
import 'home_signs.dart';

enum _RowAction { rename, amount, photo, delete }

/// The main screen: `All products` and `Plan` on two cards, the plan in front.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  /// Away from the app this long counts as a new visit.
  static const _newVisit = Duration(minutes: 5);

  final _deck = DeckController(initialSide: DeckSide.right);
  DateTime? _pausedAt;

  /// What the cards show: it stands still while a finger is on a list.
  ListState? _shown;
  HomeLayout _layout = const HomeLayout();

  ListViewModel get _vm => ref.read(listViewModelProvider.notifier);
  HomeNotices get _notices => ref.read(homeNoticeProvider.notifier);

  bool get _touched =>
      _deck.isTouched(DeckSide.left) || _deck.isTouched(DeckSide.right);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _deck.addListener(_onDeck);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deck.dispose();
    super.dispose();
  }

  /// Rebuilds only to catch up with what was held back: turning the cards alone
  /// must not rebuild the lists.
  void _onDeck() {
    if (!mounted || _touched) return;
    final async = ref.read(listViewModelProvider);
    if (!async.isLoading && !identical(async.value, _shown)) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state != AppLifecycleState.resumed) return;
    final left = _pausedAt;
    _pausedAt = null;
    if (left != null && DateTime.now().difference(left) >= _newVisit) {
      _vm.refresh();
    }
  }

  Product? _product(String id) => _layout.rowOf(id)?.product;

  void _tap(DeckSide side, String id) {
    final row = _layout.rowOf(id);
    if (row == null) return;
    if (row.lockedBy case final other?) {
      final vm = _vm;
      final l10n = context.l10n;
      _notices.show(
        HomeNotice(
          l10n.markedIt(_nameOf(other)),
          actionLabel: l10n.markToo,
          onAction: () => vm.markToo(row.product),
          duration: HomeNotice.offerDuration,
        ),
      );
      return;
    }
    Haptics.tick(context);
    _vm.toggleMark(row.product);
  }

  void _markAll() {
    Haptics.tick(context);
    _vm.toggleAllPlanned();
  }

  void _swiped(DeckSide side, String id) {
    final product = _product(id);
    if (product != null) _vm.setPlanned(product, side == DeckSide.left);
  }

  void _reordered(DeckSide side, String id, List<String> rowIds) {
    final rows = side == DeckSide.left
        ? _layout.all
        : _layout.groups
              .where((g) => g.rows.any((r) => r.product.id == id))
              .expand((g) => g.rows)
              .toList();
    final group = [for (final row in rows) row.product];
    final ids = {for (final p in group) p.id};
    final from = group.indexWhere((p) => p.id == id);
    final to = rowIds.where(ids.contains).toList().indexOf(id);
    if (from < 0 || to < 0 || from == to) return;
    _vm.reorder(group: group, oldIndex: from, newIndex: to);
  }

  Future<void> _menu(DeckSide side, String id, RowMenuAnchor anchor) async {
    final product = _product(id);
    if (product == null) return;
    final l10n = context.l10n;
    final picked = await showKitRowMenu<_RowAction>(
      context,
      anchor: anchor,
      items: [
        KitMenuItem(
          value: _RowAction.rename,
          icon: KitIcons.pencil,
          label: l10n.rowRename,
        ),
        KitMenuItem(
          value: _RowAction.amount,
          icon: KitIcons.weight,
          label: l10n.amount,
        ),
        KitMenuItem(
          value: _RowAction.photo,
          icon: KitIcons.camera,
          label: l10n.photoTooltip,
        ),
        KitMenuItem(
          value: _RowAction.delete,
          icon: KitIcons.trash,
          label: l10n.delete,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    // Not awaited: the lifted row lands as soon as the menu closes.
    unawaited(switch (picked) {
      _RowAction.rename => _rename(product),
      _RowAction.amount => _amount(product),
      _RowAction.photo => _takePhoto(product),
      _RowAction.delete => _delete(product),
    });
  }

  Future<void> _rename(Product product) async {
    final l10n = context.l10n;
    final vm = _vm;
    await showKitTextDialog(
      context,
      title: l10n.rename,
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
      initial: product.name,
      hint: l10n.productNameHint,
      maxLength: maxProductNameLength,
      check: (text) async => switch (await vm.renameProduct(product, text)) {
        null => null,
        NameProblem.duplicate => l10n.nameTaken,
        NameProblem.empty => l10n.enterName,
      },
    );
  }

  Future<void> _amount(Product product) async {
    final vm = _vm;
    final initial = ref
        .read(listViewModelProvider)
        .requireValue
        .amountOf(product);
    final amount = await showAmountCard(context, initial: initial);
    if (amount != null && amount != initial) {
      await vm.setAmount(product, amount);
    }
  }

  Future<void> _takePhoto(Product product) async {
    final l10n = context.l10n;
    final notices = _notices;
    final outcome = await _vm.takeProductPhoto(product);
    final text = switch (outcome) {
      PhotoOutcome.saved =>
        product.hasPhoto ? l10n.photoReplaced : l10n.photoAdded,
      PhotoOutcome.failed => l10n.couldntSavePhoto,
      PhotoOutcome.cancelled => null,
    };
    if (text != null) notices.show(HomeNotice(text));
  }

  void _openPhoto(Product product) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ProductPhotoScreen(product: product)),
    );
  }

  Future<void> _delete(Product product) async {
    final l10n = context.l10n;
    final vm = _vm;
    final notices = _notices;
    await vm.deleteProduct(product);
    notices.show(
      HomeNotice(
        l10n.deleted,
        actionLabel: l10n.undo,
        onAction: () => vm.undoDeleteProduct(product),
        duration: HomeNotice.offerDuration,
      ),
    );
  }

  Future<void> _debugUser() async {
    final current = ref.read(currentUserIdProvider);
    final id = await showDebugUserSheet(context, current);
    if (id != null && mounted) await _vm.selectUser(id);
  }

  String _nameOf(String userId) =>
      ref.read(userNamesProvider).value?[userId] ?? context.l10n.member;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(listViewModelProvider);
    // Rebuilt when a name arrives.
    ref.watch(userNamesProvider);
    // A write that was shown and then refused: the list is back to the real data.
    ref.listen(
      writeFailuresProvider,
      (_, _) => _notices.show(HomeNotice(context.l10n.couldntSave)),
    );
    ref.listen(pushTapsProvider, (_, _) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      _deck.animateTo(DeckSide.right);
    });
    final live = async.isLoading ? null : async.value;
    if (live == null || !_touched || _shown?.userId != live.userId) {
      _shown = live;
    }
    final state = _shown;
    _layout = state == null ? const HomeLayout() : homeLayout(state);
    final failed = async.hasError && !async.isLoading;
    return Scaffold(
      // The keyboard belongs to a card above; the lists stay where they are.
      resizeToAvoidBottomInset: false,
      backgroundColor: context.kit.ground,
      body: Stack(
        children: [
          KitStillUnderDialog(
            child: SafeArea(
              child: Column(
                children: [
                  if (kDebugMode &&
                      ref.watch(userSlotProvider) != groupUserIds.first)
                    Text(
                      _nameOf(ref.watch(currentUserIdProvider)),
                      style: context.kit.note,
                    ),
                  Expanded(child: _cards(state, failed)),
                  const SizedBox(height: HomeBottomRow.height),
                ],
              ),
            ),
          ),
          const _VoiceVeil(),
          SafeArea(
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.bottomCenter,
                  child: HomeBottomRow(onDebugMenu: _debugUser),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 90,
                  child: CaptureLayer(),
                ),
                Positioned.fill(child: HomeNoticeSlot(controller: _deck)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cards(ListState? state, bool failed) {
    final l10n = context.l10n;
    final actions = HomeCardActions(
      onAmount: _amount,
      onPhoto: _openPhoto,
      onHideBought: () => _vm.dismissNotices(kind: NoticeKind.bought),
    );
    Widget standIn(String empty) {
      if (state != null) return HomeEmpty(empty);
      if (failed) {
        return HomeEmpty(
          l10n.failedToLoad,
          action: KitButton(
            label: l10n.retry,
            style: KitButtonStyle.raised,
            onTap: () => ref.invalidate(listViewModelProvider),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return CardDeck(
      controller: _deck,
      labels: DeckActionLabels(
        moveToRight: l10n.moveToPlan,
        moveToLeft: l10n.moveToAllProducts,
        moveUp: l10n.moveRowUp,
        moveDown: l10n.moveRowDown,
        menu: l10n.rowActions,
        showLeft: l10n.showAllProducts,
        showRight: l10n.showPlan,
      ),
      left: DeckCardData(
        title: l10n.allProducts,
        signs: const HomeSigns(),
        action: state == null
            ? null
            : KitCardAction(
                label: l10n.newProduct,
                onTap: () => showNewProductCard(context),
              ),
        entries: allProductEntries(context, _layout, actions),
        empty: standIn(l10n.allProductsEmpty),
      ),
      right: DeckCardData(
        title: l10n.tabPlan,
        signs: const HomeSigns(),
        action: state == null || state.planRows.isEmpty
            ? null
            : KitCardAction(
                key: const Key('markAll'),
                label: state.planAllMarked ? l10n.unmarkAll : l10n.markAll,
                icon: KitIcons.checkAll,
                selected: state.planAllMarked,
                onTap: _markAll,
              ),
        entries: planEntries(context, _layout, _nameOf, actions),
        empty: standIn(l10n.planEmpty),
        grouped: _layout.grouped,
      ),
      onRowTap: _tap,
      onRowSwiped: _swiped,
      onRowReordered: _reordered,
      onRowMenu: _menu,
    );
  }
}

/// Dims the cards while the voice card is open; nothing under it can be touched.
class _VoiceVeil extends ConsumerWidget {
  const _VoiceVeil();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(voiceOpenProvider);
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !open,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          color: context.kit.scrim.withValues(
            alpha: open ? context.kit.scrim.a * 0.75 : 0,
          ),
        ),
      ),
    );
  }
}
