// Runs the installer library on a computer, for tool/ohos/test_installer.py.
#include <unistd.h>

#include <atomic>
#include <csignal>
#include <cstdio>
#include <ctime>
#include <cstdlib>
#include <string>

#include "hap_signer.h"
#include "hdc_client.h"
#include "signing_material.h"

namespace {
std::atomic<bool> cancelled{false};

int Report(const flutify::HdcResult &result) {
  printf("%s\n%s\n", flutify::HdcCodeName(result.code), result.detail.c_str());
  return result.ok() ? 0 : 1;
}
}  // namespace

int main(int argc, char **argv) {
  using namespace flutify;
  const std::string command = argc > 1 ? argv[1] : "";
  signal(SIGTERM, [](int) { cancelled = true; });
  if (command == "inspect" && argc == 9) {
    const auto report =
        InspectMaterial({argv[2], argv[3], argv[4]}, argv[5], argv[6], argv[7],
                        argv[8][0] == '0' ? time(nullptr) : atoll(argv[8]));
    printf("%s\n%s\n%s\n%s\n%lld\n%lld\n%d\n%s\n", report.code.c_str(),
           report.alias.c_str(), report.bundleName.c_str(),
           report.profileType.c_str(), static_cast<long long>(report.validFrom),
           static_cast<long long>(report.validUntil), report.deviceCount,
           report.keyId.c_str());
    return report.code == "ok" ? 0 : 1;
  }
  if (command == "sign" && argc == 10) {
    const auto code = SignHapFile({{argv[2], argv[3], argv[4]}, argv[5],
                                   argv[6], argv[7], argv[8], argv[9]});
    printf("%s\n", code.c_str());
    return code == "ok" ? 0 : 1;
  }
  if ((command == "connect" || command == "install") && argc >= 5) {
    HdcTimeouts timeouts;
    timeouts.connectMs = 1000;
    timeouts.answerMs = 2000;
    timeouts.trustMs = atoi(argv[4]);
    timeouts.installMs = 10000;
    HdcClient client(atoi(argv[2]), argv[3], cancelled, timeouts);
    const auto connected = client.Connect([] {
      printf("trust\n");
      fflush(stdout);
    });
    if (!connected.ok() || command == "connect") return Report(connected);
    return Report(client.Install(argv[5], [](double) {}));
  }
  fprintf(stderr, "unknown command\n");
  return 2;
}
