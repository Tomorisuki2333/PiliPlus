#include "yubagu_ort.h"

#include "onnxruntime_c_api.h"

#include <cmath>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

namespace {

std::mutex g_lock;
const OrtApi* g_api = nullptr;
OrtEnv* g_env = nullptr;
OrtSession* g_session = nullptr;
OrtSessionOptions* g_options = nullptr;
OrtMemoryInfo* g_memory = nullptr;
bool g_needs_token_types = true;

#ifdef _WIN32
HMODULE g_module = nullptr;
#else
void* g_module = nullptr;
#endif

void close_locked() {
  if (g_api != nullptr) {
    if (g_session != nullptr) {
      g_api->ReleaseSession(g_session);
      g_session = nullptr;
    }
    if (g_options != nullptr) {
      g_api->ReleaseSessionOptions(g_options);
      g_options = nullptr;
    }
    if (g_memory != nullptr) {
      g_api->ReleaseMemoryInfo(g_memory);
      g_memory = nullptr;
    }
    if (g_env != nullptr) {
      g_api->ReleaseEnv(g_env);
      g_env = nullptr;
    }
  }
  g_api = nullptr;
  g_needs_token_types = true;
#ifdef _WIN32
  if (g_module != nullptr) {
    FreeLibrary(g_module);
    g_module = nullptr;
  }
#else
  if (g_module != nullptr) {
    dlclose(g_module);
    g_module = nullptr;
  }
#endif
}

bool check(OrtStatus* status) {
  if (status == nullptr) return true;
  if (g_api != nullptr) g_api->ReleaseStatus(status);
  return false;
}

#ifdef _WIN32
std::wstring utf8_to_wide(const char* text) {
  if (text == nullptr || text[0] == '\0') return std::wstring();
  const int size = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
  if (size <= 1) return std::wstring();
  std::wstring out(static_cast<size_t>(size - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text, -1, out.data(), size);
  return out;
}
#endif

float softmax_positive(float neg_logit, float pos_logit) {
  const float max_val = neg_logit > pos_logit ? neg_logit : pos_logit;
  const float e0 = std::exp(neg_logit - max_val);
  const float e1 = std::exp(pos_logit - max_val);
  return e1 / (e0 + e1);
}

float sigmoid(float value) {
  return 1.0f / (1.0f + std::exp(-value));
}

}  // namespace

int yubagu_ort_open(const char* runtime_dir, const char* model_path) {
  std::lock_guard<std::mutex> guard(g_lock);
  close_locked();
  if (runtime_dir == nullptr || model_path == nullptr) return 0;

#ifdef _WIN32
  SetDllDirectoryA(runtime_dir);
  const std::string dll_path = std::string(runtime_dir) + "\\onnxruntime.dll";
  g_module = LoadLibraryA(dll_path.c_str());
  if (g_module == nullptr) return 0;
  using GetApiBase = const OrtApiBase*(ORT_API_CALL*)();
  auto get_api_base = reinterpret_cast<GetApiBase>(
      GetProcAddress(g_module, "OrtGetApiBase"));
#else
  const std::string so_path = std::string(runtime_dir) + "/libonnxruntime.so";
  g_module = dlopen(so_path.c_str(), RTLD_NOW | RTLD_LOCAL);
  if (g_module == nullptr) return 0;
  using GetApiBase = const OrtApiBase* (*)();
  auto get_api_base = reinterpret_cast<GetApiBase>(dlsym(g_module, "OrtGetApiBase"));
#endif
  if (get_api_base == nullptr) {
    close_locked();
    return 0;
  }
  const OrtApiBase* base = get_api_base();
  if (base == nullptr) {
    close_locked();
    return 0;
  }
  g_api = base->GetApi(ORT_API_VERSION);
  if (g_api == nullptr) {
    close_locked();
    return 0;
  }
  if (!check(g_api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "piliplus_yubagu", &g_env)) ||
      !check(g_api->CreateSessionOptions(&g_options)) ||
      !check(g_api->SetIntraOpNumThreads(g_options, 2)) ||
      !check(g_api->SetSessionGraphOptimizationLevel(g_options, ORT_ENABLE_ALL)) ||
      !check(g_api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &g_memory))) {
    close_locked();
    return 0;
  }

#ifdef _WIN32
  const std::wstring wide_model = utf8_to_wide(model_path);
  if (!check(g_api->CreateSession(g_env, wide_model.c_str(), g_options, &g_session))) {
#else
  if (!check(g_api->CreateSession(g_env, model_path, g_options, &g_session))) {
#endif
    close_locked();
    return 0;
  }

  OrtAllocator* allocator = nullptr;
  size_t input_count = 0;
  g_needs_token_types = false;
  if (check(g_api->GetAllocatorWithDefaultOptions(&allocator)) &&
      check(g_api->SessionGetInputCount(g_session, &input_count))) {
    for (size_t i = 0; i < input_count; ++i) {
      char* name = nullptr;
      if (!check(g_api->SessionGetInputName(g_session, i, allocator, &name)) || name == nullptr) {
        continue;
      }
      if (std::strcmp(name, "token_type_ids") == 0) g_needs_token_types = true;
      g_api->AllocatorFree(allocator, name);
    }
  }
  return 1;
}

int yubagu_ort_needs_token_type_ids(void) {
  std::lock_guard<std::mutex> guard(g_lock);
  return g_needs_token_types ? 1 : 0;
}

int yubagu_ort_run(
    int batch,
    int seq,
    const long long* input_ids,
    const long long* attention_mask,
    const long long* token_type_ids,
    float* out_probs) {
  std::lock_guard<std::mutex> guard(g_lock);
  if (g_api == nullptr || g_session == nullptr || g_memory == nullptr || batch <= 0 ||
      seq <= 0 || input_ids == nullptr || attention_mask == nullptr || out_probs == nullptr) {
    return 0;
  }
  if (g_needs_token_types && token_type_ids == nullptr) return 0;

  const int64_t shape[2] = {batch, seq};
  const size_t bytes = static_cast<size_t>(batch) * static_cast<size_t>(seq) * sizeof(int64_t);
  OrtValue* ids = nullptr;
  OrtValue* mask = nullptr;
  OrtValue* types = nullptr;
  OrtValue* output = nullptr;
  OrtAllocator* allocator = nullptr;
  char* output_name = nullptr;
  int ok = 0;

  if (!check(g_api->CreateTensorWithDataAsOrtValue(
          g_memory, const_cast<long long*>(input_ids), bytes, shape, 2,
          ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &ids)) ||
      !check(g_api->CreateTensorWithDataAsOrtValue(
          g_memory, const_cast<long long*>(attention_mask), bytes, shape, 2,
          ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &mask))) {
    goto cleanup;
  }
  if (g_needs_token_types &&
      !check(g_api->CreateTensorWithDataAsOrtValue(
          g_memory, const_cast<long long*>(token_type_ids), bytes, shape, 2,
          ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &types))) {
    goto cleanup;
  }

  {
    const char* input_names[3] = {"input_ids", "attention_mask", "token_type_ids"};
    const OrtValue* inputs[3] = {ids, mask, types};
    const size_t input_len = g_needs_token_types ? 3 : 2;
    if (!check(g_api->GetAllocatorWithDefaultOptions(&allocator)) ||
        !check(g_api->SessionGetOutputName(g_session, 0, allocator, &output_name)) ||
        output_name == nullptr) {
      goto cleanup;
    }
    const char* output_names[1] = {output_name};
    if (!check(g_api->Run(
            g_session, nullptr, input_names, inputs, input_len, output_names, 1, &output)) ||
        output == nullptr) {
      goto cleanup;
    }
  }

  {
    void* raw = nullptr;
    OrtTensorTypeAndShapeInfo* shape_info = nullptr;
    if (!check(g_api->GetTensorMutableData(output, &raw)) || raw == nullptr) goto cleanup;
    const float* values = static_cast<const float*>(raw);
    size_t dim_count = 0;
    int64_t dims[4] = {0, 0, 0, 0};
    if (check(g_api->GetTensorTypeAndShape(output, &shape_info)) && shape_info != nullptr &&
        check(g_api->GetDimensionsCount(shape_info, &dim_count)) && dim_count > 0 &&
        dim_count <= 4) {
      g_api->GetDimensions(shape_info, dims, dim_count);
    }
    if (shape_info != nullptr) g_api->ReleaseTensorTypeAndShapeInfo(shape_info);
    const bool two_class = dim_count >= 2 && dims[dim_count - 1] >= 2;
    for (int i = 0; i < batch; ++i) {
      out_probs[i] = two_class ? softmax_positive(values[i * 2], values[i * 2 + 1])
                               : sigmoid(values[i]);
    }
    ok = 1;
  }

cleanup:
  if (output_name != nullptr && allocator != nullptr) g_api->AllocatorFree(allocator, output_name);
  if (output != nullptr) g_api->ReleaseValue(output);
  if (types != nullptr) g_api->ReleaseValue(types);
  if (mask != nullptr) g_api->ReleaseValue(mask);
  if (ids != nullptr) g_api->ReleaseValue(ids);
  return ok;
}

void yubagu_ort_close(void) {
  std::lock_guard<std::mutex> guard(g_lock);
  close_locked();
}
