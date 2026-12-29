// Thin C shim over audio.cpp's C API (vendor/audiocpp/include/audiocpp.h).
//
// Why a shim: audio.cpp's API uses C structs, NUL-terminated strings and
// pointer-to-pointer out parameters. Blood's FFI is simplest with flat
// functions that take (pointer, length) slices and integer handles, so this
// file converts between the two. It holds no logic of its own.
//
// Every function here is declared in engine.blood as part of `extern service Shim`.
#include "audiocpp.h"

#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// One loaded model plus the session that runs it and the most recent result.
typedef struct {
    audiocpp_registry *registry;
    audiocpp_model    *model;
    audiocpp_session  *session;
    audiocpp_result   *result;
} TsEngine;

// Blood passes text as (pointer, length) with no trailing NUL. audio.cpp wants
// C strings, so copy into a fresh NUL-terminated buffer. Caller frees.
static char *ts_cstr(const uint8_t *p, size_t n) {
    char *s = malloc(n + 1);
    if (s == NULL) return NULL;
    if (n > 0) memcpy(s, p, n);
    s[n] = '\0';
    return s;
}

// Copy a message into the caller's error buffer and return how many bytes were written.
static uint64_t ts_put_err(uint8_t *err, size_t cap, const char *msg) {
    if (err == NULL || cap == 0 || msg == NULL) return 0;
    size_t n = strlen(msg);
    if (n > cap) n = cap;
    memcpy(err, msg, n);
    return (uint64_t)n;
}

static void ts_engine_destroy(TsEngine *e) {
    if (e == NULL) return;
    audiocpp_result_free(e->result);
    audiocpp_session_free(e->session);
    audiocpp_model_free(e->model);
    audiocpp_registry_free(e->registry);
    free(e);
}

// Silence audio.cpp's own log lines. Without this they go to stderr/stdout,
// which would corrupt the MCP server's JSON stream.
static void ts_quiet_log(audiocpp_log_level level, const char *text, void *user) {
    (void)level;
    (void)text;
    (void)user;
}

// The ABI version of the linked library, packed as (major << 16) | (minor << 8) | patch.
uint32_t ts_abi_version(void) {
    return audiocpp_abi_version();
}

// Kokoro needs eSpeak-ng to turn words into sounds. Inside Voce.app a copy
// travels with the program:
//   Voce.app/Contents/MacOS/voce              this program
//   Voce.app/Contents/Resources/espeak/       the library and its data
// audio.cpp reads two environment variables to learn where eSpeak-ng is. If
// the app's own copy is there, this sets them to it. If not (a development
// build), nothing is set and audio.cpp looks in Homebrew's folders by itself.
static void ts_use_bundled_espeak(void) {
    char raw[PATH_MAX];
    char exe[PATH_MAX];
    char lib[PATH_MAX];
    char data[PATH_MAX];
    uint32_t size = sizeof raw;
    // The path of the running program, with any links in it followed.
    if (_NSGetExecutablePath(raw, &size) != 0 || realpath(raw, exe) == NULL) return;
    char *slash = strrchr(exe, '/');
    if (slash == NULL) return;
    *slash = '\0';
    snprintf(lib, sizeof lib, "%s/../Resources/espeak/libespeak-ng.1.dylib", exe);
    snprintf(data, sizeof data, "%s/../Resources/espeak/espeak-ng-data", exe);
    if (access(lib, R_OK) != 0 || access(data, R_OK) != 0) return;
    setenv("AUDIOCPP_ESPEAK_LIBRARY", lib, 1);
    setenv("AUDIOCPP_ESPEAK_DATA", data, 1);
}

// Load a model file and open a text-to-speech session on it.
// Returns a handle (never 0) on success. On failure returns 0 and writes a
// message into `err`, storing its length in out_err_len[0].
uint64_t ts_load(const uint8_t *path, size_t path_len,
                 const uint8_t *family, size_t family_len,
                 const uint8_t *backend, size_t backend_len,
                 uint64_t threads,
                 uint64_t *out_err_len, size_t out_err_len_n,
                 uint8_t *err, size_t err_cap) {
    if (out_err_len != NULL && out_err_len_n > 0) out_err_len[0] = 0;
    audiocpp_log_set(ts_quiet_log, NULL);

    TsEngine *e = calloc(1, sizeof(TsEngine));
    char *c_path = ts_cstr(path, path_len);
    char *c_family = ts_cstr(family, family_len);
    char *c_backend = ts_cstr(backend, backend_len);
    const char *fail = NULL;

    if (e == NULL || c_path == NULL || c_family == NULL || c_backend == NULL) {
        fail = "out of memory";
    } else if ((audiocpp_abi_version() >> 16) != AUDIOCPP_ABI_VERSION_MAJOR) {
        fail = "audio.cpp library has a different major ABI version than the header";
    } else if (audiocpp_registry_create(NULL, &e->registry) != AUDIOCPP_OK) {
        fail = audiocpp_last_error();
    } else {
        audiocpp_model_config config = { c_family, NULL, NULL, NULL };
        audiocpp_backend_config backend_config = { c_backend, 0, (int)threads };
        ts_use_bundled_espeak();
        if (audiocpp_model_load(e->registry, c_path, &config, NULL, &e->model) != AUDIOCPP_OK) {
            fail = audiocpp_last_error();
        } else if (audiocpp_session_create(e->model, "tts", "offline", &backend_config, NULL,
                                           &e->session) != AUDIOCPP_OK) {
            fail = audiocpp_last_error();
        }
    }

    uint64_t handle = 0;
    if (fail != NULL) {
        uint64_t n = ts_put_err(err, err_cap, fail);
        if (out_err_len != NULL && out_err_len_n > 0) out_err_len[0] = n;
        ts_engine_destroy(e);
    } else {
        handle = (uint64_t)(uintptr_t)e;
    }
    free(c_path);
    free(c_family);
    free(c_backend);
    return handle;
}

// Turn text into speech. The audio stays inside the engine until the next
// call; read it with ts_copy_samples.
// Returns the number of frames (>= 0), or -1 on failure with a message in `err`.
// out_meta[0] = sample rate, out_meta[1] = channel count, out_meta[2] = error length.
int64_t ts_synthesize(uint64_t handle,
                      const uint8_t *text, size_t text_len,
                      const uint8_t *language, size_t language_len,
                      const uint8_t *voice, size_t voice_len,
                      const uint8_t *speed, size_t speed_len,
                      uint64_t *out_meta, size_t out_meta_n,
                      uint8_t *err, size_t err_cap) {
    TsEngine *e = (TsEngine *)(uintptr_t)handle;
    if (e == NULL || out_meta == NULL || out_meta_n < 3) return -1;
    out_meta[0] = 0;
    out_meta[1] = 0;
    out_meta[2] = 0;

    audiocpp_result_free(e->result);
    e->result = NULL;

    char *c_text = ts_cstr(text, text_len);
    char *c_language = ts_cstr(language, language_len);
    char *c_voice = ts_cstr(voice, voice_len);
    char *c_speed = ts_cstr(speed, speed_len);
    audiocpp_request *request = audiocpp_request_create();
    const char *fail = NULL;
    int64_t frames_out = -1;

    if (c_text == NULL || c_language == NULL || c_voice == NULL || c_speed == NULL || request == NULL) {
        fail = "out of memory";
    } else if (audiocpp_request_set_text(request, c_text, language_len > 0 ? c_language : NULL) != AUDIOCPP_OK) {
        fail = audiocpp_last_error();
    } else if (voice_len > 0 && audiocpp_request_set_option(request, "voice_id", c_voice) != AUDIOCPP_OK) {
        fail = audiocpp_last_error();
    } else if (speed_len > 0 && audiocpp_request_set_option(request, "speed", c_speed) != AUDIOCPP_OK) {
        fail = audiocpp_last_error();
    } else if (audiocpp_session_run(e->session, request, &e->result) != AUDIOCPP_OK) {
        fail = audiocpp_last_error();
    } else {
        const float *samples = NULL;
        size_t frames = 0;
        int rate = 0;
        int channels = 0;
        if (audiocpp_result_audio(e->result, &samples, &frames, &rate, &channels) != AUDIOCPP_OK) {
            fail = "the model returned no audio";
        } else {
            out_meta[0] = (uint64_t)rate;
            out_meta[1] = (uint64_t)channels;
            frames_out = (int64_t)frames;
        }
    }

    if (fail != NULL) out_meta[2] = ts_put_err(err, err_cap, fail);
    audiocpp_request_free(request);
    free(c_text);
    free(c_language);
    free(c_voice);
    free(c_speed);
    return frames_out;
}

// Copy the samples of the last successful ts_synthesize into `out`.
// Samples are interleaved floats in [-1, 1]. Returns how many were copied.
uint64_t ts_copy_samples(uint64_t handle, float *out, size_t out_cap) {
    TsEngine *e = (TsEngine *)(uintptr_t)handle;
    if (e == NULL || e->result == NULL || out == NULL) return 0;
    const float *samples = NULL;
    size_t frames = 0;
    int rate = 0;
    int channels = 0;
    if (audiocpp_result_audio(e->result, &samples, &frames, &rate, &channels) != AUDIOCPP_OK) return 0;
    size_t total = frames * (size_t)channels;
    if (total > out_cap) total = out_cap;
    if (total > 0) memcpy(out, samples, total * sizeof(float));
    return (uint64_t)total;
}

// Release a model. Passing 0 is allowed and does nothing.
void ts_free(uint64_t handle) {
    ts_engine_destroy((TsEngine *)(uintptr_t)handle);
}
