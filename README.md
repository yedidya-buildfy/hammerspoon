# Hammerspoon Configuration

Advanced macOS automation with voice typing, clipboard management, and screen recording.

## Features

### 1. Voice Typer (API-based)
Fast voice-to-text using Groq (primary) and AssemblyAI (fallback).

**Hotkeys:**
- **Alt+W**: English voice typing (hold to record, release to transcribe and type)
- **Alt+Q**: Hebrew voice typing (hold to record, release to transcribe and type)

**Features:**
- Press and hold to record audio
- Release to stop recording and transcribe
- Automatically types the transcription
- Falls back to AssemblyAI if Groq quota exceeded
- Filters out Whisper hallucinations

### 2. Local Voice Typer (Real-time)
Real-time voice-to-text using local Whisper.cpp (tiny.en model).

**Hotkey:**
- **Alt+S**: Toggle real-time local transcription

**Features:**
- Press once to start, press again to stop
- Types in real-time while you speak (not after you finish)
- Processes audio in 3-second chunks for low latency
- Uses `--prompt` for context between chunks (better punctuation)
- Keeps last 50 words in memory for coherent transcription
- 100% offline, no API required
- Blue indicator shows local mode
- Filters out common Whisper hallucinations

**How it works:**
1. Press Alt+S to start recording
2. Speak naturally - text appears in real-time as you talk
3. Press Alt+S again to stop
4. Processes final chunk and completes transcription

### 3. Clipboard Manager
Advanced clipboard history with search.

**Hotkey:**
- **Cmd+Alt+V**: Open clipboard history

**Features:**
- Stores last 50 clipboard items
- Search through history
- Preview clipboard contents
- Quick paste by selecting

### 4. Screen Recorder
Quick screen recording with optional webcam overlay.

**Hotkey:**
- **Cmd+Alt+R**: Toggle screen recording

**Features:**
- Records screen with audio
- Optional circular webcam overlay
- Saves to Desktop with timestamps

### 5. Language Converter
Convert between Hebrew and English keyboard layouts.

**Hotkey:**
- **Cmd+Alt+K**: Convert selected text or toggle keyboard

**Features:**
- Auto-detects language and converts
- Works on selected text
- If no selection, toggles keyboard layout
- Smart mapping of Hebrew/English characters

### 6. Hotkey Manager
Manage and view hotkey statistics.

**Hotkey:**
- **Cmd+Alt+H**: Open hotkey manager

## Setup

### Voice Typer (API)
1. Create `.env` file with your API keys:
```bash
GROQ_API_KEY=your_groq_key
ASSEMBLYAI_API_KEY=your_assemblyai_key
```

2. The voice_typer.lua will automatically load these keys.

### Local Voice Typer
The local voice typer uses Whisper.cpp which has been pre-installed:
- Binary: `~/.hammerspoon/whisper/whisper-cli`
- Model: `~/.hammerspoon/whisper/ggml-tiny.en.bin`

No API keys needed - works completely offline!

## File Structure

```
~/.hammerspoon/
├── init.lua                    # Main configuration
├── voice_typer.lua             # API-based voice typing
├── local_voice_typer.lua       # Local real-time voice typing
├── clipboard_manager.lua       # Clipboard history
├── screen_recorder.lua         # Screen recording
├── hotkey_manager.lua          # Hotkey management
├── hotkeys.json                # Hotkey configuration
├── .env                        # API keys (gitignored)
├── whisper/                    # Local Whisper.cpp (gitignored)
│   ├── whisper-cli             # Whisper binary
│   └── ggml-tiny.en.bin        # Tiny.en model
└── README.md                   # This file
```

## Comparison: API vs Local Voice Typer

| Feature | API Voice Typer (Alt+W/Q) | Local Voice Typer (Alt+S) |
|---------|---------------------------|---------------------------|
| **Speed** | Very fast (~1-2s) | Fast (~2-3s per chunk) |
| **Privacy** | Sends audio to cloud | 100% offline |
| **Languages** | English + Hebrew | English only (tiny.en) |
| **Real-time** | No (record → finish → type) | Yes (types while recording) |
| **Accuracy** | High (Whisper-large-v3-turbo) | Good (tiny.en model) |
| **Cost** | API usage (with fallback) | Free (local) |
| **Indicator** | White dots | Blue dots |

## Development

To reload configuration:
```bash
killall Hammerspoon && open -a Hammerspoon
```

Or use Hammerspoon Console:
```lua
hs.reload()
```

## Security

API keys and sensitive data are stored in:
- `.env` - Environment variables (gitignored)
- `voice_typer_config.json` - Legacy config (gitignored)
- `whisper/` - Local binaries (gitignored)

These files are excluded from Git to keep your keys secure.

## License

Personal configuration - use as you wish.
