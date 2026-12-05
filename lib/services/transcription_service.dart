import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';

class TranscriptionException implements Exception {
  const TranscriptionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class TranscriptionResult {
  const TranscriptionResult({
    required this.transcript,
    required this.segments,
    this.suggestedTitle,
    this.summary,
  });

  final String transcript;
  final List<TranscriptSegment> segments;
  final String? suggestedTitle;
  final NoteSummary? summary;
}

class SummaryResult {
  const SummaryResult({required this.summary, this.suggestedTitle});

  final NoteSummary summary;
  final String? suggestedTitle;
}

class TranscriptionService {
  TranscriptionService({HttpClient? httpClient, this._baseUrlOverride})
    : _client = httpClient ?? HttpClient() {
    _client.connectionTimeout = const Duration(seconds: 25);
  }

  final HttpClient _client;
  final String? _baseUrlOverride;

  String _baseUrl(AppSettings settings) =>
      _baseUrlOverride ?? settings.effectiveBaseUrl;

  Future<TranscriptionResult> transcribeAndSummarize({
    required File audioFile,
    required AppSettings settings,
    required SummaryTemplate template,
    void Function(TranscriptionStatus status)? onStageChanged,
  }) async {
    if (!settings.isConfigured) {
      throw const TranscriptionException(
        'Add an API key in Settings to transcribe and summarize recordings.',
      );
    }
    if (!audioFile.existsSync()) {
      throw const TranscriptionException('Audio file is missing on disk.');
    }

    if (settings.provider == AiProvider.gemini) {
      onStageChanged?.call(TranscriptionStatus.transcribing);
      return _transcribeAndSummarizeGemini(
        audioFile: audioFile,
        settings: settings,
        template: template,
      );
    }

    onStageChanged?.call(TranscriptionStatus.transcribing);
    final raw = await _transcribeOpenAiCompatible(
      audioFile: audioFile,
      settings: settings,
    );

    if (raw.transcript.trim().isEmpty) {
      return TranscriptionResult(
        transcript: '',
        segments: raw.segments,
      );
    }

    onStageChanged?.call(TranscriptionStatus.summarizing);
    final summaryResult = await summarizeTranscript(
      transcript: raw.transcript,
      settings: settings,
      template: template,
    );

    return TranscriptionResult(
      transcript: raw.transcript,
      segments: raw.segments,
      suggestedTitle: summaryResult.suggestedTitle,
      summary: summaryResult.summary,
    );
  }

  Future<SummaryResult> summarizeTranscript({
    required String transcript,
    required AppSettings settings,
    required SummaryTemplate template,
  }) async {
    if (!settings.isConfigured) {
      throw const TranscriptionException(
        'Add an API key in Settings to generate summaries.',
      );
    }
    if (transcript.trim().isEmpty) {
      throw const TranscriptionException(
        'No transcript available to summarize.',
      );
    }

    if (settings.provider == AiProvider.gemini) {
      return _summarizeGemini(
        transcript: transcript,
        settings: settings,
        template: template,
      );
    }

    final uri = Uri.parse('${_baseUrl(settings)}/chat/completions');
    final payload = {
      'model': settings.effectiveSummaryModel,
      'temperature': 0.2,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': _summarySystemPrompt(template)},
        {'role': 'user', 'content': transcript},
      ],
    };

    final body = await _postJson(
      uri: uri,
      headers: _openAiAuthHeaders(settings),
      payload: payload,
    );
    final decoded = _decodeJsonMap(body);
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const TranscriptionException('Summary model returned no output.');
    }
    final first = choices.first;
    final message = first is Map ? first['message'] : null;
    final content = message is Map ? message['content']?.toString() : null;
    if (content == null || content.trim().isEmpty) {
      throw const TranscriptionException('Summary response was empty.');
    }
    return _parseSummaryJson(content, template);
  }

  Future<({String transcript, List<TranscriptSegment> segments})>
  _transcribeOpenAiCompatible({
    required File audioFile,
    required AppSettings settings,
  }) async {
    final isGrok = settings.provider == AiProvider.grok;
    final uri = Uri.parse(
      '${_baseUrl(settings)}${isGrok ? '/stt' : '/audio/transcriptions'}',
    );
    final boundary =
        '----GlassesRecorderBoundary${DateTime.now().microsecondsSinceEpoch}${math.Random().nextInt(99999)}';
    final fileBytes = await audioFile.readAsBytes();
    final fileName = audioFile.uri.pathSegments.last;

    final bodyBytes = BytesBuilder(copy: false);
    void addField(String name, String value) {
      bodyBytes.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$name"\r\n\r\n'
          '$value\r\n',
        ),
      );
    }

    addField('model', settings.effectiveTranscriptionModel);
    if (isGrok) {
      addField('format', 'true');
    } else {
      addField('response_format', 'verbose_json');
    }
    if (settings.provider == AiProvider.openAi) {
      addField('timestamp_granularities[]', 'segment');
    }

    bodyBytes.add(
      utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$fileName"\r\n'
        'Content-Type: audio/wav\r\n\r\n',
      ),
    );
    bodyBytes.add(fileBytes);
    bodyBytes.add(utf8.encode('\r\n--$boundary--\r\n'));

    final payload = bodyBytes.takeBytes();
    final request = await _client.postUrl(uri);
    _openAiAuthHeaders(settings).forEach(request.headers.set);
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'multipart/form-data; boundary=$boundary',
    );
    request.contentLength = payload.length;
    request.add(payload);

    final response = await request.close().timeout(const Duration(minutes: 3));
    final responseText = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TranscriptionException(
        _extractApiError(response.statusCode, responseText),
      );
    }

    final decoded = _decodeJsonMap(responseText);
    final text = (decoded['text'] as String?)?.trim() ?? '';
    final segments = <TranscriptSegment>[];
    final rawSegments = decoded[isGrok ? 'words' : 'segments'];
    if (rawSegments is List) {
      for (final item in rawSegments) {
        if (item is Map) {
          final seg = TranscriptSegment(
            startSeconds: (item['start'] as num?)?.toDouble() ?? 0,
            endSeconds: (item['end'] as num?)?.toDouble() ?? 0,
            text: (item['text'] as String?)?.trim() ?? '',
          );
          if (seg.text.isNotEmpty) segments.add(seg);
        }
      }
    }
    return (transcript: text, segments: segments);
  }

  Future<TranscriptionResult> _transcribeAndSummarizeGemini({
    required File audioFile,
    required AppSettings settings,
    required SummaryTemplate template,
  }) async {
    final model = settings.effectiveTranscriptionModel;
    final uri = Uri.parse(
      '${settings.effectiveBaseUrl}/models/$model:generateContent'
      '?key=${Uri.encodeQueryComponent(settings.apiKey.trim())}',
    );
    final audioBase64 = base64Encode(await audioFile.readAsBytes());

    final prompt = '''
Transcribe the attached audio accurately and produce a structured ${template.label} note.
Return ONLY valid JSON with this exact schema:
{
  "title": "Short 3-6 word descriptive title",
  "transcript": "Complete verbatim transcript",
  "segments": [{"start": 0.0, "end": 5.0, "text": "Segment text"}],
  "overview": "2-3 sentence executive summary",
  "keyPoints": ["Concise takeaway 1", "Concise takeaway 2"],
  "actionItems": ["Concrete next step if mentioned"]
}
Style focus: ${template.description}
If there is no speech, return empty strings and empty arrays.
''';

    final body = await _postJson(
      uri: uri,
      headers: const {},
      payload: {
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {'mime_type': 'audio/wav', 'data': audioBase64},
              },
            ],
          },
        ],
        'generationConfig': {
          'temperature': 0.2,
          'responseMimeType': 'application/json',
        },
      },
    );

    final text = _extractGeminiText(body);
    final parsed = _parseLooseJsonObject(text);
    final transcript = (parsed['transcript'] as String?)?.trim() ?? '';
    final segments = <TranscriptSegment>[];
    final rawSegments = parsed['segments'];
    if (rawSegments is List) {
      for (final item in rawSegments) {
        if (item is Map) {
          final seg = TranscriptSegment.fromJson(item.cast<String, Object?>());
          if (seg.text.isNotEmpty) segments.add(seg);
        }
      }
    }
    final summaryParsed = _summaryFromMap(parsed, template);
    return TranscriptionResult(
      transcript: transcript,
      segments: segments,
      suggestedTitle: summaryParsed.suggestedTitle,
      summary: summaryParsed.summary.overview.isNotEmpty
          ? summaryParsed.summary
          : null,
    );
  }

  Future<SummaryResult> _summarizeGemini({
    required String transcript,
    required AppSettings settings,
    required SummaryTemplate template,
  }) async {
    final model = settings.effectiveSummaryModel;
    final uri = Uri.parse(
      '${settings.effectiveBaseUrl}/models/$model:generateContent'
      '?key=${Uri.encodeQueryComponent(settings.apiKey.trim())}',
    );
    final body = await _postJson(
      uri: uri,
      headers: const {},
      payload: {
        'contents': [
          {
            'parts': [
              {'text': '${_summarySystemPrompt(template)}\n\nTranscript:\n$transcript'},
            ],
          },
        ],
        'generationConfig': {
          'temperature': 0.2,
          'responseMimeType': 'application/json',
        },
      },
    );
    return _parseSummaryJson(_extractGeminiText(body), template);
  }

  Future<String> _postJson({
    required Uri uri,
    required Map<String, String> headers,
    required Map<String, Object?> payload,
  }) async {
    final request = await _client.postUrl(uri);
    headers.forEach(request.headers.set);
    request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    final bytes = utf8.encode(jsonEncode(payload));
    request.contentLength = bytes.length;
    request.add(bytes);
    final response = await request.close().timeout(const Duration(minutes: 2));
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TranscriptionException(_extractApiError(response.statusCode, text));
    }
    return text;
  }

  Map<String, String> _openAiAuthHeaders(AppSettings settings) {
    final key = settings.apiKey.trim();
    if (key.isEmpty) return const {};
    return {HttpHeaders.authorizationHeader: 'Bearer $key'};
  }

  String _extractGeminiText(String responseText) {
    final decoded = _decodeJsonMap(responseText);
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const TranscriptionException('Gemini returned no candidates.');
    }
    final content = candidates.first is Map
        ? (candidates.first as Map)['content']
        : null;
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List || parts.isEmpty) {
      throw const TranscriptionException('Gemini returned an empty response.');
    }
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map && part['text'] is String) {
        buffer.write(part['text']);
      }
    }
    final out = buffer.toString().trim();
    if (out.isEmpty) {
      throw const TranscriptionException('Gemini returned empty text.');
    }
    return out;
  }

  String _summarySystemPrompt(SummaryTemplate template) {
    return '''
You are an executive note-taking assistant turning wearable voice recordings into crisp, Plaud-style notes.
Template: ${template.label} — ${template.description}
Respond with ONLY a valid JSON object matching this exact schema:
{
  "title": "Short 3-6 word descriptive title (no quotes, no trailing period)",
  "overview": "2-3 sentence summary capturing the core point clearly",
  "keyPoints": ["Concise takeaway 1", "Concise takeaway 2", "Concise takeaway 3"],
  "actionItems": ["Specific next step or follow-up (empty array if none)"]
}
Keep writing tight, direct, and grounded strictly in the transcript.
''';
  }

  SummaryResult _parseSummaryJson(String raw, SummaryTemplate template) {
    final map = _parseLooseJsonObject(raw);
    return _summaryFromMap(map, template);
  }

  SummaryResult _summaryFromMap(
    Map<String, Object?> map,
    SummaryTemplate template,
  ) {
    final rawTitle = (map['title'] as String?)?.trim();
    final overview = (map['overview'] as String?)?.trim() ?? '';
    final keyPoints = <String>[];
    final rawPoints = map['keyPoints'];
    if (rawPoints is List) {
      for (final item in rawPoints) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) keyPoints.add(s);
      }
    }
    final actionItems = <ActionItem>[];
    final rawActions = map['actionItems'];
    if (rawActions is List) {
      for (final item in rawActions) {
        final parsed = ActionItem.fromJson(item);
        if (parsed.text.isNotEmpty) actionItems.add(parsed);
      }
    }
    return SummaryResult(
      suggestedTitle: (rawTitle != null && rawTitle.isNotEmpty)
          ? rawTitle
          : null,
      summary: NoteSummary(
        overview: overview,
        keyPoints: keyPoints,
        actionItems: actionItems,
        template: template,
        generatedAt: DateTime.now(),
      ),
    );
  }

  Map<String, Object?> _decodeJsonMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return decoded.cast<String, Object?>();
    } catch (_) {
      // Handled below.
    }
    throw const TranscriptionException('Received an invalid JSON response.');
  }

  Map<String, Object?> _parseLooseJsonObject(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('```')) {
      trimmed = trimmed
          .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start != -1 && end > start) {
      trimmed = trimmed.substring(start, end + 1);
    }
    return _decodeJsonMap(trimmed);
  }

  String _extractApiError(int statusCode, String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) {
          return 'API error ($statusCode): ${err['message']}';
        }
        if (err is String && err.isNotEmpty) {
          return 'API error ($statusCode): $err';
        }
      }
    } catch (_) {
      // Fall back to status code message.
    }
    return 'API request failed with HTTP $statusCode.';
  }

  void dispose() {
    _client.close();
  }
}
