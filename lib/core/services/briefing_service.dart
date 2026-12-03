import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:limitless_app/config/keys.dart';

class BriefingService {
  Future<String> getBriefingAudio(String text) async {
    final url = Uri.parse(
        'https://api.elevenlabs.io/v1/text-to-speech/${ElevenLabsConfig.voiceId}');

    final response = await http.post(
      url,
      headers: {
        'Accept': 'audio/mpeg',
        'xi-api-key': ElevenLabsConfig.apiKey,
        'Content-Type': 'application/json',
      },
      // jsonEncode escapes quotes and newlines in the briefing text.
      body: jsonEncode({'text': text, 'model_id': 'eleven_multilingual_v2'}),
    );

    if (response.statusCode == 200) {
      final bytes = response.bodyBytes;
      final file = File('${(await getTemporaryDirectory()).path}/briefing.mp3');
      await file.writeAsBytes(bytes);
      return file.path;
    } else {
      throw Exception('Errore ElevenLabs: ${response.body}');
    }
  }
}
