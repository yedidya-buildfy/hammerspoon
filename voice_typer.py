#!/usr/bin/env python3
"""
Voice Typer with Groq (primary) + AssemblyAI (fallback)
Try Groq first for speed, fallback to AssemblyAI if quota exceeded
"""
import sys
import json
import os
from groq import Groq
import assemblyai as aai

def is_whisper_hallucination(text):
    """Filter common Whisper hallucinations when there's silence"""
    if not text:
        return True

    text_lower = text.lower().strip()

    # Common Whisper hallucinations for silence
    hallucinations = [
        "thank you",
        "thanks for watching",
        "thank you for watching",
        "bye",
        "goodbye",
        "you",
        "...",
        ".",
        ""
    ]

    return text_lower in hallucinations or len(text.strip()) < 2

def transcribe_with_groq(audio_path, api_key, language="en"):
    """Try Groq API with specified language"""
    try:
        client = Groq(api_key=api_key)

        with open(audio_path, "rb") as file:
            file_content = file.read()

        transcription = client.audio.transcriptions.create(
            file=(audio_path, file_content),
            model="whisper-large-v3-turbo",  # Cheapest: $0.04/hour
            response_format="text",
            language=language,  # Use specified language (en or he)
            temperature=0.0
        )

        text = transcription.strip() if transcription else ""
        if text and not is_whisper_hallucination(text):
            return text, None

        return None, "No speech detected"

    except Exception as e:
        error_msg = str(e)
        # Check if it's a quota/rate limit error
        if "rate_limit" in error_msg.lower() or "quota" in error_msg.lower() or "429" in error_msg:
            return None, "quota_exceeded"
        return None, f"Groq error: {error_msg}"

def transcribe_with_assemblyai(audio_path, api_key, language="en"):
    """Fallback to AssemblyAI with language detection"""
    try:
        aai.settings.api_key = api_key

        # Configure transcription with language hint
        config = aai.TranscriptionConfig(
            language_code="en" if language == "en" else "he"
        )

        transcriber = aai.Transcriber()
        transcript = transcriber.transcribe(audio_path, config=config)

        if transcript.status == aai.TranscriptStatus.error:
            return None, f"AssemblyAI error: {transcript.error}"

        if transcript.text:
            return transcript.text, None
        else:
            return None, "No speech detected"

    except Exception as e:
        return None, f"AssemblyAI error: {e}"

def load_env_file(env_path):
    """Load environment variables from .env file"""
    env_vars = {}
    try:
        with open(env_path, 'r') as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith('#') and '=' in line:
                    key, value = line.split('=', 1)
                    env_vars[key.strip()] = value.strip()
    except Exception:
        pass
    return env_vars

def main():
    if len(sys.argv) < 3:
        print("ERROR|Missing arguments", flush=True)
        sys.exit(1)

    config_path = sys.argv[1]
    audio_path = sys.argv[2]
    language = sys.argv[3] if len(sys.argv) > 3 else "en"  # Default to English

    # Try to load from .env file first
    env_path = os.path.expanduser("~/.hammerspoon/.env")
    env_vars = load_env_file(env_path)

    groq_key = env_vars.get('GROQ_API_KEY') or os.environ.get('GROQ_API_KEY')
    assemblyai_key = env_vars.get('ASSEMBLYAI_API_KEY') or os.environ.get('ASSEMBLYAI_API_KEY')

    # Fallback to config file if env vars not set
    if not groq_key or not assemblyai_key:
        try:
            with open(config_path, 'r') as f:
                config = json.load(f)
                groq_key = groq_key or config.get('groq_api_key')
                assemblyai_key = assemblyai_key or config.get('assemblyai_api_key')

                if not groq_key or not assemblyai_key:
                    print("ERROR|Missing API keys in config and environment", flush=True)
                    sys.exit(1)
        except Exception as e:
            print(f"ERROR|Config error: {e}", flush=True)
            sys.exit(1)

    # Try Groq first (faster)
    lang_name = "Hebrew" if language == "he" else "English"
    print(f"PROCESSING|Transcribing with Groq ({lang_name})...", flush=True)
    text, error = transcribe_with_groq(audio_path, groq_key, language)

    if text:
        print(f"TRANSCRIPT|{text}", flush=True)
        sys.exit(0)

    # If Groq failed, try AssemblyAI
    if error == "quota_exceeded":
        print(f"PROCESSING|Groq quota exceeded, using AssemblyAI ({lang_name})...", flush=True)
    else:
        print(f"PROCESSING|Groq failed ({error}), trying AssemblyAI ({lang_name})...", flush=True)

    text, error = transcribe_with_assemblyai(audio_path, assemblyai_key, language)

    if text:
        print(f"TRANSCRIPT|{text}", flush=True)
        sys.exit(0)
    else:
        print(f"ERROR|Both services failed. Last error: {error}", flush=True)
        sys.exit(1)

if __name__ == "__main__":
    main()
