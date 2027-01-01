#include "hap_signer.h"

#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <contrib/minizip/unzip.h>
#include <openssl/crypto.h>

#include "cJSON.h"
#include "constant.h"
#include "local_sign_provider.h"
#include "options.h"
#include "param_constants.h"

namespace flutify {
namespace {

using namespace OHOS::SignatureTools;

int64_t FileSize(const std::string &path) {
  struct stat info {};
  return stat(path.c_str(), &info) == 0 ? static_cast<int64_t>(info.st_size) : -1;
}

// The lowest system version the package was built for decides how it is signed.
int MinimumVersion(const std::string &hap) {
  unzFile archive = unzOpen64(hap.c_str());
  if (archive == nullptr) return 0;
  int version = 0;
  unz_file_info64 info{};
  if (unzLocateFile(archive, "module.json", 1) == UNZ_OK &&
      unzGetCurrentFileInfo64(archive, &info, nullptr, 0, nullptr, 0, nullptr,
                              0) == UNZ_OK &&
      info.uncompressed_size > 0 && info.uncompressed_size < (4u << 20) &&
      unzOpenCurrentFile(archive) == UNZ_OK) {
    std::string text(info.uncompressed_size, '\0');
    if (unzReadCurrentFile(archive, text.data(),
                           static_cast<unsigned>(text.size())) ==
        static_cast<int>(text.size())) {
      cJSON *root = cJSON_ParseWithLength(text.data(), text.size());
      const cJSON *minimum = cJSON_GetObjectItem(
          cJSON_GetObjectItem(root, "app"), "minAPIVersion");
      if (cJSON_IsNumber(minimum)) version = minimum->valueint;
      cJSON_Delete(root);
    }
    unzCloseCurrentFile(archive);
  }
  unzClose(archive);
  // Newer toolkits write 60001020 for 6.0.1(20).
  return version >= 1000 ? version % 1000 : version;
}

// The signer wants text it may overwrite.
class Secret {
 public:
  explicit Secret(const std::string &text) : data_(text.begin(), text.end()) {
    data_.push_back('\0');
  }
  ~Secret() { OPENSSL_cleanse(data_.data(), data_.size()); }
  Secret(const Secret &) = delete;
  Secret &operator=(const Secret &) = delete;
  char *data() { return data_.data(); }

 private:
  std::vector<char> data_;
};

}  // namespace

std::string SignHapFile(const SignRequest &request) {
  PrepareCrypto();
  // The signer keeps state in globals.
  static std::mutex mutex;
  std::lock_guard<std::mutex> lock(mutex);

  const int64_t size = FileSize(request.inputHap);
  const int version = MinimumVersion(request.inputHap);
  if (size <= 0 || version <= 0) return "packageUnreadable";
  const std::string folder =
      request.outputHap.substr(0, request.outputHap.rfind('/') + 1);
  struct statvfs disk {};
  // The signed file is a little larger than the one that came in.
  if (statvfs(folder.c_str(), &disk) == 0 &&
      static_cast<int64_t>(disk.f_bavail) * static_cast<int64_t>(disk.f_frsize) <
          size + size / 16 + (8 << 20))
    return "noSpace";

  Secret storePassword(request.password);
  Secret keyPassword(request.keyPassword.empty() ? request.password
                                                 : request.keyPassword);
  Options options;
  options[Options::MODE] = std::string(LOCAL_SIGN);
  options[Options::KEY_ALIAS] = request.alias;
  options[Options::KEY_RIGHTS] = keyPassword.data();
  options[Options::KEY_STORE_FILE] = request.material.keyStore;
  options[Options::KEY_STORE_RIGHTS] = storePassword.data();
  options[Options::APP_CERT_FILE] = request.material.certificate;
  options[Options::PROFILE_FILE] = request.material.profile;
  options[Options::PROFILE_SIGNED] = std::string("1");
  options[Options::IN_FILE] = request.inputHap;
  options[Options::OUT_FILE] = request.outputHap;
  options[Options::SIGN_ALG] = std::string("SHA256withECDSA");
  options[Options::INFORM] = std::string(ZIP);
  options[ParamConstants::PARAM_BASIC_COMPATIBLE_VERSION] =
      std::to_string(version);
  options[ParamConstants::PARAM_SIGN_CODE] = std::string("1");

  unlink(request.outputHap.c_str());
  bool signedWell = false;
  try {
    signedWell = LocalSignProvider().Sign(&options);
  } catch (const std::exception &) {
    signedWell = false;
  }
  // A full disk does not always reach the signer as an error.
  if (signedWell && FileSize(request.outputHap) > size / 2 &&
      MinimumVersion(request.outputHap) == version)
    return "ok";
  unlink(request.outputHap.c_str());
  return "signFailed";
}

}  // namespace flutify
