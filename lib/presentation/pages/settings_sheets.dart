import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../../core/theme/style_variant.dart';
import '../../core/utils/result.dart';
import '../../data/repositories/gemini_key_repository.dart';
import '../../domain/models/ai_provider.dart';
import '../../domain/models/app_settings.dart';
import '../../l10n/l10n.dart';
import '../kit/kit_buttons.dart';
import '../kit/kit_choice_row.dart';
import '../kit/kit_dialog.dart';
import '../kit/kit_panel.dart';
import '../kit/kit_rows.dart';
import '../kit/kit_switches.dart';
import '../view_models/settings/gemini_key_view_model.dart';
import '../view_models/settings/settings_view_model.dart';
import '../view_models/settings/style_variant_view_model.dart';

/// "30 s", "5 min".
String periodName(AppLocalizations l10n, int seconds) => seconds < 60
    ? l10n.secondsShort(seconds)
    : l10n.minutesShort(seconds ~/ 60);

String themeName(AppLocalizations l10n, ThemeChoice theme) => switch (theme) {
  ThemeChoice.system => l10n.system,
  ThemeChoice.light => l10n.light,
  ThemeChoice.dark => l10n.dark,
};

/// A language is always written in itself.
String languageName(AppLocalizations l10n, LanguageChoice language) =>
    switch (language) {
      LanguageChoice.system => l10n.system,
      LanguageChoice.en => 'English',
      LanguageChoice.uk => 'Українська',
    };

Future<void> _sheet(BuildContext context, String title, Widget child) =>
    showKitPanel<void>(
      context,
      side: KitPanelSide.centre,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Semantics(
              header: true,
              child: Text(title, style: context.kit.panelTitle),
            ),
          ),
          child,
        ],
      ),
    );

/// One choice out of a few: a tap takes it and closes the sheet.
Future<void> _choose<T>(
  BuildContext context, {
  required String title,
  required List<T> values,
  required String Function(T value) label,
  required T selected,
  required ValueChanged<T> onChosen,
  TextScaler? Function(T value)? scaler,
}) => _sheet(
  context,
  title,
  Builder(
    builder: (context) => KitChoiceCard(
      children: [
        for (final value in values)
          KitChoiceRow(
            key: ValueKey(value),
            label: label(value),
            checked: value == selected,
            textScaler: scaler?.call(value),
            onTap: () {
              Navigator.of(context).pop();
              onChosen(value);
            },
          ),
      ],
    ),
  ),
);

ProviderContainer _containerOf(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false);

Future<void> showPeriodSheet(BuildContext context) {
  final container = _containerOf(context);
  final l10n = context.l10n;
  return _choose<int>(
    context,
    title: l10n.sendAfter,
    values: AppSettings.autoSendPeriods,
    label: (s) => periodName(l10n, s),
    selected: container.read(settingsProvider).autoSendSeconds,
    onChosen: container.read(settingsProvider.notifier).setAutoSendSeconds,
  );
}

Future<void> showThemeSheet(BuildContext context) {
  final container = _containerOf(context);
  final l10n = context.l10n;
  return _choose<ThemeChoice>(
    context,
    title: l10n.theme,
    values: ThemeChoice.values,
    label: (t) => themeName(l10n, t),
    selected: container.read(settingsProvider).theme,
    onChosen: container.read(settingsProvider.notifier).setTheme,
  );
}

Future<void> showLanguageSheet(BuildContext context) {
  final container = _containerOf(context);
  final l10n = context.l10n;
  return _choose<LanguageChoice>(
    context,
    title: l10n.language,
    values: LanguageChoice.values,
    label: (v) => languageName(l10n, v),
    selected: container.read(settingsProvider).language,
    onChosen: container.read(settingsProvider.notifier).setLanguage,
  );
}

Future<void> showTextSizeSheet(BuildContext context) {
  final container = _containerOf(context);
  final l10n = context.l10n;
  return _choose<TextScaleChoice>(
    context,
    title: l10n.textSize,
    values: TextScaleChoice.values,
    label: (c) => c.factor == null ? l10n.system : 'Aa',
    // Each option is drawn at its own size.
    scaler: (c) => c.factor == null ? null : TextScaler.linear(c.factor!),
    selected: container.read(settingsProvider).textScale,
    onChosen: container.read(settingsProvider.notifier).setTextScale,
  );
}

/// Debug builds only.
Future<void> showStyleSheet(BuildContext context) {
  final container = _containerOf(context);
  return _choose<StyleVariant>(
    context,
    title: 'Style (debug)',
    values: StyleVariant.values,
    label: (v) => v.label,
    selected: container.read(styleVariantProvider),
    onChosen: container.read(styleVariantProvider.notifier).select,
  );
}

Future<void> showAiSheet(BuildContext context) =>
    _sheet(context, context.l10n.ai, const _AiCard());

/// The provider, its model and its credentials.
class _AiCard extends ConsumerWidget {
  const _AiCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final vm = ref.read(settingsProvider.notifier);
    final provider = settings.aiProvider.offeredOrDefault;
    final credentials =
        ref.watch(aiCredentialsProvider(provider)).value ??
        const AiCredentials();
    final model = provider.modelInfo(settings.selectedModel(provider));
    final apiKey = credentials.apiKey;
    final accountId = credentials.accountId;
    return ConstrainedBox(
      // The sheet keeps its height when the provider changes.
      constraints: const BoxConstraints(minHeight: 260),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          KitTrackSwitch<AiProvider>(
            segments: [
              for (final p in AiProvider.offered)
                KitSegment(value: p, label: p.displayName),
            ],
            selected: provider,
            onChanged: vm.setAiProvider,
          ),
          KitValueRow(
            key: const Key('aiModelRow'),
            title: l10n.aiModel,
            value: model.label,
            stacked: true,
            onTap: () => _choose<String>(
              context,
              title: l10n.aiModel,
              values: [for (final m in provider.models) m.id],
              label: (id) => provider.modelInfo(id).label,
              selected: model.id,
              onChosen: (id) => vm.setAiModel(provider, id),
            ),
          ),
          KitValueRow(
            key: const Key('apiKeyRow'),
            title: l10n.apiKey,
            value: apiKey == null ? l10n.add : maskedKey(apiKey),
            empty: apiKey == null,
            onTap: () => _editCredential(
              context,
              ref,
              title: l10n.apiKey,
              invalid: l10n.invalidApiKey,
              save: ref.read(aiCredentialsProvider(provider).notifier).saveKey,
            ),
          ),
          if (provider.requiresAccountId)
            KitValueRow(
              key: const Key('accountIdRow'),
              title: l10n.accountId,
              value: accountId == null ? l10n.add : maskedKey(accountId),
              empty: accountId == null,
              onTap: () => _editCredential(
                context,
                ref,
                title: l10n.accountId,
                invalid: l10n.invalidAccountId,
                save: ref
                    .read(aiCredentialsProvider(provider).notifier)
                    .saveAccountId,
              ),
            ),
          if (credentials.canRemove)
            KitButton(
              key: const Key('apiKeyRemove'),
              label: l10n.remove,
              style: KitButtonStyle.quiet,
              onTap: ref.read(aiCredentialsProvider(provider).notifier).clear,
            ),
        ],
      ),
    );
  }

  Future<void> _editCredential(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String invalid,
    required Future<Result<void>> Function(String) save,
  }) async {
    final l10n = context.l10n;
    await showKitTextDialog(
      context,
      title: title,
      hint: title,
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
      keyboardType: TextInputType.visiblePassword,
      capitalization: TextCapitalization.none,
      check: (text) async => switch (await save(text)) {
        Ok() => null,
        Failure(error: GeminiKeyError.invalid) => invalid,
        Failure() => l10n.somethingWrong,
      },
    );
  }
}
