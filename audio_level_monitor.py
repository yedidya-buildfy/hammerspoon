#!/usr/bin/env python3
"""
Real-time audio level monitor for visualization
Outputs audio level (0-100) continuously
"""
import sys
import pyaudio
import numpy as np
import time

# Audio parameters
CHUNK = 1024
FORMAT = pyaudio.paInt16
CHANNELS = 1
RATE = 16000

def get_audio_level():
    """Get current microphone audio level (0-100)"""
    p = pyaudio.PyAudio()

    try:
        stream = p.open(
            format=FORMAT,
            channels=CHANNELS,
            rate=RATE,
            input=True,
            frames_per_buffer=CHUNK
        )

        while True:
            try:
                # Read audio data
                data = stream.read(CHUNK, exception_on_overflow=False)

                # Convert to numpy array
                audio_data = np.frombuffer(data, dtype=np.int16)

                # Calculate RMS (Root Mean Square) volume
                rms = np.sqrt(np.mean(audio_data**2))

                # Normalize to 0-100 scale (adjust threshold as needed)
                # Typical quiet: 0-500, normal speech: 500-5000, loud: 5000+
                level = min(100, int((rms / 5000) * 100))

                # Output level for Hammerspoon to read
                print(f"LEVEL|{level}", flush=True)

                # Small delay
                time.sleep(0.05)  # 50ms updates (20 FPS)

            except KeyboardInterrupt:
                break
            except Exception as e:
                print(f"ERROR|{e}", flush=True, file=sys.stderr)
                break

    finally:
        stream.stop_stream()
        stream.close()
        p.terminate()

if __name__ == "__main__":
    get_audio_level()
