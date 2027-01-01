// A small client for the debugging service (hdcd) of the device Flutify runs
// on. It speaks the public OpenHarmony hdc protocol and can do exactly two
// things: ask the device to trust this app's key, and install one HAP. There is
// deliberately no way to run a command or to reach another device through it.
#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include <openssl/evp.h>

namespace flutify {

enum class HdcCode {
  ok,
  refused,        // Nothing listens on the port: wireless debugging is off.
  notHdc,         // Something else answered.
  trustDenied,    // The person said no in the system dialog.
  trustTimeout,   // The dialog was not answered.
  authFailed,     // The device did not accept the key's signature.
  forbidden,      // The device's own policy does not allow this.
  lost,           // The connection ended halfway.
  timeout,        // The device stopped answering.
  installFailed,  // The system refused the package; detail holds its words.
  fileError,      // The package could not be read.
  keyError,       // The app's own key could not be made or read.
  cancelled,
};

const char *HdcCodeName(HdcCode code);

struct HdcResult {
  HdcCode code = HdcCode::ok;
  std::string detail;
  bool ok() const { return code == HdcCode::ok; }
};

struct HdcTimeouts {
  int connectMs = 5000;
  int answerMs = 15000;
  int trustMs = 180000;
  int installMs = 300000;
};

class HdcClient {
 public:
  // [keyPath] is where this app keeps its own key. It is made on first use.
  HdcClient(int port, std::string keyPath, const std::atomic<bool> &cancelled,
            HdcTimeouts timeouts = {});
  ~HdcClient();
  HdcClient(const HdcClient &) = delete;
  HdcClient &operator=(const HdcClient &) = delete;

  // [onTrustAsked] runs when the device has put up its trust dialog.
  HdcResult Connect(const std::function<void()> &onTrustAsked);

  // [onSent] gets the share of the file that was handed over, 0 to 1.
  HdcResult Install(const std::string &hapPath,
                    const std::function<void(double)> &onSent);

 private:
  struct Packet {
    uint32_t channel = 0;
    uint32_t command = 0;
    std::string data;
  };

  HdcResult Open();
  HdcResult LoadKey();
  HdcResult Send(uint32_t channel, uint32_t command, const std::string &data);
  HdcResult Receive(Packet &packet, int64_t deadline);
  HdcResult ReadExactly(char *data, size_t size, int64_t deadline);
  HdcResult WaitFor(short events, int64_t deadline);
  HdcResult SignToken(const std::string &token, std::string &signature);

  int port_;
  std::string keyPath_;
  const std::atomic<bool> &cancelled_;
  HdcTimeouts timeouts_;
  int socket_ = -1;
  uint32_t session_ = 0;
  EVP_PKEY *key_ = nullptr;
};

}  // namespace flutify
