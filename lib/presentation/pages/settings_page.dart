import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_info.dart';
import '../../core/theme/kit_tokens.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_rows.dart';
import '../kit/kit_scroll_edges.dart';
import '../kit/kit_switches.dart';
import '../view_models/settings/settings_view_model.dart';
import '../view_models/settings/style_variant_view_model.dart';
import '../view_models/update/update_view_model.dart';
import 'page_shell.dart';
import 'settings_account.dart';
import 'settings_sheets.dart';

/// Personal settings.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final kit = context.kit;
    final settings = ref.watch(settingsProvider);
    final provider = settings.aiProvider.offeredOrDefault;
    return PageShell(
      title: l10n.settings,
      body: KitScrollEdges(
        surface: kit.ground,
        // A plain scroll view builds every card, so none is missing.
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                // The version line rests at the bottom of a tall screen.
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        const _AutoSendCard(),
                        _pair(
                          _Tile(
                            key: const Key('themeTile'),
                            label: l10n.theme,
                            value: themeName(l10n, settings.theme),
                            onTap: () => showThemeSheet(context),
                          ),
                          _Tile(
                            key: const Key('languageTile'),
                            label: l10n.language,
                            value: languageName(l10n, settings.language),
                            onTap: () => showLanguageSheet(context),
                          ),
                        ),
                        _pair(
                          _Tile(
                            key: const Key('textSizeTile'),
                            label: l10n.textSize,
                            value: settings.textScale.factor == null
                                ? l10n.system
                                : 'Aa',
                            onTap: () => showTextSizeSheet(context),
                          ),
                          _Tile(
                            key: const Key('aiTile'),
                            label: l10n.ai,
                            value: provider.displayName,
                            sub: provider
                                .modelInfo(settings.selectedModel(provider))
                                .label,
                            onTap: () => showAiSheet(context),
                          ),
                        ),
                        const AccountCard(),
                        if (kDebugMode)
                          KitValueRow(
                            key: const Key('styleRow'),
                            title: 'Style (debug)',
                            value: ref.watch(styleVariantProvider).label,
                            onTap: () => showStyleSheet(context),
                          ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: _About(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _pair(Widget left, Widget right) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Expanded(child: left),
        Expanded(child: right),
      ],
    ),
  );
}

class _AutoSendCard extends ConsumerWidget {
  const _AutoSendCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = context.kit;
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final enabled = settings.autoSendEnabled;
    return KitCard(
      radius: KitRadius.menu,
      padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
      // Large text moves the controls under the label.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        children: [
          Text(l10n.autoSend, style: kit.valueTitle),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Opacity(
                opacity: enabled ? 1 : 0.42,
                child: KitPressable(
                  key: const Key('autoSendPeriod'),
                  label:
                      '${l10n.sendAfter} ${periodName(l10n, settings.autoSendSeconds)}',
                  onTap: enabled ? () => showPeriodSheet(context) : null,
                  builder: (context, pressed) => ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: KitSize.target,
                    ),
                    child: Center(
                      widthFactor: 1,
                      child: KitPill(
                        periodName(l10n, settings.autoSendSeconds),
                      ),
                    ),
                  ),
                ),
              ),
              KitToggle(
                key: const Key('autoSendSwitch'),
                label: l10n.autoSend,
                value: enabled,
                onChanged: ref
                    .read(settingsProvider.notifier)
                    .setAutoSendEnabled,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One setting of the grid: its name on top, its value below.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.sub,
  });

  final String label;
  final String value;
  final String? sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return KitPressable(
      onTap: onTap,
      scale: 0.97,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: 92),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: pressed ? kit.pressedRaised : kit.card,
          borderRadius: BorderRadius.circular(KitRadius.menu),
          border: Border.all(color: kit.cardBorder),
          boxShadow: kit.cardShadow,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: kit.fieldLabel),
            const SizedBox(height: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A long word shrinks instead of breaking.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: kit.heading),
                ),
                if (sub case final sub?)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: kit.note,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The version and the licenses; above them the stage of an update, if there is one.
class _About extends ConsumerWidget {
  const _About();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = context.kit;
    final l10n = context.l10n;
    final update = ref.watch(updateViewModelProvider);
    final vm = ref.read(updateViewModelProvider.notifier);
    final version = update.info?.version ?? '';
    Widget button(String key, String label, VoidCallback onTap) => KitButton(
      key: Key(key),
      label: label,
      style: KitButtonStyle.card,
      onTap: onTap,
    );
    final Widget? offer = switch (update.status) {
      UpdateStatus.upToDate => null,
      UpdateStatus.downloading => Row(
        children: [
          Expanded(
            child: LinearProgressIndicator(
              key: const Key('updateProgress'),
              value: update.progress,
              color: kit.ink,
              backgroundColor: kit.track,
            ),
          ),
          const SizedBox(width: 12),
          Text('${(update.progress * 100).round()}%', style: kit.note),
        ],
      ),
      final status => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          Text(l10n.updateTo(version), style: kit.valueTitle),
          switch (status) {
            UpdateStatus.ready => button(
              'updateInstall',
              l10n.install,
              vm.install,
            ),
            UpdateStatus.failed => button(
              'updateRetry',
              l10n.retry,
              vm.download,
            ),
            _ => button('updateDownload', l10n.download, vm.download),
          },
        ],
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        if (offer != null)
          KitCard(
            radius: KitRadius.menu,
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
            child: offer,
          ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${l10n.version} ${update.currentVersion} · ',
              key: const Key('versionRow'),
              style: kit.note,
            ),
            KitPressable(
              key: const Key('licensesRow'),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'BuyOnce',
                applicationVersion: appVersion,
              ),
              builder: (context, pressed) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: KitSize.target),
                child: Center(
                  widthFactor: 1,
                  child: Text(l10n.licenses, style: kit.note),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
