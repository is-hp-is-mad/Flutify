#include "jump_list.h"

#include <flutter/standard_method_codec.h>
#include <propkey.h>
#include <propvarutil.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <algorithm>
#include <iterator>

#include "media_identity.h"
#include "resource.h"
#include "utils.h"

namespace jump_list {
namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

std::wstring Widen(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int length = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring result(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        result.data(), length);
  return result;
}

std::wstring ExecutablePath() {
  wchar_t path[32768]{};
  const DWORD length = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  return length > 0 && length < ARRAYSIZE(path) ? std::wstring(path, length)
                                                : std::wstring();
}

int IconFor(const std::string& uri) {
  if (uri == "flutify:toggle") return IDI_JUMP_PLAY_PAUSE;
  if (uri == "flutify:next") return IDI_JUMP_NEXT;
  if (uri == "flutify:previous") return IDI_JUMP_PREVIOUS;
  return IDI_JUMP_MUSIC;
}

// The URI is the only argument. Both kinds consist of letters, digits, colons
// and dashes, anything else is refused, so it needs no quoting.
bool IsSafeUri(const std::string& uri) {
  return !uri.empty() && std::all_of(uri.begin(), uri.end(), [](char c) {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') ||
           (c >= 'A' && c <= 'Z') || c == ':' || c == '-';
  });
}

HRESULT CreateLink(const Entry& entry, const std::wstring& executable,
                   IShellLinkW** out) {
  ComPtr<IShellLinkW> link;
  HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&link));
  if (FAILED(hr)) return hr;
  if (FAILED(hr = link->SetPath(executable.c_str()))) return hr;
  if (FAILED(hr = link->SetArguments(Widen(entry.uri).c_str()))) return hr;
  // A negative index is a resource id.
  if (FAILED(hr = link->SetIconLocation(executable.c_str(),
                                        -IconFor(entry.uri)))) {
    return hr;
  }
  // The name shown in the list comes from the title property, not from the
  // link itself.
  ComPtr<IPropertyStore> properties;
  if (FAILED(hr = link.As(&properties))) return hr;
  PROPVARIANT title{};
  if (FAILED(hr = InitPropVariantFromString(entry.label.c_str(), &title))) {
    return hr;
  }
  hr = properties->SetValue(PKEY_Title, title);
  PropVariantClear(&title);
  if (FAILED(hr)) return hr;
  if (FAILED(hr = properties->Commit())) return hr;
  *out = link.Detach();
  return S_OK;
}

HRESULT CreateCollection(const std::vector<Entry>& entries,
                         const std::wstring& executable, IObjectArray** out,
                         UINT* count) {
  *count = 0;
  ComPtr<IObjectCollection> collection;
  HRESULT hr = CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&collection));
  if (FAILED(hr)) return hr;
  for (const auto& entry : entries) {
    if (!IsSafeUri(entry.uri) || entry.label.empty()) continue;
    ComPtr<IShellLinkW> link;
    if (FAILED(hr = CreateLink(entry, executable, &link))) return hr;
    if (FAILED(hr = collection->AddObject(link.Get()))) return hr;
    ++*count;
  }
  return collection.CopyTo(out);
}

std::vector<std::string> RemovedUris(IObjectArray* removed) {
  std::vector<std::string> result;
  UINT count = 0;
  if (removed == nullptr || FAILED(removed->GetCount(&count))) return result;
  for (UINT i = 0; i < count; ++i) {
    ComPtr<IShellLinkW> link;
    if (FAILED(removed->GetAt(i, IID_PPV_ARGS(&link)))) continue;
    wchar_t arguments[INFOTIPSIZE]{};
    if (FAILED(link->GetArguments(arguments, ARRAYSIZE(arguments)))) continue;
    result.push_back(Utf8FromUtf16(arguments));
  }
  return result;
}

std::vector<Entry> ReadEntries(const EncodableMap& map, const char* key) {
  std::vector<Entry> entries;
  const auto it = map.find(EncodableValue(key));
  if (it == map.end()) return entries;
  const auto* list = std::get_if<EncodableList>(&it->second);
  if (list == nullptr) return entries;
  for (const auto& value : *list) {
    const auto* item = std::get_if<EncodableMap>(&value);
    if (item == nullptr) continue;
    const auto uri = item->find(EncodableValue("uri"));
    const auto label = item->find(EncodableValue("label"));
    if (uri == item->end() || label == item->end()) continue;
    const auto* uri_text = std::get_if<std::string>(&uri->second);
    const auto* label_text = std::get_if<std::string>(&label->second);
    if (uri_text == nullptr || label_text == nullptr) continue;
    entries.push_back({*uri_text, Widen(*label_text)});
  }
  return entries;
}

}  // namespace

HRESULT Update(const std::vector<Entry>& commands,
               const std::vector<Entry>& recents,
               const std::wstring& recent_title,
               std::vector<std::string>* removed) {
  ComPtr<ICustomDestinationList> list;
  HRESULT hr = CoCreateInstance(CLSID_DestinationList, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list));
  if (FAILED(hr)) return hr;
  if (commands.empty() && recents.empty()) {
    hr = list->DeleteList(media_identity::kAppId);
    // Nothing to delete is as good as deleted.
    return hr == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND) ? S_OK : hr;
  }

  const std::wstring executable = ExecutablePath();
  if (executable.empty()) return E_FAIL;
  if (FAILED(hr = list->SetAppID(media_identity::kAppId))) return hr;
  UINT slots = 0;
  ComPtr<IObjectArray> removed_items;
  if (FAILED(hr = list->BeginList(&slots, IID_PPV_ARGS(&removed_items)))) {
    return hr;
  }
  *removed = RemovedUris(removed_items.Get());

  // A category with an entry the user removed is refused as a whole.
  std::vector<Entry> allowed;
  std::copy_if(recents.begin(), recents.end(), std::back_inserter(allowed),
               [removed](const Entry& entry) {
                 return std::find(removed->begin(), removed->end(),
                                  entry.uri) == removed->end();
               });
  UINT count = 0;
  ComPtr<IObjectArray> items;
  if (SUCCEEDED(CreateCollection(allowed, executable, &items, &count)) &&
      count > 0) {
    // Refused when the user has turned off "recently opened items" in Windows
    // settings; the commands still appear then.
    list->AppendCategory(recent_title.c_str(), items.Get());
  }
  ComPtr<IObjectArray> tasks;
  hr = CreateCollection(commands, executable, &tasks, &count);
  if (SUCCEEDED(hr) && count > 0) hr = list->AddUserTasks(tasks.Get());
  if (FAILED(hr)) {
    list->AbortList();
    return hr;
  }
  return list->CommitList();
}

std::unique_ptr<flutter::MethodChannel<EncodableValue>> CreateChannel(
    flutter::BinaryMessenger* messenger) {
  auto channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "flutify/icon_menu",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "update") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("bad_args", "Expected a map");
      return;
    }
    std::wstring title;
    if (const auto it = args->find(EncodableValue("recentTitle"));
        it != args->end()) {
      if (const auto* text = std::get_if<std::string>(&it->second)) {
        title = Widen(*text);
      }
    }
    std::vector<std::string> removed;
    const HRESULT hr = Update(ReadEntries(*args, "commands"),
                              ReadEntries(*args, "recents"), title, &removed);
    if (FAILED(hr)) {
      char message[32];
      sprintf_s(message, "0x%08lX", static_cast<unsigned long>(hr));
      result->Error("jump_list", message);
      return;
    }
    EncodableList uris;
    for (const auto& uri : removed) uris.push_back(EncodableValue(uri));
    result->Success(EncodableValue(uris));
  });
  return channel;
}

}  // namespace jump_list
