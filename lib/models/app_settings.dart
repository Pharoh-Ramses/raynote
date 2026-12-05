import 'package:glasses_recorder/models/recording.dart';
import 'package:material_ui/material_ui.dart';

enum AppThemeMode {
  system(id: 'system', label: 'System'),
  light(id: 'light', label: 'Light'),
  dark(id: 'dark', label: 'Dark');

  const AppThemeMode({required this.id, required this.label});

  final String id;
  final String label;

  ThemeMode get themeMode => switch (this) {
    AppThemeMode.system => ThemeMode.system,
    AppThemeMode.light => ThemeMode.light,
    AppThemeMode.dark => ThemeMode.dark,
  };

  static AppThemeMode fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return AppThemeMode.system;
  }
}

enum AiProvider {
  openAi(
    id: 'openai',
    label: 'OpenAI',
    subtitle: 'Whisper / GPT-4o Transcribe + GPT-4o mini',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultTranscriptionModel: 'whisper-1',
    defaultSummaryModel: 'gpt-4o-mini',
    keyHint: 'sk-...',
  ),
  groq(
    id: 'groq',
    label: 'Groq',
    subtitle: 'Ultra-fast Whisper Large v3 Turbo + Llama 3.3',
    defaultBaseUrl: 'https://api.groq.com/openai/v1',
    defaultTranscriptionModel: 'whisper-large-v3-turbo',
    defaultSummaryModel: 'llama-3.3-70b-versatile',
    keyHint: 'gsk_...',
  ),
  grok(
    id: 'grok',
    label: 'Grok (xAI)',
    subtitle: 'Grok Voice Transcribe + Grok summaries',
    defaultBaseUrl: 'https://api.x.ai/v1',
    defaultTranscriptionModel: 'grok-voice-transcribe-2.0',
    defaultSummaryModel: 'grok-4.7',
    keyHint: 'xai-...',
  ),
  gemini(
    id: 'gemini',
    label: 'Gemini',
    subtitle: 'Single-pass native audio transcription + summary',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    defaultTranscriptionModel: 'gemini-2.5-flash',
    defaultSummaryModel: 'gemini-2.5-flash',
    keyHint: 'AIza...',
  ),
  custom(
    id: 'custom',
    label: 'Custom',
    subtitle: 'Self-hosted Whisper / OpenAI-compatible server',
    defaultBaseUrl: 'http://localhost:8000/v1',
    defaultTranscriptionModel: 'whisper-1',
    defaultSummaryModel: 'gpt-4o-mini',
    keyHint: 'Optional bearer token',
  );

  const AiProvider({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.defaultBaseUrl,
    required this.defaultTranscriptionModel,
    required this.defaultSummaryModel,
    required this.keyHint,
  });

  final String id;
  final String label;
  final String subtitle;
  final String defaultBaseUrl;
  final String defaultTranscriptionModel;
  final String defaultSummaryModel;
  final String keyHint;

  static AiProvider fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return AiProvider.openAi;
  }
}

class AppSettings {
  const AppSettings({
    this.provider = AiProvider.openAi,
    this.apiKey = '',
    this.customBaseUrl = '',
    this.transcriptionModel = '',
    this.summaryModel = '',
    this.defaultTemplate = SummaryTemplate.smartNote,
    this.autoTranscribe = true,
    this.themeMode = AppThemeMode.system,
  });

  final AiProvider provider;
  final String apiKey;
  final String customBaseUrl;
  final String transcriptionModel;
  final String summaryModel;
  final SummaryTemplate defaultTemplate;
  final bool autoTranscribe;
  final AppThemeMode themeMode;

  String get effectiveBaseUrl {
    final trimmed = customBaseUrl.trim();
    if (provider == AiProvider.custom && trimmed.isNotEmpty) {
      return trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;
    }
    return provider.defaultBaseUrl;
  }

  String get effectiveTranscriptionModel {
    final trimmed = transcriptionModel.trim();
    return trimmed.isNotEmpty ? trimmed : provider.defaultTranscriptionModel;
  }

  String get effectiveSummaryModel {
    final trimmed = summaryModel.trim();
    return trimmed.isNotEmpty ? trimmed : provider.defaultSummaryModel;
  }

  bool get isConfigured {
    if (provider == AiProvider.custom) {
      return customBaseUrl.trim().isNotEmpty;
    }
    return apiKey.trim().isNotEmpty;
  }

  AppSettings copyWith({
    AiProvider? provider,
    String? apiKey,
    String? customBaseUrl,
    String? transcriptionModel,
    String? summaryModel,
    SummaryTemplate? defaultTemplate,
    bool? autoTranscribe,
    AppThemeMode? themeMode,
  }) {
    return AppSettings(
      provider: provider ?? this.provider,
      apiKey: apiKey ?? this.apiKey,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      transcriptionModel: transcriptionModel ?? this.transcriptionModel,
      summaryModel: summaryModel ?? this.summaryModel,
      defaultTemplate: defaultTemplate ?? this.defaultTemplate,
      autoTranscribe: autoTranscribe ?? this.autoTranscribe,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  Map<String, Object?> toJson() => {
    'provider': provider.id,
    'apiKey': apiKey,
    'customBaseUrl': customBaseUrl,
    'transcriptionModel': transcriptionModel,
    'summaryModel': summaryModel,
    'defaultTemplate': defaultTemplate.id,
    'autoTranscribe': autoTranscribe,
    'themeMode': themeMode.id,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    return AppSettings(
      provider: AiProvider.fromId(json['provider'] as String?),
      apiKey: (json['apiKey'] as String?) ?? '',
      customBaseUrl: (json['customBaseUrl'] as String?) ?? '',
      transcriptionModel: (json['transcriptionModel'] as String?) ?? '',
      summaryModel: (json['summaryModel'] as String?) ?? '',
      defaultTemplate: SummaryTemplate.fromId(
        json['defaultTemplate'] as String?,
      ),
      autoTranscribe: json['autoTranscribe'] != false,
      themeMode: AppThemeMode.fromId(json['themeMode'] as String?),
    );
  }
}
