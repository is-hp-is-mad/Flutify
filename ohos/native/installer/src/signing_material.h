// Checks the signing files the person brought along before anything is stored
// or signed with them: that the password opens the key, and that key,
// certificate, profile and app belong together.
#pragma once

#include <cstdint>
#include <string>

namespace flutify {

struct MaterialPaths {
  std::string keyStore;     // .p12
  std::string certificate;  // .cer, the chain in PEM
  std::string profile;      // .p7b
};

struct MaterialReport {
  // ok, or what is wrong: keyStoreUnreadable, passwordWrong,
  // keyPasswordWrong, certificateUnreadable, profileUnreadable,
  // keyMismatch, profileMismatch, bundleMismatch, notYetValid, expired.
  std::string code = "ok";
  // Name of the key inside the key store that belongs to the certificate.
  std::string alias;
  // Fingerprint of the key: the system only replaces an installed app with one
  // signed by the same key.
  std::string keyId;
  std::string bundleName;
  std::string profileType;  // debug or release
  int64_t validFrom = 0;    // Seconds since 1970, of certificate and profile.
  int64_t validUntil = 0;
  int deviceCount = 0;
};

// Makes the ciphers of older key stores available too. Safe to call often.
void PrepareCrypto();

MaterialReport InspectMaterial(const MaterialPaths &paths,
                               const std::string &password,
                               const std::string &keyPassword,
                               const std::string &bundleName, int64_t now);

}  // namespace flutify
