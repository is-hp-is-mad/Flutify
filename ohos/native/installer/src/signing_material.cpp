#include "signing_material.h"

#include <algorithm>
#include <cstdio>
#include <ctime>
#include <memory>
#include <mutex>
#include <vector>

#include <openssl/bio.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/pkcs12.h>
#include <openssl/pkcs7.h>
#include <openssl/provider.h>
#include <openssl/x509.h>

#include "profile_info.h"
#include "profile_verify.h"

namespace flutify {
namespace {

template <typename T, void (*F)(T *)>
struct Freed {
  void operator()(T *value) const { F(value); }
};
void FreeBio(BIO *bio) { BIO_free(bio); }

using BioPtr = std::unique_ptr<BIO, Freed<BIO, FreeBio>>;
using CertPtr = std::unique_ptr<X509, Freed<X509, X509_free>>;
using KeyPtr = std::unique_ptr<EVP_PKEY, Freed<EVP_PKEY, EVP_PKEY_free>>;
using StorePtr = std::unique_ptr<PKCS12, Freed<PKCS12, PKCS12_free>>;
using SignedPtr = std::unique_ptr<PKCS7, Freed<PKCS7, PKCS7_free>>;

int64_t Seconds(const ASN1_TIME *time) {
  tm parts{};
  return ASN1_TIME_to_tm(time, &parts) == 1 ? static_cast<int64_t>(timegm(&parts))
                                            : 0;
}

std::vector<CertPtr> ReadCertificates(BIO *bio) {
  std::vector<CertPtr> certificates;
  while (X509 *one = PEM_read_bio_X509(bio, nullptr, nullptr, nullptr))
    certificates.emplace_back(one);
  ERR_clear_error();
  return certificates;
}

enum class KeySearch { found, notHere, locked };

// Looks through one level of bags, key stores may nest them.
KeySearch FindKey(const STACK_OF(PKCS12_SAFEBAG) * bags,
                  const std::string &password, const X509 *certificate,
                  std::string &alias) {
  auto result = KeySearch::notHere;
  for (int i = 0; i < sk_PKCS12_SAFEBAG_num(bags); i++) {
    const PKCS12_SAFEBAG *bag = sk_PKCS12_SAFEBAG_value(bags, i);
    KeyPtr key;
    switch (PKCS12_SAFEBAG_get_nid(bag)) {
      case NID_keyBag:
        key.reset(EVP_PKCS82PKEY(PKCS12_SAFEBAG_get0_p8inf(bag)));
        break;
      case NID_pkcs8ShroudedKeyBag: {
        PKCS8_PRIV_KEY_INFO *info = PKCS12_decrypt_skey(
            bag, password.c_str(), static_cast<int>(password.size()));
        if (info == nullptr) {
          result = KeySearch::locked;
          continue;
        }
        key.reset(EVP_PKCS82PKEY(info));
        PKCS8_PRIV_KEY_INFO_free(info);
        break;
      }
      case NID_safeContentsBag: {
        const auto inner = FindKey(PKCS12_SAFEBAG_get0_safes(bag), password,
                                   certificate, alias);
        if (inner == KeySearch::found) return inner;
        if (inner == KeySearch::locked) result = inner;
        continue;
      }
      default:
        continue;
    }
    if (!key || X509_check_private_key(certificate, key.get()) != 1) continue;
    char *name = PKCS12_get_friendlyname(const_cast<PKCS12_SAFEBAG *>(bag));
    alias = name == nullptr ? "" : name;
    OPENSSL_free(name);
    return KeySearch::found;
  }
  return result;
}

KeySearch FindKey(PKCS12 *store, const std::string &password,
                  const std::string &keyPassword, const X509 *certificate,
                  std::string &alias) {
  auto result = KeySearch::notHere;
  STACK_OF(PKCS7) *safes = PKCS12_unpack_authsafes(store);
  for (int i = 0; i < sk_PKCS7_num(safes); i++) {
    PKCS7 *safe = sk_PKCS7_value(safes, i);
    STACK_OF(PKCS12_SAFEBAG) *bags = nullptr;
    if (PKCS7_type_is_data(safe)) {
      bags = PKCS12_unpack_p7data(safe);
    } else if (PKCS7_type_is_encrypted(safe)) {
      bags = PKCS12_unpack_p7encdata(safe, password.c_str(),
                                     static_cast<int>(password.size()));
    }
    const auto one = FindKey(bags, keyPassword, certificate, alias);
    sk_PKCS12_SAFEBAG_pop_free(bags, PKCS12_SAFEBAG_free);
    if (one == KeySearch::notHere) continue;
    result = one;
    if (one == KeySearch::found) break;
  }
  sk_PKCS7_pop_free(safes, PKCS7_free);
  ERR_clear_error();
  return result;
}

std::string KeyId(const X509 *certificate) {
  unsigned char digest[EVP_MAX_MD_SIZE];
  unsigned int size = 0;
  if (X509_pubkey_digest(certificate, EVP_sha256(), digest, &size) != 1)
    return "";
  std::string text;
  for (unsigned int i = 0; i < size; i++) {
    char byte[3];
    snprintf(byte, sizeof(byte), "%02x", digest[i]);
    text += byte;
  }
  return text;
}

bool ReadProfile(const std::string &path, std::string &content) {
  BioPtr file(BIO_new_file(path.c_str(), "rb"));
  if (!file) return false;
  SignedPtr wrapped(d2i_PKCS7_bio(file.get(), nullptr));
  if (!wrapped || !PKCS7_type_is_signed(wrapped.get())) return false;
  // The device checks who issued the profile. What matters here is that its
  // content is whole.
  BioPtr out(BIO_new(BIO_s_mem()));
  if (PKCS7_verify(wrapped.get(), nullptr, nullptr, nullptr, out.get(),
                   PKCS7_NOVERIFY | PKCS7_BINARY) != 1)
    return false;
  char *text = nullptr;
  const long size = BIO_get_mem_data(out.get(), &text);
  content.assign(text, static_cast<size_t>(std::max(size, 0L)));
  return !content.empty();
}

}  // namespace

void PrepareCrypto() {
  static std::once_flag once;
  std::call_once(once, [] {
    OPENSSL_init_crypto(OPENSSL_INIT_NO_LOAD_CONFIG, nullptr);
    OSSL_PROVIDER_load(nullptr, "default");
    OSSL_PROVIDER_load(nullptr, "legacy");
  });
}

MaterialReport InspectMaterial(const MaterialPaths &paths,
                               const std::string &password,
                               const std::string &keyPassword,
                               const std::string &bundleName, int64_t now) {
  PrepareCrypto();
  MaterialReport report;
  const auto fail = [&report](const char *code) {
    ERR_clear_error();
    report.code = code;
    return report;
  };

  BioPtr storeFile(BIO_new_file(paths.keyStore.c_str(), "rb"));
  StorePtr store(storeFile ? d2i_PKCS12_bio(storeFile.get(), nullptr) : nullptr);
  if (!store) return fail("keyStoreUnreadable");
  if (PKCS12_mac_present(store.get()) &&
      PKCS12_verify_mac(store.get(), password.c_str(),
                        static_cast<int>(password.size())) != 1)
    return fail("passwordWrong");

  BioPtr certificateFile(BIO_new_file(paths.certificate.c_str(), "rb"));
  if (!certificateFile) return fail("certificateUnreadable");
  const auto certificates = ReadCertificates(certificateFile.get());
  if (certificates.empty()) return fail("certificateUnreadable");

  // The file holds the whole chain, in either order. The app's own
  // certificate is the one the key belongs to.
  const X509 *own = nullptr;
  bool locked = false;
  for (const auto &certificate : certificates) {
    const auto search =
        FindKey(store.get(), password,
                keyPassword.empty() ? password : keyPassword, certificate.get(),
                report.alias);
    if (search == KeySearch::locked) locked = true;
    if (search != KeySearch::found) continue;
    own = certificate.get();
    break;
  }
  if (own == nullptr) return fail(locked ? "keyPasswordWrong" : "keyMismatch");
  if (report.alias.empty()) return fail("keyStoreUnreadable");
  report.keyId = KeyId(own);

  std::string content;
  OHOS::SignatureTools::ProfileInfo info;
  if (!ReadProfile(paths.profile, content) ||
      OHOS::SignatureTools::ParseProvision(content, info) !=
          OHOS::SignatureTools::PROVISION_OK)
    return fail("profileUnreadable");
  const bool debug = info.type == OHOS::SignatureTools::DEBUG;
  report.profileType = debug ? "debug" : "release";
  report.bundleName = info.bundleInfo.bundleName;
  report.deviceCount = static_cast<int>(info.debugInfo.deviceIds.size());

  const std::string &named = debug ? info.bundleInfo.developmentCertificate
                                   : info.bundleInfo.distributionCertificate;
  BioPtr namedText(BIO_new_mem_buf(named.data(), static_cast<int>(named.size())));
  const auto namedCertificates = ReadCertificates(namedText.get());
  const bool covered =
      std::any_of(namedCertificates.begin(), namedCertificates.end(),
                  [own](const CertPtr &one) { return X509_cmp(one.get(), own) == 0; });
  if (!covered) return fail("profileMismatch");

  report.validFrom = Seconds(X509_get0_notBefore(own));
  report.validUntil = Seconds(X509_get0_notAfter(own));
  if (info.validity.notBefore > 0)
    report.validFrom = std::max(report.validFrom, info.validity.notBefore);
  if (info.validity.notAfter > 0)
    report.validUntil = std::min(report.validUntil, info.validity.notAfter);
  if (report.bundleName != bundleName) return fail("bundleMismatch");
  if (now >= report.validUntil) return fail("expired");
  if (now < report.validFrom) return fail("notYetValid");
  return report;
}

}  // namespace flutify
