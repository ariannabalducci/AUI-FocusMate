import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:limitless_app/config/keys.dart';
import 'package:http_parser/http_parser.dart';

class OpenAIService {
  
  Future<String> transcribeAudioBytes(Uint8List audioBytes, String filename) async {
    final url = "${AzureConfig.endpoint}/openai/deployments/${AzureConfig.whisperDeploymentName}/audio/transcriptions?api-version=2024-06-01";

    try {
      final request = http.MultipartRequest("POST", Uri.parse(url));
      
      request.headers['api-key'] = AzureConfig.apiKey;
      request.fields['language'] = 'en'; 

      request.files.add(http.MultipartFile.fromBytes(
        'file', 
        audioBytes,
        filename: filename, 
        contentType: MediaType('audio', 'webm'), 
      ));

      final response = await request.send();
      final responseBody = await response.stream.bytesToString();

      if (response.statusCode == 200) {
        final jsonResponse = jsonDecode(responseBody);
        return jsonResponse['text'];
      } else {
        throw Exception("Error Azure Whisper: $responseBody");
      }
    } catch (e) {
      print("Error Audio: $e");
      rethrow;
    }
  }

  Future<String> getChatResponse(String userMessage, {String? contextData}) async {
    final url = "${AzureConfig.endpoint}/openai/deployments/${AzureConfig.gptDeploymentName}/chat/completions?api-version=2024-02-01";
    
    String systemInstruction = "Sei un assistente AI utile e conciso per un team.";
    
    if (contextData != null && contextData.isNotEmpty) {
      systemInstruction += """
      
      Hai accesso alla 'MEMORIA DEI MEETING' dell'utente qui sotto. 
      Usa queste informazioni per rispondere alle domande dell'utente.
      Se la risposta non è nei meeting, usa la tua conoscenza generale ma specificalo.
      
      --- MEMORIA MEETING START ---
      $contextData
      --- MEMORIA MEETING END ---
      """;
    }

    try {
      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'api-key': AzureConfig.apiKey,
        },
        body: jsonEncode({
          "messages": [
            {
              "role": "system", 
              "content": systemInstruction 
            },
            {
              "role": "user", 
              "content": userMessage
            }
          ],
          "max_tokens": 500, 
          "temperature": 0.7,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['choices'][0]['message']['content'];
      } else {
        throw Exception("Errore Azure Chat: ${response.body}");
      }
    } catch (e) {
      print("Errore Chat: $e");
      return "Non riesco a connettermi al servizio AI.";
    }
  }
}
