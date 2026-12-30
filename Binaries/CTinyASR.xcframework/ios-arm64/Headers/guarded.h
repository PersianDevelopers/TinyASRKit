/* The functions of guarded.rs. Those of tinyasr.h with the same names do the same, but end the app on an error. */
#ifndef GUARDED_H
#define GUARDED_H
#include "tinyasr.h"
#ifdef __cplusplus
extern "C" {
#endif

tinyasr_models *guarded_load_file(const char *asr_path, const char *vad_path, uint32_t threads, char *err, size_t err_len);
void guarded_free(tinyasr_models *m);

tinyasr_session *guarded_session_new(const tinyasr_models *m, const char *lang, double (*clock)(void), uint32_t beam,
                                     int low_cpu, char *err, size_t err_len);
const char *guarded_session_push(tinyasr_session *s, const float *pcm, size_t n, char *err, size_t err_len);
const char *guarded_session_finish(tinyasr_session *s, char *err, size_t err_len);
void guarded_session_free(tinyasr_session *s);

tinyasr_file *guarded_file_new(const tinyasr_models *m, const char *lang, uint32_t beam, char *err, size_t err_len);
void guarded_file_push(tinyasr_file *f, const float *pcm, size_t n, char *err, size_t err_len);
void guarded_file_finish(tinyasr_file *f, char *err, size_t err_len);
const char *guarded_file_next(tinyasr_file *f, char *err, size_t err_len);
void guarded_file_free(tinyasr_file *f);

void guarded_fail(const tinyasr_models *m, char *err, size_t err_len);

#ifdef __cplusplus
}
#endif
#endif
