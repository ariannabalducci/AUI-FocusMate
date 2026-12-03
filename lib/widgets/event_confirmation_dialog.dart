import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:limitless_app/core/services/event_extraction_service.dart';
import 'package:limitless_app/models/calendar_event_model.dart';

/// Shows an event found in a recording and lets the user fix the title,
/// day and time before it is added. Returns the event to add, or null if
/// the user skips it. Nothing reaches the calendar without this step.
Future<CalendarEvent?> showEventConfirmationDialog(
  BuildContext context,
  DetectedEvent detected,
) {
  return showDialog<CalendarEvent>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _EventConfirmationDialog(detected: detected),
  );
}

class _EventConfirmationDialog extends StatefulWidget {
  const _EventConfirmationDialog({required this.detected});

  final DetectedEvent detected;

  @override
  State<_EventConfirmationDialog> createState() => _EventConfirmationDialogState();
}

class _EventConfirmationDialogState extends State<_EventConfirmationDialog> {
  late final TextEditingController _title;
  late DateTime _start;
  late Duration _duration;

  @override
  void initState() {
    super.initState();
    final event = widget.detected.event;
    _title = TextEditingController(text: event.title);
    _start = event.startTime;
    _duration = event.duration;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 366)),
    );
    if (picked != null) {
      setState(() {
        _start = DateTime(picked.year, picked.month, picked.day, _start.hour, _start.minute);
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
    );
    if (picked != null) {
      setState(() {
        _start = DateTime(_start.year, _start.month, _start.day, picked.hour, picked.minute);
      });
    }
  }

  void _confirm() {
    final title = _title.text.trim().isEmpty ? 'Meeting' : _title.text.trim();
    final original = widget.detected.event;
    Navigator.of(context).pop(CalendarEvent(
      title: title,
      description: original.description,
      startTime: _start,
      endTime: _start.add(_duration),
      isAllDay: original.isAllDay,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final timeGuessed = !widget.detected.timeWasStated;

    return AlertDialog(
      title: const Text('Add this event?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(DateFormat('EEE d MMM').format(_start)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(DateFormat('HH:mm').format(_start)),
                ),
              ),
            ],
          ),
          if (timeGuessed) ...[
            const SizedBox(height: 12),
            Text(
              'No time was mentioned in the recording: please check it.',
              style: TextStyle(color: Colors.orange.shade800, fontSize: 13),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Skip'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('Add to calendar'),
        ),
      ],
    );
  }
}
