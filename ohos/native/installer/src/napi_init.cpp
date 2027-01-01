// What ArkTS can ask of the library. Everything slow runs on a worker thread.
// Kept in step with types/libflutify_installer/Index.d.ts.
#include <atomic>
#include <ctime>
#include <functional>
#include <memory>
#include <string>
#include <vector>

#include <napi/native_api.h>
#include <openssl/crypto.h>

#include "cJSON.h"
#include "hap_signer.h"
#include "hdc_client.h"
#include "signing_material.h"

namespace {

using namespace flutify;

std::atomic<bool> g_cancelled{false};
std::atomic<bool> g_connecting{false};

struct Event {
  std::string name;
  double value = 0;
};

struct Job {
  std::vector<std::string> texts;
  std::vector<double> numbers;
  std::function<std::string(Job &)> run;
  std::string answer;
  napi_deferred deferred = nullptr;
  napi_async_work work = nullptr;
  napi_threadsafe_function events = nullptr;
  bool usesConnection = false;

  ~Job() {
    for (auto &text : texts) OPENSSL_cleanse(text.data(), text.size());
  }
  void Tell(const char *name, double value) {
    if (events == nullptr) return;
    auto *event = new Event{name, value};
    if (napi_call_threadsafe_function(events, event, napi_tsfn_nonblocking) !=
        napi_ok)
      delete event;
  }
};

std::string TakeJson(cJSON *root) {
  char *text = cJSON_PrintUnformatted(root);
  std::string out = text == nullptr ? "{}" : text;
  cJSON_free(text);
  cJSON_Delete(root);
  return out;
}

std::string DescribeResult(const HdcResult &result) {
  cJSON *root = cJSON_CreateObject();
  cJSON_AddStringToObject(root, "code", HdcCodeName(result.code));
  cJSON_AddStringToObject(root, "detail", result.detail.c_str());
  return TakeJson(root);
}

bool ReadArguments(napi_env env, napi_callback_info info, size_t texts,
                   size_t numbers, bool callback, Job &job,
                   napi_value &listener) {
  const size_t expected = texts + numbers + (callback ? 1 : 0);
  size_t count = expected;
  std::vector<napi_value> values(expected);
  if (napi_get_cb_info(env, info, &count, values.data(), nullptr, nullptr) !=
          napi_ok ||
      count != expected)
    return false;
  for (size_t i = 0; i < texts; i++) {
    size_t size = 0;
    if (napi_get_value_string_utf8(env, values[i], nullptr, 0, &size) != napi_ok)
      return false;
    std::string text(size + 1, '\0');
    napi_get_value_string_utf8(env, values[i], text.data(), text.size(), &size);
    text.resize(size);
    job.texts.push_back(std::move(text));
  }
  for (size_t i = 0; i < numbers; i++) {
    double number = 0;
    if (napi_get_value_double(env, values[texts + i], &number) != napi_ok)
      return false;
    job.numbers.push_back(number);
  }
  if (callback) listener = values.back();
  return true;
}

void CallListener(napi_env env, napi_value listener, void *, void *data) {
  std::unique_ptr<Event> event(static_cast<Event *>(data));
  if (env == nullptr || listener == nullptr) return;
  napi_value arguments[2];
  napi_value receiver;
  napi_create_string_utf8(env, event->name.c_str(), NAPI_AUTO_LENGTH,
                          &arguments[0]);
  napi_create_double(env, event->value, &arguments[1]);
  napi_get_undefined(env, &receiver);
  napi_call_function(env, receiver, listener, 2, arguments, nullptr);
}

napi_value Start(napi_env env, std::unique_ptr<Job> job, napi_value listener) {
  napi_value promise = nullptr;
  napi_create_promise(env, &job->deferred, &promise);
  napi_value name;
  napi_create_string_utf8(env, "flutifyInstaller", NAPI_AUTO_LENGTH, &name);
  if (listener != nullptr)
    napi_create_threadsafe_function(env, listener, nullptr, name, 0, 1, nullptr,
                                    nullptr, nullptr, CallListener,
                                    &job->events);
  Job *raw = job.release();
  napi_create_async_work(
      env, nullptr, name,
      [](napi_env, void *data) {
        auto *one = static_cast<Job *>(data);
        one->answer = one->run(*one);
      },
      [](napi_env scope, napi_status, void *data) {
        std::unique_ptr<Job> one(static_cast<Job *>(data));
        if (one->usesConnection) g_connecting = false;
        napi_value answer;
        napi_create_string_utf8(scope, one->answer.c_str(), one->answer.size(),
                                &answer);
        napi_resolve_deferred(scope, one->deferred, answer);
        if (one->events != nullptr)
          napi_release_threadsafe_function(one->events, napi_tsfn_release);
        napi_delete_async_work(scope, one->work);
      },
      raw, &raw->work);
  napi_queue_async_work(env, raw->work);
  return promise;
}

napi_value Refuse(napi_env env) {
  napi_throw_type_error(env, nullptr, "unexpected arguments");
  return nullptr;
}

// inspect(p12, cer, p7b, password, keyPassword, bundleName)
napi_value Inspect(napi_env env, napi_callback_info info) {
  auto job = std::make_unique<Job>();
  napi_value none = nullptr;
  if (!ReadArguments(env, info, 6, 0, false, *job, none)) return Refuse(env);
  job->run = [](Job &one) {
    const auto &t = one.texts;
    const auto report = InspectMaterial({t[0], t[1], t[2]}, t[3], t[4], t[5],
                                        static_cast<int64_t>(time(nullptr)));
    cJSON *root = cJSON_CreateObject();
    cJSON_AddStringToObject(root, "code", report.code.c_str());
    cJSON_AddStringToObject(root, "alias", report.alias.c_str());
    cJSON_AddStringToObject(root, "keyId", report.keyId.c_str());
    cJSON_AddStringToObject(root, "bundleName", report.bundleName.c_str());
    cJSON_AddStringToObject(root, "profileType", report.profileType.c_str());
    cJSON_AddNumberToObject(root, "validUntil",
                            static_cast<double>(report.validUntil));
    return TakeJson(root);
  };
  return Start(env, std::move(job), nullptr);
}

// sign(p12, cer, p7b, alias, password, keyPassword, input, output)
napi_value Sign(napi_env env, napi_callback_info info) {
  auto job = std::make_unique<Job>();
  napi_value none = nullptr;
  if (!ReadArguments(env, info, 8, 0, false, *job, none)) return Refuse(env);
  job->run = [](Job &one) {
    const auto &t = one.texts;
    SignRequest request{{t[0], t[1], t[2]}, t[3], t[4], t[5], t[6], t[7]};
    auto code = SignHapFile(request);
    OPENSSL_cleanse(request.password.data(), request.password.size());
    OPENSSL_cleanse(request.keyPassword.data(), request.keyPassword.size());
    return code;
  };
  return Start(env, std::move(job), nullptr);
}

// connect(keyPath, hap, port, listener): with an empty hap it only checks that
// the device lets this app in.
napi_value Connect(napi_env env, napi_callback_info info) {
  auto job = std::make_unique<Job>();
  napi_value listener = nullptr;
  if (!ReadArguments(env, info, 2, 1, true, *job, listener)) return Refuse(env);
  if (g_connecting.exchange(true)) {
    job->run = [](Job &) { return std::string("{\"code\":\"busy\",\"detail\":\"\"}"); };
    return Start(env, std::move(job), nullptr);
  }
  job->usesConnection = true;
  g_cancelled = false;
  job->run = [](Job &one) {
    PrepareCrypto();
    HdcClient client(static_cast<int>(one.numbers[0]), one.texts[0], g_cancelled);
    auto result = client.Connect([&one] { one.Tell("trust", 0); });
    if (result.ok() && !one.texts[1].empty()) {
      one.Tell("connected", 0);
      result = client.Install(one.texts[1],
                              [&one](double share) { one.Tell("sent", share); });
    }
    return DescribeResult(result);
  };
  return Start(env, std::move(job), listener);
}

napi_value Cancel(napi_env, napi_callback_info) {
  g_cancelled = true;
  return nullptr;
}

napi_value Init(napi_env env, napi_value exports) {
  const napi_property_descriptor functions[] = {
      {"inspect", nullptr, Inspect, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"sign", nullptr, Sign, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"connect", nullptr, Connect, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"cancel", nullptr, Cancel, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(functions) / sizeof(functions[0]),
                         functions);
  return exports;
}

napi_module g_module = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "flutify_installer",
    .nm_priv = nullptr,
    .reserved = {nullptr},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterFlutifyInstaller() {
  napi_module_register(&g_module);
}
