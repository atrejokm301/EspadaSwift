// ZONOS3-Mini for Espada: a text in, its sound out a little at a time. On the processor alone.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct zonos_voice zonos_voice;

/// One channel at 44 100 samples a second. Return 0 to stop.
typedef int (*zonos_part)(void *user, const float *samples, int count);

enum { ZONOS_DONE = 0, ZONOS_STOPPED = 1, ZONOS_NO_END = 2, ZONOS_FAILED = -1 };

/// NULL when a file is missing or is not what it should be.
zonos_voice *zonos_open(const char *backbone, const char *decoder, const char *voice, int threads);

/// One sentence or two: the model was taught pieces of at most 30 s. Not for two threads at once.
/// `max_seconds` bounds a take that does not find its end (ZONOS_NO_END).
int zonos_speak(zonos_voice *voice, const char *text, uint32_t seed, float max_seconds, zonos_part part, void *user);

void zonos_close(zonos_voice *voice);

#ifdef __cplusplus
}
#endif
