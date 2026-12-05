import 'dart:io';

import 'package:glasses_recorder/wav_writer.dart';

enum SummaryTemplate {
  smartNote(
    id: 'smart_note',
    label: 'Smart Note',
    description: 'Balanced overview, key takeaways, and action items.',
  ),
  meeting(
    id: 'meeting',
    label: 'Meeting',
    description: 'Decisions, discussion points, and follow-up owners.',
  ),
  quickBullets(
    id: 'quick_bullets',
    label: 'Quick Bullets',
    description: 'Crisp, scannable bullet points for fast review.',
  ),
  journal(
    id: 'journal',
    label: 'Voice Memo',
    description: 'Personal reflections, ideas, and next thoughts.',
  );

  const SummaryTemplate({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;

  static SummaryTemplate fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return SummaryTemplate.smartNote;
  }
}

enum TranscriptionStatus {
  none,
  transcribing,
  summarizing,
  ready,
  error;

  static TranscriptionStatus fromName(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return TranscriptionStatus.none;
  }
}

class TranscriptSegment {
  const TranscriptSegment({
    required this.startSeconds,
    required this.endSeconds,
    required this.text,
  });

  final double startSeconds;
  final double endSeconds;
  final String text;

  Duration get start => Duration(milliseconds: (startSeconds * 1000).round());

  Map<String, Object?> toJson() => {
    'start': startSeconds,
    'end': endSeconds,
    'text': text,
  };

  factory TranscriptSegment.fromJson(Map<String, Object?> json) {
    return TranscriptSegment(
      startSeconds: (json['start'] as num?)?.toDouble() ?? 0,
      endSeconds: (json['end'] as num?)?.toDouble() ?? 0,
      text: (json['text'] as String?)?.trim() ?? '',
    );
  }
}

class ActionItem {
  const ActionItem({required this.text, this.completed = false});

  final String text;
  final bool completed;

  ActionItem copyWith({String? text, bool? completed}) {
    return ActionItem(
      text: text ?? this.text,
      completed: completed ?? this.completed,
    );
  }

  Map<String, Object?> toJson() => {'text': text, 'completed': completed};

  factory ActionItem.fromJson(Object? raw) {
    if (raw is String) return ActionItem(text: raw.trim());
    if (raw is Map) {
      return ActionItem(
        text: (raw['text'] as String?)?.trim() ?? '',
        completed: raw['completed'] == true,
      );
    }
    return const ActionItem(text: '');
  }
}

class NoteSummary {
  const NoteSummary({
    required this.overview,
    required this.keyPoints,
    required this.actionItems,
    required this.template,
    required this.generatedAt,
  });

  final String overview;
  final List<String> keyPoints;
  final List<ActionItem> actionItems;
  final SummaryTemplate template;
  final DateTime generatedAt;

  NoteSummary copyWith({
    String? overview,
    List<String>? keyPoints,
    List<ActionItem>? actionItems,
    SummaryTemplate? template,
    DateTime? generatedAt,
  }) {
    return NoteSummary(
      overview: overview ?? this.overview,
      keyPoints: keyPoints ?? this.keyPoints,
      actionItems: actionItems ?? this.actionItems,
      template: template ?? this.template,
      generatedAt: generatedAt ?? this.generatedAt,
    );
  }

  Map<String, Object?> toJson() => {
    'overview': overview,
    'keyPoints': keyPoints,
    'actionItems': [for (final item in actionItems) item.toJson()],
    'template': template.id,
    'generatedAt': generatedAt.toIso8601String(),
  };

  factory NoteSummary.fromJson(Map<String, Object?> json) {
    final points = <String>[];
    final rawPoints = json['keyPoints'];
    if (rawPoints is List) {
      for (final item in rawPoints) {
        final text = item?.toString().trim() ?? '';
        if (text.isNotEmpty) points.add(text);
      }
    }

    final actions = <ActionItem>[];
    final rawActions = json['actionItems'];
    if (rawActions is List) {
      for (final item in rawActions) {
        final parsed = ActionItem.fromJson(item);
        if (parsed.text.isNotEmpty) actions.add(parsed);
      }
    }

    return NoteSummary(
      overview: (json['overview'] as String?)?.trim() ?? '',
      keyPoints: points,
      actionItems: actions,
      template: SummaryTemplate.fromId(json['template'] as String?),
      generatedAt:
          DateTime.tryParse((json['generatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

class RecordingNote {
  const RecordingNote({
    required this.file,
    required this.bytes,
    required this.createdAt,
    required this.title,
    this.waveform = const [],
    this.transcript,
    this.segments = const [],
    this.summary,
    this.status = TranscriptionStatus.none,
    this.errorMessage,
    this.userNotes = '',
    this.isSample = false,
  });

  final File file;
  final int bytes;
  final DateTime createdAt;
  final String title;
  final List<double> waveform;
  final String? transcript;
  final List<TranscriptSegment> segments;
  final NoteSummary? summary;
  final TranscriptionStatus status;
  final String? errorMessage;
  final String userNotes;
  final bool isSample;

  String get id => file.path;
  String get fileName => file.uri.pathSegments.last;

  bool get hasTranscript => (transcript ?? '').trim().isNotEmpty;
  bool get hasSummary => summary != null && summary!.overview.isNotEmpty;
  bool get isProcessing =>
      status == TranscriptionStatus.transcribing ||
      status == TranscriptionStatus.summarizing;

  Duration get duration {
    final pcm = bytes - wavHeaderBytes;
    if (pcm <= 0) return Duration.zero;
    final samples = pcm ~/ (wavChannels * (wavBitsPerSample ~/ 8));
    return Duration(microseconds: (samples * 1000000) ~/ wavSampleRate);
  }

  String? get previewSnippet {
    if (hasSummary) return summary!.overview;
    if (hasTranscript) return transcript!.trim();
    if (userNotes.trim().isNotEmpty) return userNotes.trim();
    return null;
  }

  String toMarkdown() {
    final buffer = StringBuffer()..writeln('# $title');
    if (hasSummary) {
      buffer
        ..writeln()
        ..writeln('## Summary (${summary!.template.label})')
        ..writeln(summary!.overview);
      if (summary!.keyPoints.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln('## Key Takeaways');
        for (final point in summary!.keyPoints) {
          buffer.writeln('- $point');
        }
      }
      if (summary!.actionItems.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln('## Action Items');
        for (final item in summary!.actionItems) {
          final box = item.completed ? 'x' : ' ';
          buffer.writeln('- [$box] ${item.text}');
        }
      }
    }
    if (userNotes.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('## Notes')
        ..writeln(userNotes.trim());
    }
    if (hasTranscript) {
      buffer
        ..writeln()
        ..writeln('## Transcript')
        ..writeln(transcript!.trim());
    }
    return buffer.toString().trim();
  }

  RecordingNote copyWith({
    File? file,
    int? bytes,
    DateTime? createdAt,
    String? title,
    List<double>? waveform,
    String? transcript,
    bool clearTranscript = false,
    List<TranscriptSegment>? segments,
    NoteSummary? summary,
    bool clearSummary = false,
    TranscriptionStatus? status,
    String? errorMessage,
    bool clearError = false,
    String? userNotes,
    bool? isSample,
  }) {
    return RecordingNote(
      file: file ?? this.file,
      bytes: bytes ?? this.bytes,
      createdAt: createdAt ?? this.createdAt,
      title: title ?? this.title,
      waveform: waveform ?? this.waveform,
      transcript: clearTranscript ? null : (transcript ?? this.transcript),
      segments: segments ?? this.segments,
      summary: clearSummary ? null : (summary ?? this.summary),
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      userNotes: userNotes ?? this.userNotes,
      isSample: isSample ?? this.isSample,
    );
  }

  Map<String, Object?> toSidecarJson() => {
    'version': 1,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'waveform': waveform,
    'transcript': transcript,
    'segments': [for (final s in segments) s.toJson()],
    'summary': summary?.toJson(),
    'status': status.name,
    'errorMessage': errorMessage,
    'userNotes': userNotes,
    'isSample': isSample,
  };

  static String defaultTitleFor(DateTime createdAt) {
    final hour = createdAt.hour;
    final periodLabel = switch (hour) {
      >= 5 && < 12 => 'Morning Note',
      >= 12 && < 17 => 'Afternoon Note',
      >= 17 && < 21 => 'Evening Note',
      _ => 'Late Night Note',
    };
    return periodLabel;
  }

  static RecordingNote fromFileAndSidecar(
    File file,
    int bytes,
    Map<String, Object?>? json,
  ) {
    final fallbackDate = _parseDateFromFileName(file) ?? file.lastModifiedSync();
    if (json == null) {
      return RecordingNote(
        file: file,
        bytes: bytes,
        createdAt: fallbackDate,
        title: defaultTitleFor(fallbackDate),
      );
    }

    final createdAt =
        DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? fallbackDate;
    final waveform = <double>[];
    final rawWave = json['waveform'];
    if (rawWave is List) {
      for (final value in rawWave) {
        if (value is num) waveform.add(value.toDouble().clamp(0.0, 1.0));
      }
    }

    final segments = <TranscriptSegment>[];
    final rawSegments = json['segments'];
    if (rawSegments is List) {
      for (final item in rawSegments) {
        if (item is Map) {
          final parsed = TranscriptSegment.fromJson(
            item.cast<String, Object?>(),
          );
          if (parsed.text.isNotEmpty) segments.add(parsed);
        }
      }
    }

    NoteSummary? summary;
    final rawSummary = json['summary'];
    if (rawSummary is Map) {
      summary = NoteSummary.fromJson(rawSummary.cast<String, Object?>());
    }

    var status = TranscriptionStatus.fromName(json['status'] as String?);
    // Recover cleanly if the app closed mid-request.
    if (status == TranscriptionStatus.transcribing ||
        status == TranscriptionStatus.summarizing) {
      status = (json['transcript'] as String?)?.trim().isNotEmpty == true
          ? TranscriptionStatus.ready
          : TranscriptionStatus.none;
    }

    final title = (json['title'] as String?)?.trim();
    return RecordingNote(
      file: file,
      bytes: bytes,
      createdAt: createdAt,
      title: (title != null && title.isNotEmpty)
          ? title
          : defaultTitleFor(createdAt),
      waveform: waveform,
      transcript: json['transcript'] as String?,
      segments: segments,
      summary: summary,
      status: status,
      errorMessage: json['errorMessage'] as String?,
      userNotes: (json['userNotes'] as String?) ?? '',
      isSample: json['isSample'] == true,
    );
  }

  static DateTime? _parseDateFromFileName(File file) {
    final name = file.uri.pathSegments.last;
    // Matches glasses-2026-12-03T23-10-00.123456.wav
    final match = RegExp(
      r'glasses-(\d{4}-\d{2}-\d{2})T(\d{2})-(\d{2})-(\d{2})',
    ).firstMatch(name);
    if (match == null) return null;
    final iso = '${match.group(1)}T${match.group(2)}:${match.group(3)}:${match.group(4)}';
    return DateTime.tryParse(iso);
  }
}
