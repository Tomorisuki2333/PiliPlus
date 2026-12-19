#pragma once

#ifdef _WIN32
#define YUBAGU_ORT_EXPORT __declspec(dllexport)
#else
#define YUBAGU_ORT_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

YUBAGU_ORT_EXPORT int yubagu_ort_open(
    const char* runtime_dir,
    const char* model_path);
YUBAGU_ORT_EXPORT int yubagu_ort_needs_token_type_ids(void);
YUBAGU_ORT_EXPORT int yubagu_ort_run(
    int batch,
    int seq,
    const long long* input_ids,
    const long long* attention_mask,
    const long long* token_type_ids,
    float* out_probs);
YUBAGU_ORT_EXPORT void yubagu_ort_close(void);

#ifdef __cplusplus
}
#endif
