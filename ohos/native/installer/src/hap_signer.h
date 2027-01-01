// Signs a HAP with the person's own files, through OpenHarmony's hapsigner.
#pragma once

#include <string>

#include "signing_material.h"

namespace flutify {

struct SignRequest {
  MaterialPaths material;
  std::string alias;
  std::string password;
  std::string keyPassword;  // Same as password when empty.
  std::string inputHap;
  std::string outputHap;
};

// ok, noSpace, packageUnreadable or signFailed. On anything but ok nothing is
// left at outputHap.
std::string SignHapFile(const SignRequest &request);

}  // namespace flutify
