/// One model offered by an [AiProvider], as the picker shows it.
class AiModelInfo {
  const AiModelInfo({required this.id, required this.label});

  final String id;
  final String label;
}

/// Supported AI backends and their per-provider policies.
enum AiProvider {
  google(
    displayName: 'Google',
    models: [
      AiModelInfo(id: 'gemini-3.5-flash-lite', label: 'gemini-3.5-flash-lite'),
      AiModelInfo(id: 'gemini-3.1-flash-lite', label: 'gemini-3.1-flash-lite'),
      AiModelInfo(id: 'gemini-3.8-flash', label: 'gemini-3.8-flash'),
    ],
    maxReceiptPhotos: 5,
    timeout: Duration(seconds: 10),
    requiresAccountId: false,
    hasFallback: true,
  ),
  groq(
    displayName: 'Groq',
    models: [AiModelInfo(id: 'qwen/qwen3.8-27b', label: 'qwen3.8-27b')],
    maxReceiptPhotos: 1,
    timeout: Duration(seconds: 60),
    requiresAccountId: false,
    hasFallback: false,
  ),
  cloudflare(
    displayName: 'Cloudflare',
    models: [
      AiModelInfo(
        id: '@cf/google/gemma-4-26b-a4b-it',
        label: 'gemma-4-26b-a4b-it',
      ),
    ],
    maxReceiptPhotos: 5,
    timeout: Duration(seconds: 60),
    requiresAccountId: true,
    hasFallback: false,
  );

  const AiProvider({
    required this.displayName,
    required this.models,
    required this.maxReceiptPhotos,
    required this.timeout,
    required this.requiresAccountId,
    required this.hasFallback,
  });

  final String displayName;
  final List<AiModelInfo> models;
  final int maxReceiptPhotos;
  final Duration timeout;
  final bool requiresAccountId;
  final bool hasFallback;

  /// The providers Settings offers. Google is not offered for now; the value and its
  /// stored name stay.
  static const offered = [groq, cloudflare];

  /// What a stored or default choice stands for.
  AiProvider get offeredOrDefault => offered.contains(this) ? this : groq;

  /// Speech to text; Google has none here.
  String get transcriptionModel => this == cloudflare
      ? '@cf/openai/whisper-large-v3-turbo'
      : 'whisper-large-v3-turbo';

  String get defaultModelId => models.first.id;

  /// Info for [id], or the provider's first model when [id] is null or unknown.
  AiModelInfo modelInfo(String? id) =>
      models.firstWhere((m) => m.id == id, orElse: () => models.first);

  /// [id] if supported by this provider, otherwise [defaultModelId].
  String validModelId(String? id) =>
      models.any((m) => m.id == id) ? id! : defaultModelId;

  /// Models to try for a request: [selected] first, followed by fallbacks when
  /// [hasFallback] is true.
  List<String> orderedModels(String? selected) {
    final first = validModelId(selected);
    if (!hasFallback) return [first];
    return [
      first,
      for (final m in models)
        if (m.id != first) m.id,
    ];
  }
}

/// Stored or bundled credentials for one [AiProvider].
class AiCredentials {
  const AiCredentials({this.apiKey, this.accountId, this.bundledOnly = false});

  final String? apiKey;
  final String? accountId;

  /// True when the active credentials come solely from build-time defines, so
  /// there is nothing stored on the device to remove.
  final bool bundledOnly;

  bool isConfigured(AiProvider provider) {
    final hasKey = apiKey != null && apiKey!.isNotEmpty;
    if (!hasKey) return false;
    if (!provider.requiresAccountId) return true;
    return accountId != null && accountId!.isNotEmpty;
  }

  bool get hasAny =>
      (apiKey != null && apiKey!.isNotEmpty) ||
      (accountId != null && accountId!.isNotEmpty);

  bool get canRemove => hasAny && !bundledOnly;

  @override
  bool operator ==(Object other) =>
      other is AiCredentials &&
      other.apiKey == apiKey &&
      other.accountId == accountId &&
      other.bundledOnly == bundledOnly;

  @override
  int get hashCode => Object.hash(apiKey, accountId, bundledOnly);
}
