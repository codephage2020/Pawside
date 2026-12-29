#pragma once
#include <stdint.h>

enum {
    PAW_VOICE_RATE = 24000,
    PAW_VOICE_INPUT_SECONDS = 120,
    PAW_VOICE_MAX_FRAMES = PAW_VOICE_RATE * PAW_VOICE_INPUT_SECONDS,
    PAW_VOICE_MAX_BYTES = 44 + 2 * PAW_VOICE_RATE * 5 / 2,
    PAW_VOICE_CHOICES = 3
};

#ifdef __cplusplus
extern "C" {
#endif

// Interleaved 24 kHz Float32 PCM in, up to three complete mono WAVs out.
// Each WAV starts at i * PAW_VOICE_MAX_BYTES. Offsets refer to source frames.
int pawVoicePrepare(const float *pcm, int frames, int channels,
                    uint8_t *output, int capacity, int *lengths, int *offsets);
int pawVoiceValid(const uint8_t *wav, int size);

#ifdef __cplusplus
}
#endif
