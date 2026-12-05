import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';
import 'package:glasses_recorder/services/transcription_service.dart';

void main() {
  test('builds Grok STT request and parses word timestamps', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <HttpRequest>[];
    final serverDone = server.listen((request) async {
      requests.add(request);
      final body = await utf8.decoder.bind(request).join();
      if (request.uri.path == '/stt') {
        expect(request.method, 'POST');
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer test-key',
        );
        expect(request.headers.contentType?.mimeType, 'multipart/form-data');
        expect(body, contains('name="model"\r\n\r\ngrok-voice-transcribe-2.0'));
        expect(body, isNot(contains('name="format"')));
        expect(body, isNot(contains('name="language"')));
        expect(body, contains('name="file"; filename="sample.wav"'));
        expect(
          body,
          endsWith(
            '\u0001\u0002\u0003\r\n--${request.headers.contentType!.parameters['boundary']}--\r\n',
          ),
        );
        request.response.write(
          jsonEncode({
            'text': 'Hello there.',
            'words': [
              {'start': 0.2, 'end': 0.6, 'text': 'Hello'},
              {'start': 0.7, 'end': 1.1, 'text': 'there.'},
            ],
          }),
        );
      } else {
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '{"title":"Hello There","overview":"A greeting.","keyPoints":[],"actionItems":[]}',
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });
    final audio = await Directory.systemTemp.createTemp('grok_test');
    final file = File('${audio.path}/sample.wav')..writeAsBytesSync([1, 2, 3]);
    final service = TranscriptionService(
      baseUrlOverride: 'http://${server.address.address}:${server.port}',
    );

    try {
      final result = await service.transcribeAndSummarize(
        audioFile: file,
        settings: const AppSettings(
          provider: AiProvider.grok,
          apiKey: 'test-key',
        ),
        template: SummaryTemplate.smartNote,
      );

      expect(requests.map((request) => request.uri.path), [
        '/stt',
        '/chat/completions',
      ]);
      expect(result.transcript, 'Hello there.');
      expect(result.segments, [
        isA<TranscriptSegment>()
            .having((segment) => segment.startSeconds, 'start', 0.2)
            .having((segment) => segment.endSeconds, 'end', 0.6)
            .having((segment) => segment.text, 'text', 'Hello'),
        isA<TranscriptSegment>().having(
          (segment) => segment.text,
          'text',
          'there.',
        ),
      ]);
    } finally {
      service.dispose();
      await server.close(force: true);
      await serverDone.cancel();
      await audio.delete(recursive: true);
    }
  });
}
