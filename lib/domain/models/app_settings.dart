import 'ai_provider.dart';

enum ThemeChoice { system, light, dark }

/// Language of the app: follow the phone (English when the phone speaks neither
/// English nor Ukrainian), or a fixed one.
enum LanguageChoice { system, en, uk }

/// Text size: follow the phone, or a fixed scale that replaces the phone's own.
enum TextScaleChoice {
  system(null),
  large(1.3),
  larger(1.5);

  const TextScaleChoice(this.factor);

  /// Null = follow the phone.
  final double? factor;
}

/// Personal settings of the user; stored on the device, never shared with a group.
class AppSettings {
  const AppSettings({
    this.theme = ThemeChoice.light,
    this.textScale = TextScaleChoice.system,
    this.language = LanguageChoice.system,
    this.aiProvider = AiProvider.groq,
    this.aiModels = const {},
  });

  final ThemeChoice theme;
  final TextScaleChoice textScale;
  final LanguageChoice language;
  final AiProvider aiProvider;
  final Map<AiProvider, String> aiModels;

  String selectedModel([AiProvider? provider]) =>
      (provider ?? aiProvider).validModelId(aiModels[provider ?? aiProvider]);

  List<String> activeModels() => aiProvider.orderedModels(aiModels[aiProvider]);

  AppSettings copyWith({
    ThemeChoice? theme,
    TextScaleChoice? textScale,
    LanguageChoice? language,
    AiProvider? aiProvider,
    Map<AiProvider, String>? aiModels,
  }) => AppSettings(
    theme: theme ?? this.theme,
    textScale: textScale ?? this.textScale,
    language: language ?? this.language,
    aiProvider: aiProvider ?? this.aiProvider,
    aiModels: aiModels ?? this.aiModels,
  );

  @override
  bool operator ==(Object other) {
    if (other is! AppSettings) return false;
    if (other.theme != theme ||
        other.textScale != textScale ||
        other.language != language ||
        other.aiProvider != aiProvider) {
      return false;
    }
    for (final p in AiProvider.values) {
      if (aiModels[p] != other.aiModels[p]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    theme,
    textScale,
    language,
    aiProvider,
    for (final p in AiProvider.values) aiModels[p],
  ]);
}
