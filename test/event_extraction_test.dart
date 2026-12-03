import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:limitless_app/core/services/event_extraction_service.dart';

void main() {
  // Thursday 3 December 2026, 15:00 local time.
  final now = DateTime(2026, 12, 3, 15);
  const transcript = 'Let us have a meeting with the design team on Friday at 2pm.';

  group('parseEventJson', () {
    test('accepts a valid event', () {
      final d = parseEventJson({
        'has_event': true,
        'title': 'Design review',
        'start_time': '2026-12-05T14:00:00',
        'end_time': '2026-12-05T15:30:00',
        'time_was_stated': true,
      }, now: now, transcript: transcript)!;

      expect(d.event.title, 'Design review');
      expect(d.event.startTime, DateTime(2026, 12, 5, 14));
      expect(d.event.endTime, DateTime(2026, 12, 5, 15, 30));
      expect(d.timeWasStated, isTrue);
      expect(d.source, 'llm');
    });

    test('returns null when there is no event', () {
      expect(parseEventJson({'has_event': false}, now: now, transcript: transcript), isNull);
      expect(parseEventJson({}, now: now, transcript: transcript), isNull);
    });

    test('rejects a missing or malformed start time', () {
      expect(parseEventJson({'has_event': true, 'title': 'x'}, now: now, transcript: transcript), isNull);
      expect(
        parseEventJson({'has_event': true, 'start_time': 'next friday'}, now: now, transcript: transcript),
        isNull,
      );
    });

    test('rejects dates in the past or more than a year ahead', () {
      expect(
        parseEventJson({'has_event': true, 'start_time': '2026-11-30T10:00:00'}, now: now, transcript: transcript),
        isNull,
      );
      expect(
        parseEventJson({'has_event': true, 'start_time': '2028-01-10T10:00:00'}, now: now, transcript: transcript),
        isNull,
      );
    });

    test('defaults to one hour when the end is missing or before the start', () {
      final missing = parseEventJson(
        {'has_event': true, 'start_time': '2026-12-05T14:00:00'},
        now: now,
        transcript: transcript,
      )!;
      expect(missing.event.endTime, DateTime(2026, 12, 5, 15));

      final backwards = parseEventJson(
        {'has_event': true, 'start_time': '2026-12-05T14:00:00', 'end_time': '2026-12-05T13:00:00'},
        now: now,
        transcript: transcript,
      )!;
      expect(backwards.event.endTime, DateTime(2026, 12, 5, 15));
    });

    test('fills in an empty title and shortens a long one', () {
      final empty = parseEventJson(
        {'has_event': true, 'title': '  ', 'start_time': '2026-12-05T14:00:00'},
        now: now,
        transcript: transcript,
      )!;
      expect(empty.event.title, 'Meeting');

      final long = parseEventJson(
        {'has_event': true, 'title': 'a' * 100, 'start_time': '2026-12-05T14:00:00'},
        now: now,
        transcript: transcript,
      )!;
      expect(long.event.title.length, 60);
    });

    test('flags a guessed time', () {
      final d = parseEventJson(
        {'has_event': true, 'start_time': '2026-12-05T09:00:00', 'time_was_stated': false},
        now: now,
        transcript: transcript,
      )!;
      expect(d.timeWasStated, isFalse);
    });
  });

  group('regexFallback', () {
    test('finds a weekday', () {
      final d = regexFallback('Meeting on friday', now: now)!;
      expect(d.event.startTime, DateTime(2026, 12, 4, 9));
      expect(d.timeWasStated, isFalse);
      expect(d.source, 'regex');
    });

    test('"next" adds a week, and today means next week', () {
      expect(regexFallback('meeting next friday', now: now)!.event.startTime, DateTime(2026, 12, 11, 9));
      expect(regexFallback('meeting on thursday', now: now)!.event.startTime, DateTime(2026, 12, 10, 9));
    });

    test('finds a month and day, rolling over to next year', () {
      expect(regexFallback('meeting on december 10th', now: now)!.event.startTime, DateTime(2026, 12, 10, 9));
      expect(regexFallback('meeting on january 5', now: now)!.event.startTime, DateTime(2027, 1, 5, 9));
    });

    test('ignores impossible dates and text without "meeting"', () {
      expect(regexFallback('meeting on february 31', now: now), isNull);
      expect(regexFallback('call on friday', now: now), isNull);
    });
  });

  group('EventExtractionService', () {
    test('sends JSON mode and today\'s date, and parses the reply', () async {
      late Map<String, dynamic> sent;
      final client = MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        final content = jsonEncode({
          'has_event': true,
          'title': 'Design review',
          'start_time': '2026-12-04T14:00:00',
          'end_time': '2026-12-04T15:00:00',
          'time_was_stated': true,
        });
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': content}},
            ],
          }),
          200,
        );
      });

      final d = await EventExtractionService(client: client, clock: () => now).extract(transcript);

      expect(sent['response_format'], {'type': 'json_object'});
      expect(sent['temperature'], 0);
      expect((sent['messages'] as List).first['content'], contains('2026-12-03 (Thursday)'));
      expect(d!.source, 'llm');
      expect(d.event.startTime, DateTime(2026, 12, 4, 14));
    });

    test('falls back to the regex when the API fails', () async {
      final client = MockClient((_) async => http.Response('server error', 500));
      final d = await EventExtractionService(client: client, clock: () => now)
          .extract('We have a meeting on friday');
      expect(d!.source, 'regex');
    });

    test('falls back to the regex when the reply is not JSON', () async {
      final client = MockClient((_) async => http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': 'Sure! The meeting is on Friday.'}},
              ],
            }),
            200,
          ));
      final d = await EventExtractionService(client: client, clock: () => now)
          .extract('We have a meeting on friday');
      expect(d!.source, 'regex');
    });
  });
}
