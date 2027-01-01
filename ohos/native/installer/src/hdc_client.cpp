#include "hdc_client.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <memory>

#include <openssl/bio.h>
#include <openssl/pem.h>
#include <openssl/rand.h>
#include <openssl/rsa.h>
#include <openssl/sha.h>

namespace flutify {
namespace {

// Names follow developtools_hdc, src/common/define_enum.h.
constexpr uint32_t kHandshake = 1;
constexpr uint32_t kChannelClose = 2;
constexpr uint32_t kEcho = 9;
constexpr uint32_t kEchoRaw = 10;
constexpr uint32_t kWakeTask = 12;
constexpr uint32_t kAppCheck = 3501;
constexpr uint32_t kAppBegin = 3502;
constexpr uint32_t kAppData = 3503;
constexpr uint32_t kAppFinish = 3504;

constexpr uint32_t kAuthNone = 0;
constexpr uint32_t kAuthSignature = 2;
constexpr uint32_t kAuthPublicKey = 3;
constexpr uint32_t kAuthOk = 4;
constexpr uint32_t kAuthFail = 5;

constexpr char kBanner[] = "OHOS HDC";
constexpr char kVersion[] = "Ver: 3.2.0c";
// What the device's trust dialog shows as the computer that asks.
constexpr char kHostName[] = "Flutify";
constexpr char kHostSeparator = '\x0C';
constexpr char kRsa3072Sha512[] = "1";

constexpr size_t kHeadSize = 11;
constexpr uint32_t kMaxHead = 1024;
constexpr uint32_t kMaxPacket = 2 * 1024 * 1024;
constexpr uint32_t kVerifyCode = 0x09;
constexpr size_t kTlvField = 16;
constexpr size_t kDataPrefix = 64;
constexpr size_t kSmallChunk = 48 * 1024;
constexpr size_t kLargeChunk = 400 * 1024;

int64_t NowMs() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             std::chrono::steady_clock::now().time_since_epoch())
      .count();
}

// The protocol's fields use the protobuf wire format.
void PutVarint(std::string &out, uint64_t value) {
  while (value >= 0x80) {
    out.push_back(static_cast<char>((value & 0x7F) | 0x80));
    value >>= 7;
  }
  out.push_back(static_cast<char>(value));
}

void PutNumber(std::string &out, uint32_t field, uint64_t value) {
  PutVarint(out, field << 3);
  PutVarint(out, value);
}

void PutText(std::string &out, uint32_t field, const std::string &value) {
  PutVarint(out, (field << 3) | 2);
  PutVarint(out, value.size());
  out += value;
}

struct Fields {
  std::map<uint32_t, uint64_t> numbers;
  std::map<uint32_t, std::string> texts;
  uint64_t Number(uint32_t field) const {
    auto it = numbers.find(field);
    return it == numbers.end() ? 0 : it->second;
  }
  std::string Text(uint32_t field) const {
    auto it = texts.find(field);
    return it == texts.end() ? std::string() : it->second;
  }
};

bool GetVarint(const std::string &in, size_t &at, uint64_t &value) {
  value = 0;
  for (int shift = 0; shift < 64 && at < in.size(); shift += 7) {
    const auto byte = static_cast<uint8_t>(in[at++]);
    value |= static_cast<uint64_t>(byte & 0x7F) << shift;
    if ((byte & 0x80) == 0) return true;
  }
  return false;
}

bool ParseFields(const std::string &in, Fields &out) {
  size_t at = 0;
  while (at < in.size()) {
    uint64_t tag = 0;
    if (!GetVarint(in, at, tag)) return false;
    const auto field = static_cast<uint32_t>(tag >> 3);
    uint64_t value = 0;
    switch (tag & 7) {
      case 0:
        if (!GetVarint(in, at, value)) return false;
        out.numbers[field] = value;
        break;
      case 2:
        if (!GetVarint(in, at, value) || value > in.size() - at) return false;
        out.texts[field] = in.substr(at, value);
        at += value;
        break;
      default:
        return false;
    }
  }
  return true;
}

std::string PadTo(std::string text, size_t width) {
  if (text.size() < width) text.append(width - text.size(), ' ');
  return text;
}

void PutTlv(std::string &out, const std::string &tag, const std::string &value) {
  out += PadTo(tag, kTlvField) + PadTo(std::to_string(value.size()), kTlvField);
  out += value;
}

std::map<std::string, std::string> ParseTlv(const std::string &in) {
  std::map<std::string, std::string> values;
  size_t at = 0;
  while (in.size() - at >= 2 * kTlvField) {
    std::string tag = in.substr(at, kTlvField);
    tag.erase(tag.find_last_not_of(' ') + 1);
    const std::string length = in.substr(at + kTlvField, kTlvField);
    at += 2 * kTlvField;
    size_t size = 0;
    for (char c : length) {
      if (c < '0' || c > '9') break;
      size = size * 10 + static_cast<size_t>(c - '0');
      if (size > in.size()) return values;
    }
    if (size > in.size() - at) return values;
    values[tag] = in.substr(at, size);
    at += size;
  }
  return values;
}

std::string Handshake(uint32_t type, uint32_t session, const std::string &key,
                      const std::string &buffer) {
  std::string out;
  PutText(out, 1, kBanner);
  PutNumber(out, 2, type);
  PutNumber(out, 3, session);
  PutText(out, 4, key);
  PutText(out, 5, buffer);
  PutText(out, 6, kVersion);
  return out;
}

bool Contains(const std::string &text, const char *part) {
  return text.find(part) != std::string::npos;
}

std::string Trimmed(std::string text) {
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.back())))
    text.pop_back();
  size_t from = 0;
  while (from < text.size() &&
         std::isspace(static_cast<unsigned char>(text[from])))
    from++;
  return text.substr(from);
}

// The service's own words when it turns a session away.
HdcResult AuthRefusal(const std::string &words) {
  if (Contains(words, "[E000003]"))
    return {HdcCode::trustDenied, Trimmed(words)};
  if (Contains(words, "[E000010]"))
    return {HdcCode::authFailed, Trimmed(words)};
  return {HdcCode::forbidden, Trimmed(words)};
}

}  // namespace

const char *HdcCodeName(HdcCode code) {
  switch (code) {
    case HdcCode::ok: return "ok";
    case HdcCode::refused: return "refused";
    case HdcCode::notHdc: return "notHdc";
    case HdcCode::trustDenied: return "trustDenied";
    case HdcCode::trustTimeout: return "trustTimeout";
    case HdcCode::authFailed: return "authFailed";
    case HdcCode::forbidden: return "forbidden";
    case HdcCode::lost: return "lost";
    case HdcCode::timeout: return "timeout";
    case HdcCode::installFailed: return "installFailed";
    case HdcCode::fileError: return "fileError";
    case HdcCode::keyError: return "keyError";
    case HdcCode::cancelled: return "cancelled";
  }
  return "lost";
}

HdcClient::HdcClient(int port, std::string keyPath,
                     const std::atomic<bool> &cancelled, HdcTimeouts timeouts)
    : port_(port),
      keyPath_(std::move(keyPath)),
      cancelled_(cancelled),
      timeouts_(timeouts) {}

HdcClient::~HdcClient() {
  if (socket_ >= 0) close(socket_);
  EVP_PKEY_free(key_);
}

HdcResult HdcClient::LoadKey() {
  if (key_ != nullptr) return {};
  if (FILE *file = fopen(keyPath_.c_str(), "rb")) {
    key_ = PEM_read_PrivateKey(file, nullptr, nullptr, nullptr);
    fclose(file);
    if (key_ != nullptr && EVP_PKEY_get_bits(key_) == 3072) return {};
    EVP_PKEY_free(key_);
    key_ = nullptr;
  }
  key_ = EVP_RSA_gen(3072);
  if (key_ == nullptr) return {HdcCode::keyError, "generate"};
  // Written beside the final name first, so a stop halfway leaves no half key.
  const std::string part = keyPath_ + ".part";
  unlink(part.c_str());
  const int fd = open(part.c_str(), O_WRONLY | O_CREAT | O_EXCL, 0600);
  FILE *file = fd < 0 ? nullptr : fdopen(fd, "wb");
  if (file == nullptr) {
    if (fd >= 0) close(fd);
    return {HdcCode::keyError, std::strerror(errno)};
  }
  bool saved = PEM_write_PrivateKey(file, key_, nullptr, nullptr, 0, nullptr,
                                    nullptr) == 1;
  saved = fflush(file) == 0 && saved;
  saved = fsync(fd) == 0 && saved;
  saved = fclose(file) == 0 && saved;
  if (!saved || rename(part.c_str(), keyPath_.c_str()) != 0) {
    const std::string reason = std::strerror(errno);
    unlink(part.c_str());
    return {HdcCode::keyError, reason};
  }
  return {};
}

HdcResult HdcClient::SignToken(const std::string &token,
                               std::string &signature) {
  unsigned char digest[SHA512_DIGEST_LENGTH];
  SHA512(reinterpret_cast<const unsigned char *>(token.data()), token.size(),
         digest);
  std::unique_ptr<EVP_PKEY_CTX, decltype(&EVP_PKEY_CTX_free)> context(
      EVP_PKEY_CTX_new(key_, nullptr), EVP_PKEY_CTX_free);
  size_t size = 0;
  if (!context || EVP_PKEY_sign_init(context.get()) <= 0 ||
      EVP_PKEY_CTX_set_rsa_padding(context.get(), RSA_PKCS1_PSS_PADDING) <= 0 ||
      EVP_PKEY_CTX_set_rsa_pss_saltlen(context.get(), RSA_PSS_SALTLEN_DIGEST) <=
          0 ||
      EVP_PKEY_CTX_set_signature_md(context.get(), EVP_sha512()) <= 0 ||
      EVP_PKEY_sign(context.get(), nullptr, &size, digest, sizeof(digest)) <= 0)
    return {HdcCode::keyError, "sign"};
  std::vector<unsigned char> raw(size);
  if (EVP_PKEY_sign(context.get(), raw.data(), &size, digest,
                    sizeof(digest)) <= 0)
    return {HdcCode::keyError, "sign"};
  std::vector<unsigned char> text(4 * ((size + 2) / 3) + 1);
  const int length =
      EVP_EncodeBlock(text.data(), raw.data(), static_cast<int>(size));
  signature.assign(reinterpret_cast<char *>(text.data()),
                   static_cast<size_t>(length));
  return {};
}

HdcResult HdcClient::WaitFor(short events, int64_t deadline) {
  while (true) {
    if (cancelled_) return {HdcCode::cancelled, ""};
    const int64_t left = deadline - NowMs();
    if (left <= 0) return {HdcCode::timeout, ""};
    pollfd item{socket_, events, 0};
    const int ready = poll(&item, 1, static_cast<int>(std::min<int64_t>(left, 200)));
    if (ready > 0) return {};
    if (ready < 0 && errno != EINTR) return {HdcCode::lost, std::strerror(errno)};
  }
}

HdcResult HdcClient::Open() {
  socket_ = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
  if (socket_ < 0) return {HdcCode::lost, std::strerror(errno)};
  int on = 1;
  setsockopt(socket_, IPPROTO_TCP, TCP_NODELAY, &on, sizeof(on));
  sockaddr_in address{};
  address.sin_family = AF_INET;
  address.sin_port = htons(static_cast<uint16_t>(port_));
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (connect(socket_, reinterpret_cast<sockaddr *>(&address),
              sizeof(address)) == 0)
    return {};
  if (errno != EINPROGRESS) return {HdcCode::refused, std::strerror(errno)};
  auto waited = WaitFor(POLLOUT, NowMs() + timeouts_.connectMs);
  if (waited.code == HdcCode::cancelled) return waited;
  if (!waited.ok()) return {HdcCode::refused, waited.detail};
  int error = 0;
  socklen_t size = sizeof(error);
  getsockopt(socket_, SOL_SOCKET, SO_ERROR, &error, &size);
  if (error != 0) return {HdcCode::refused, std::strerror(error)};
  return {};
}

HdcResult HdcClient::Send(uint32_t channel, uint32_t command,
                          const std::string &data) {
  std::string protect;
  PutNumber(protect, 1, channel);
  PutNumber(protect, 2, command);
  PutNumber(protect, 3, 0);
  PutNumber(protect, 4, kVerifyCode);
  const auto headSize = static_cast<uint16_t>(protect.size());
  const auto dataSize = static_cast<uint32_t>(data.size());
  std::string packet = {'H', 'W', 0, 0, 1};
  packet.push_back(static_cast<char>(headSize >> 8));
  packet.push_back(static_cast<char>(headSize));
  for (int shift = 24; shift >= 0; shift -= 8)
    packet.push_back(static_cast<char>(dataSize >> shift));
  packet += protect;
  packet += data;
  size_t sent = 0;
  while (sent < packet.size()) {
    const ssize_t count = send(socket_, packet.data() + sent,
                               packet.size() - sent, MSG_NOSIGNAL);
    if (count > 0) {
      sent += static_cast<size_t>(count);
      continue;
    }
    if (count < 0 && errno == EINTR) continue;
    if (count < 0 && errno != EAGAIN && errno != EWOULDBLOCK)
      return {HdcCode::lost, std::strerror(errno)};
    auto waited = WaitFor(POLLOUT, NowMs() + timeouts_.answerMs);
    if (!waited.ok()) return waited;
  }
  return {};
}

HdcResult HdcClient::ReadExactly(char *data, size_t size, int64_t deadline) {
  size_t got = 0;
  while (got < size) {
    const ssize_t count = recv(socket_, data + got, size - got, 0);
    if (count > 0) {
      got += static_cast<size_t>(count);
      continue;
    }
    if (count == 0) return {HdcCode::lost, "closed"};
    if (errno == EINTR) continue;
    if (errno != EAGAIN && errno != EWOULDBLOCK)
      return {HdcCode::lost, std::strerror(errno)};
    auto waited = WaitFor(POLLIN, deadline);
    if (!waited.ok()) return waited;
  }
  return {};
}

HdcResult HdcClient::Receive(Packet &packet, int64_t deadline) {
  unsigned char head[kHeadSize];
  auto read = ReadExactly(reinterpret_cast<char *>(head), sizeof(head), deadline);
  if (!read.ok()) return read;
  const uint32_t headSize = (head[5] << 8) | head[6];
  const uint32_t dataSize = (static_cast<uint32_t>(head[7]) << 24) |
                            (head[8] << 16) | (head[9] << 8) | head[10];
  if (head[0] != 'H' || head[1] != 'W' || headSize == 0 ||
      headSize > kMaxHead || dataSize > kMaxPacket)
    return {HdcCode::notHdc, ""};
  std::string protect(headSize, '\0');
  read = ReadExactly(protect.data(), headSize, deadline);
  if (!read.ok()) return read;
  Fields fields;
  if (!ParseFields(protect, fields) || fields.Number(4) != kVerifyCode)
    return {HdcCode::notHdc, ""};
  packet.channel = static_cast<uint32_t>(fields.Number(1));
  packet.command = static_cast<uint32_t>(fields.Number(2));
  packet.data.assign(dataSize, '\0');
  return ReadExactly(packet.data.data(), dataSize, deadline);
}

HdcResult HdcClient::Connect(const std::function<void()> &onTrustAsked) {
  auto step = LoadKey();
  if (!step.ok()) return step;
  step = Open();
  if (!step.ok()) return step;
  if (RAND_bytes(reinterpret_cast<unsigned char *>(&session_),
                 sizeof(session_)) != 1)
    return {HdcCode::keyError, "random"};
  // No other feature is offered, so the session stays the plain one the
  // oldest supported service understands.
  std::string hello;
  PutTlv(hello, "authtype", kRsa3072Sha512);
  const std::string target = "127.0.0.1:" + std::to_string(port_);
  step = Send(0, kHandshake, Handshake(kAuthNone, session_, target, hello));
  if (!step.ok()) return step;

  bool answered = false;
  bool trustAsked = false;
  int64_t deadline = NowMs() + timeouts_.answerMs;
  while (true) {
    Packet packet;
    step = Receive(packet, deadline);
    if (step.code == HdcCode::timeout)
      return {trustAsked ? HdcCode::trustTimeout
              : answered ? HdcCode::timeout
                         : HdcCode::notHdc,
              ""};
    if (step.code == HdcCode::lost && !answered)
      return {HdcCode::notHdc, step.detail};
    if (!step.ok()) return step;
    if (packet.command != kHandshake) continue;
    Fields fields;
    if (!ParseFields(packet.data, fields) || fields.Text(1) != kBanner)
      return {HdcCode::notHdc, ""};
    answered = true;
    const std::string buffer = fields.Text(5);
    switch (fields.Number(2)) {
      case kAuthPublicKey: {
        std::unique_ptr<BIO, decltype(&BIO_free)> memory(BIO_new(BIO_s_mem()),
                                                         BIO_free);
        char *text = nullptr;
        if (!memory || PEM_write_bio_PUBKEY(memory.get(), key_) != 1)
          return {HdcCode::keyError, "public"};
        const long size = BIO_get_mem_data(memory.get(), &text);
        step = Send(0, kHandshake,
                    Handshake(kAuthPublicKey, session_, target,
                              std::string(kHostName) + kHostSeparator +
                                  std::string(text, static_cast<size_t>(size))));
        if (!step.ok()) return step;
        deadline = NowMs() + timeouts_.answerMs;
        break;
      }
      case kAuthSignature: {
        std::string signature;
        step = SignToken(buffer, signature);
        if (!step.ok()) return step;
        step = Send(0, kHandshake,
                    Handshake(kAuthSignature, session_, target, signature));
        if (!step.ok()) return step;
        deadline = NowMs() + timeouts_.answerMs;
        break;
      }
      case kAuthOk: {
        auto values = ParseTlv(buffer);
        if (values["daemonauthstatus"] != "DAEMON_UNAUTH") return {};
        const std::string words = values["emgmsg"];
        if (!Contains(words, "[E000002]")) return AuthRefusal(words);
        if (!trustAsked) {
          trustAsked = true;
          deadline = NowMs() + timeouts_.trustMs;
          if (onTrustAsked) onTrustAsked();
        }
        break;
      }
      case kAuthFail:
        return AuthRefusal(buffer);
      default:
        return {HdcCode::forbidden, ""};
    }
  }
}

HdcResult HdcClient::Install(const std::string &hapPath,
                             const std::function<void(double)> &onSent) {
  std::unique_ptr<FILE, decltype(&fclose)> file(fopen(hapPath.c_str(), "rb"),
                                                fclose);
  struct stat info {};
  if (!file || fstat(fileno(file.get()), &info) != 0 || info.st_size <= 0)
    return {HdcCode::fileError, std::strerror(errno)};
  const auto total = static_cast<uint64_t>(info.st_size);

  uint32_t channel = 0;
  if (RAND_bytes(reinterpret_cast<unsigned char *>(&channel),
                 sizeof(channel)) != 1)
    return {HdcCode::keyError, "random"};
  channel |= 1;
  char name[32];
  snprintf(name, sizeof(name), "flutify_%08x.hap", channel);

  std::string config;
  PutNumber(config, 1, total);
  PutNumber(config, 2, 0);
  PutNumber(config, 3, 0);
  PutText(config, 4, "-r");
  PutText(config, 5, name);
  PutText(config, 6, name);
  PutNumber(config, 7, 0);
  PutNumber(config, 8, 0);
  PutNumber(config, 9, 0);
  PutText(config, 10, "install");
  PutText(config, 11, "");
  PutText(config, 12, "");
  PutText(config, 13, "");
  // The service only takes a package on a channel it has set up before.
  auto step = Send(channel, kWakeTask, "");
  if (!step.ok()) return step;
  step = Send(channel, kAppCheck, config);
  if (!step.ok()) return step;

  std::string words;
  size_t chunk = kSmallChunk;
  int64_t deadline = NowMs() + timeouts_.answerMs;
  bool sent = false;
  while (true) {
    Packet packet;
    step = Receive(packet, deadline);
    if (!step.ok()) {
      if (step.code == HdcCode::lost && !words.empty())
        return {HdcCode::installFailed, Trimmed(words)};
      return step;
    }
    if (packet.command == kEcho || packet.command == kEchoRaw) {
      // The first byte of an echo is its level.
      const size_t skip = packet.command == kEcho ? 1 : 0;
      if (packet.data.size() > skip) words += packet.data.substr(skip) + "\n";
      continue;
    }
    if (packet.channel != channel) continue;
    if (packet.command == kChannelClose) {
      if (words.empty()) return {HdcCode::lost, "closed"};
      return {Contains(words, "[E00C001]") || Contains(words, "not allowed")
                  ? HdcCode::forbidden
                  : HdcCode::installFailed,
              Trimmed(words)};
    }
    if (packet.command == kAppFinish) {
      if (packet.data.size() > 2) words += packet.data.substr(2);
      // The status byte before the words is not reliable, hdc's own host goes
      // by the words too.
      if (Contains(words, "successfully") && !Contains(words, "error:"))
        return {HdcCode::ok, Trimmed(words)};
      return {HdcCode::installFailed, Trimmed(words)};
    }
    if (packet.command != kAppBegin || sent) continue;
    if (!packet.data.empty() && (packet.data[0] & 1) != 0) chunk = kLargeChunk;
    std::string body;
    for (uint64_t offset = 0; offset < total;) {
      const size_t size =
          static_cast<size_t>(std::min<uint64_t>(chunk, total - offset));
      body.clear();
      PutNumber(body, 1, offset);
      PutNumber(body, 2, 0);
      PutNumber(body, 3, size);
      PutNumber(body, 4, size);
      body.resize(kDataPrefix + size);
      if (fread(body.data() + kDataPrefix, 1, size, file.get()) != size)
        return {HdcCode::fileError, "short read"};
      step = Send(channel, kAppData, body);
      if (!step.ok()) return step;
      offset += size;
      if (onSent) onSent(static_cast<double>(offset) / static_cast<double>(total));
    }
    sent = true;
    deadline = NowMs() + timeouts_.installMs;
  }
}

}  // namespace flutify
