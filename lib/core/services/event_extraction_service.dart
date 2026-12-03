import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:limitless_app/config/keys.dart';
import 'package:limitless_app/models/calendar_event_model.dart';

/// An event found in a transcript, waiting for the user to confirm it.
class DetectedEvent {
  final CalendarEvent event;

  /// False when the transcript gave a day but no time, so the time is a guess.
  final bool timeWasStated;

  /// 'llm' or 'regex' (the fallback used when the model call fails).
  final String source;

  const DetectedEvent({
    required this.event,
    required this.timeWasStated,
    required this.source,
  });
}

/// Finds a calendar event in a meeting transcript.
///
/// GPT-4o returns a JSON object; the app, not the model, decides whether
/// it is a usable event (see [parseEventJson]). If the model call fails,
/// a simple regex is used instead, so the feature degrades instead of breaking.
/// Nothing is written to the calendar here: the caller asks the user first.
class EventExtractionService {
  EventExtractionService({http.Client? client, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  final http.Client _client;
  final DateTime Function() _clock;

  static const _timeout = Duration(seconds: 20);

  Future<DetectedEvent?> extract(String transcript) async {
    final now = _clock();
    if (transcript.trim().isEmpty) return null;

    try {
      final json = await _callModel(transcript, now);
      return parseEventJson(json, now: now, transcript: transcript);
    } catch (e) {
      developer.log('LLM event extraction failed, using regex fallback: $e',
          name: 'EventExtractionService');
      return regexFallback(transcript, now: now);
    }
  }

  Future<Map<String, dynamic>> _callModel(String transcript, DateTime now) async {
    final url =
        '${AzureConfig.endpoint}/openai/deployments/${AzureConfig.gptDeploymentName}'
        '/chat/completions?api-version=2024-02-01';

    final response = await _client
        .post(
          Uri.parse(url),
          headers: {
            'Content-Type': 'application/json',
            'api-key': AzureConfig.apiKey,
          },
          body: jsonEncode({
            'messages': [
              {'role': 'system', 'content': buildSystemPrompt(now)},
              {'role': 'user', 'content': transcript},
            ],
            'response_format': {'type': 'json_object'},
            'temperature': 0,
            'max_tokens': 300,
          }),
        )
        .timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('Azure chat error ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes));
    final content = data['choices'][0]['message']['content'] as String;
    final decoded = jsonDecode(content);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Model did not return a JSON object');
    }
    return decoded;
  }
}

/// The instructions sent to the model. Today's date, weekday and UTC offset
/// are included so that "tomorrow" or "next Friday" can be resolved.
String buildSystemPrompt(DateTime now) {
  final today = DateFormat('yyyy-MM-dd (EEEE)').format(now);
  final time = DateFormat('HH:mm').format(now);
  final offset = _formatOffset(now.timeZoneOffset);

  return '''
You extract a single future calendar event from a meeting transcript.
Today is $today, the local time is $time, the user's UTC offset is $offset.

Return a JSON object with exactly these keys:
{
  "has_event": true or false,
  "title": "short event title, max 60 characters",
  "start_time": "yyyy-MM-ddTHH:mm:ss in the user's local time, no offset",
  "end_time": "yyyy-MM-ddTHH:mm:ss in the user's local time, no offset",
  "time_was_stated": true or false
}

Rules:
- Only report an event that is planned for the future (a meeting, call, deadline, appointment).
  Things that already happened are not events.
- Resolve relative dates ("tomorrow", "next Friday") from today's date.
- If no end time is stated, end_time is one hour after start_time.
- If a day is stated but no time, use 09:00 and set time_was_stated to false.
- If there are several events, return the first one that is mentioned.
- If there is no event, return {"has_event": false}.
''';
}

/// Turns the model's JSON into an event, or null if it is not usable.
/// The model's output is treated as untrusted: every field is checked here.
DetectedEvent? parseEventJson(
  Map<String, dynamic> json, {
  required DateTime now,
  required String transcript,
}) {
  if (json['has_event'] != true) return null;

  final start = _parseLocal(json['start_time']);
  if (start == null) return null;

  // Reject dates the model got clearly wrong.
  if (start.isBefore(now.subtract(const Duration(hours: 1)))) return null;
  if (start.isAfter(now.add(const Duration(days: 366)))) return null;

  var end = _parseLocal(json['end_time']);
  if (end == null || !end.isAfter(start)) {
    end = start.add(const Duration(hours: 1));
  }

  var title = (json['title'] is String) ? (json['title'] as String).trim() : '';
  if (title.isEmpty) title = 'Meeting';
  if (title.length > 60) title = '${title.substring(0, 57)}...';

  return DetectedEvent(
    event: CalendarEvent(
      title: title,
      description: 'Detected from a FocusMate recording:\n"$transcript"',
      startTime: start,
      endTime: end,
    ),
    timeWasStated: json['time_was_stated'] != false,
    source: 'llm',
  );
}

/// Fallback when the model is unreachable: looks for "meeting" plus a weekday
/// or a "month day" date. The time cannot be read this way, so it is a guess.
DetectedEvent? regexFallback(String text, {required DateTime now}) {
  final lower = text.toLowerCase();
  if (!lower.contains('meeting')) return null;

  DateTime? date;

  final dayMatch = RegExp(
    r'(next\s+)?(?:on\s+)?(monday|tuesday|wednesday|thursday|friday|saturday|sunday)',
  ).firstMatch(lower);
  if (dayMatch != null) {
    const days = {
      'monday': DateTime.monday,
      'tuesday': DateTime.tuesday,
      'wednesday': DateTime.wednesday,
      'thursday': DateTime.thursday,
      'friday': DateTime.friday,
      'saturday': DateTime.saturday,
      'sunday': DateTime.sunday,
    };
    var diff = days[dayMatch.group(2)]! - now.weekday;
    if (diff <= 0) diff += 7;
    if (dayMatch.group(1) != null) diff += 7;
    date = DateTime(now.year, now.month, now.day + diff);
  } else {
    final dateMatch = RegExp(
      r'(january|february|march|april|may|june|july|august|september|october|november|december)\s+(\d{1,2})(?:st|nd|rd|th)?',
    ).firstMatch(lower);
    if (dateMatch != null) {
      const months = [
        'january', 'february', 'march', 'april', 'may', 'june', 'july',
        'august', 'september', 'october', 'november', 'december',
      ];
      final month = months.indexOf(dateMatch.group(1)!) + 1;
      final day = int.parse(dateMatch.group(2)!);
      var candidate = DateTime(now.year, month, day);
      if (candidate.isBefore(DateTime(now.year, now.month, now.day))) {
        candidate = DateTime(now.year + 1, month, day);
      }
      // Reject impossible dates such as "february 31" (DateTime rolls them over).
      if (candidate.month == month && candidate.day == day) date = candidate;
    }
  }

  if (date == null) return null;

  final start = DateTime(date.year, date.month, date.day, 9);
  return DetectedEvent(
    event: CalendarEvent(
      title: 'Meeting',
      description: 'Detected from a FocusMate recording:\n"$text"',
      startTime: start,
      endTime: start.add(const Duration(hours: 1)),
    ),
    timeWasStated: false,
    source: 'regex',
  );
}

/// Parses "yyyy-MM-ddTHH:mm:ss" as local time. A value with an offset or
/// a trailing Z is converted to local time.
DateTime? _parseLocal(Object? value) {
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value.trim());
  if (parsed == null) return null;
  return parsed.isUtc ? parsed.toLocal() : parsed;
}

String _formatOffset(Duration offset) {
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final h = abs.inHours.toString().padLeft(2, '0');
  final m = (abs.inMinutes % 60).toString().padLeft(2, '0');
  return '$sign$h:$m';
}
