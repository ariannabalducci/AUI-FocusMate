<div align="center">

<img src="assets/images/logo.png" alt="FocusMate logo" width="140">

# FocusMate

**An AI meeting assistant that turns spoken conversations into transcripts, briefings and calendar events.**

![Flutter](https://img.shields.io/badge/Flutter-3.9-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.9-0175C2?logo=dart&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-PostgreSQL-3FCF8E?logo=supabase&logoColor=white)
![Azure OpenAI](https://img.shields.io/badge/Azure_OpenAI-GPT--4o_%7C_Whisper-0078D4)
![ElevenLabs](https://img.shields.io/badge/ElevenLabs-TTS-000000)

[Overview](#overview) · [Architecture](#architecture) · [Event detection](#event-detection) · [Setup](#setup) · [Limitations](#known-limitations) · [Authors](#authors)

</div>

---

## Overview

FocusMate is a cross-platform mobile application, built with Flutter, that records a meeting and processes it with a chain of AI services:

1. **Transcription.** The recording is transcribed with Whisper (Azure OpenAI).
2. **Event detection.** GPT-4o looks for a future event in the transcript. The event is validated by the application and added to Google Calendar only after the user confirms it.
3. **Briefing.** GPT-4o writes a short spoken summary, which an animated avatar reads aloud with an ElevenLabs voice.
4. **Archive.** Recordings, transcripts and summaries are stored in Supabase and can be browsed or queried later.

The application also includes a team chat with real-time messaging and an assistant that answers questions about past meetings.

FocusMate was developed for the *Advanced User Interfaces* course at Politecnico di Milano (A.Y. 2025/26).

## Features

| Feature | Description |
|---|---|
| Recording and transcription | Records audio on the device (AAC, 44.1 kHz) and transcribes it with Azure Whisper |
| Event detection | Extracts a future event from the transcript, validates it and asks the user to confirm it before syncing it to Google Calendar |
| Spoken briefing | Generates a summary of 50–60 words, read aloud by a Rive avatar with ElevenLabs text-to-speech |
| Meeting assistant | Answers questions about the user's past meetings |
| Team chat | Private, group and company-wide conversations with real-time updates |
| Lifelog | Archive of all recordings, transcripts and summaries |

## Architecture

The application is a Flutter client. Supabase provides authentication, the PostgreSQL database, file storage and real-time updates; AI and calendar features are provided by external APIs.

```
┌──────────────────────────┐         ┌──────────────────────────────────────┐
│ Flutter app              │ ──────▶ │ Azure OpenAI: Whisper, GPT-4o        │
│                          │ ──────▶ │ ElevenLabs: text-to-speech           │
│ UI ─▶ services ─▶ models │ ──────▶ │ Google Calendar API (OAuth 2.0)      │
│                          │ ──────▶ │ Supabase: Auth, PostgreSQL, Storage, │
└──────────────────────────┘         │           Realtime                   │
                                     └──────────────────────────────────────┘
```

### Recording pipeline

```
Record audio
    ↓
Transcribe (Azure Whisper)
    ↓
Detect an event (GPT-4o, JSON mode)  →  Validate  →  User confirms or edits  →  Google Calendar
    ↓
Upload the recording (Supabase Storage)
    ↓
Generate the briefing (GPT-4o)
    ↓
Save the meeting (Supabase PostgreSQL)
    ↓
Read the briefing aloud (ElevenLabs + Rive avatar)
```

## Event Detection

Event detection was redesigned after the course (December 2026). The implementation is in `lib/core/services/event_extraction_service.dart`. It follows four principles:

- **The model proposes, the application validates.** GPT-4o returns a JSON object (`response_format: json_object`, temperature 0). The application treats it as untrusted input: it rejects dates that cannot be parsed, are in the past or are more than a year ahead, and it replaces a missing or inverted end time with a one-hour duration.
- **Dates are resolved against the device's clock.** The prompt includes the current date, weekday and UTC offset, so that expressions such as "next Friday" are resolved from the user's day; times are interpreted as local time.
- **The user decides.** No event is written to the calendar without confirmation. A dialog shows the proposed title, day and time, highlights a time that was not stated in the recording, and allows the user to edit or skip the event.
- **Failures degrade gracefully.** If the API call fails or the response is not valid JSON, a rule-based fallback still detects simple cases such as "meeting on Friday".

In the version delivered for the course, event detection relied on the rule-based approach alone and added events without confirmation.

## Tech Stack

| Layer | Technology |
|---|---|
| Framework | Flutter 3.9 / Dart |
| Backend and database | Supabase (PostgreSQL, Auth, Storage, Realtime) |
| Speech-to-text | Azure OpenAI Whisper |
| Language model | Azure OpenAI GPT-4o |
| Text-to-speech | ElevenLabs (`eleven_multilingual_v2`) |
| Calendar | Google Calendar API |
| Authentication | Supabase Auth, Google OAuth 2.0 |
| Animation | Rive |
| Testing | `flutter_test`, `package:http/testing` |

## Project Structure

```
lib/
├── config/
│   └── keys.dart                       # API keys and endpoints (not versioned, see Setup)
├── core/services/
│   ├── ai_service.dart                 # Briefing generation (GPT-4o)
│   ├── audio_recording_service.dart    # Microphone recording
│   ├── auth_service.dart               # Email and Google sign-in
│   ├── briefing_service.dart           # Text-to-speech (ElevenLabs)
│   ├── calendar_service.dart           # Google Calendar and calendar_events table
│   ├── chat_service.dart               # Team chat (Supabase Realtime and RPC)
│   ├── event_extraction_service.dart   # Event detection and validation
│   ├── meeting_repository.dart         # Recordings and meetings
│   └── openai_service.dart             # Transcription and meeting assistant
├── models/                             # Calendar events, chats, meetings, lifelog
├── ui/                                 # Screens: auth, calendar, chat, home, messages, profile, transcript
├── widgets/
│   ├── briefing_avatar.dart            # Rive avatar
│   ├── custom_buttom_nav.dart
│   └── event_confirmation_dialog.dart  # Confirmation of detected events
└── main.dart
test/
└── event_extraction_test.dart          # Unit tests for event detection
```

## Setup

### Prerequisites

- Flutter SDK 3.9.2 or later
- A Supabase project
- An Azure OpenAI resource with a Whisper deployment and a GPT-4o deployment
- An ElevenLabs account
- A Google Cloud project with the Calendar API enabled

### Configuration

Create `lib/config/keys.dart` with your credentials. The file is listed in `.gitignore` and must never be committed.

```dart
class SupabaseConfig {
  static const supabaseUrl = 'YOUR_SUPABASE_URL';
  static const supabaseAnonKey = 'YOUR_SUPABASE_ANON_KEY';
}

class AzureConfig {
  static const apiKey = 'YOUR_AZURE_API_KEY';
  static const endpoint = 'YOUR_AZURE_ENDPOINT';
  static const whisperDeploymentName = 'YOUR_WHISPER_DEPLOYMENT';
  static const gptDeploymentName = 'YOUR_GPT_DEPLOYMENT';
}

class ElevenLabsConfig {
  static const apiKey = 'YOUR_ELEVENLABS_API_KEY';
  static const voiceId = 'YOUR_VOICE_ID';
}
```

### Supabase

1. Create the tables `profiles`, `meetings`, `calendar_events`, `chats`, `chat_participants` and `messages`.
2. Configure Row Level Security (RLS) policies.
3. Create the storage buckets `meeting_recordings` and `avatars`.
4. Enable the Google provider in Supabase Auth.

### Run

```bash
flutter pub get
flutter run
```

### Test

```bash
flutter test
```

The tests cover the validation of the model's output, the rule-based fallback and the API request, using a mocked HTTP client; they do not require API keys.

## Known Limitations

- Transcription is configured for English only.
- Google Calendar synchronisation is one-way (application to Google).
- Only one event per recording is detected.
- API keys are stored in the client application. A production version would call the AI services from a backend, such as a Supabase Edge Function, so that no secret is shipped with the app.
- Recordings are served through public storage URLs. A production version would use a private bucket with signed, expiring URLs.
- The meeting assistant places all transcripts in the prompt. A production version would retrieve only the relevant meetings, for example with embeddings stored in pgvector.
- There is no evaluation dataset for the AI features beyond the unit tests.

## Future Work

- Move all AI calls to a backend and process recordings asynchronously, with retries.
- Multi-language transcription.
- Detection of multiple events per recording, using a strict JSON schema.
- An evaluation set of annotated transcripts to measure event detection.
- Two-way calendar synchronisation and push notifications.
- Full-text and semantic search across transcripts.

## Authors

Developed by **Greta Severi**, **Arianna Balducci** and **Ernesto Minghini** for the *Advanced User Interfaces* course at Politecnico di Milano.
