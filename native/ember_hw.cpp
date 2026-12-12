// Ember's whole view of the hardware, as one small DLL the app calls through
// dart:ffi. It carries no driver of its own. It talks to three things that
// are already on an Intel NUC:
//
//   1. the firmware's WMI object CISD_WMI (namespace root\WMI), for the
//      lights and for the firmware's own fan and power presets;
//   2. Intel's NUC Performance Driver (ACPI\INTC1036), for fan speeds, the
//      fan table in the embedded controller and the processor power limits;
//   3. ordinary Windows counters and the NVIDIA driver's own library, for
//      the monitor.
//
// Every function returns 0 on success and a negative stage code otherwise;
// the Windows error or HRESULT that caused it goes out through `detail`.
// Text goes out as UTF-8 JSON into a caller-owned buffer.

#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <initguid.h>
#include <oleauto.h>
#include <pdh.h>
#include <pdhmsg.h>
#include <setupapi.h>
#include <shellapi.h>
#include <wbemidl.h>

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <mutex>
#include <string>
#include <vector>

#define EMBER_API extern "C" __declspec(dllexport)

namespace {

// {1ACD3A40-C4DB-4542-9C73-9898B0D8FF6E}: the device interface the NUC
// Performance Driver registers.
DEFINE_GUID(kPerformanceDriver, 0x1acd3a40, 0xc4db, 0x4542, 0x9c, 0x73, 0x98,
            0x98, 0xb0, 0xd8, 0xff, 0x6e);

enum Stage : int32_t {
  kOk = 0,
  kBadArgument = -1,
  kComInit = -2,
  kWmiConnect = -3,
  kWmiClass = -4,
  kWmiMethod = -5,
  kWmiInput = -6,
  kWmiInstance = -7,
  kWmiExec = -8,
  kWmiOutput = -9,
  kBufferTooSmall = -10,
  kDriverMissing = -11,
  kDriverOpen = -12,
  kDriverRefused = -13,
  kDriverIo = -14,
  kFailed = -15,
};

// ---------------------------------------------------------------------------
// Text

std::string Utf8(const wchar_t* text, int length = -1) {
  if (text == nullptr) return {};
  const int size =
      ::WideCharToMultiByte(CP_UTF8, 0, text, length, nullptr, 0, nullptr,
                            nullptr);
  if (size <= 0) return {};
  std::string out(static_cast<size_t>(size), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, text, length, out.data(), size, nullptr,
                        nullptr);
  if (length < 0 && !out.empty() && out.back() == '\0') out.pop_back();
  return out;
}

std::wstring Wide(const char* text) {
  if (text == nullptr) return {};
  const int size = ::MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
  if (size <= 0) return {};
  std::wstring out(static_cast<size_t>(size), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text, -1, out.data(), size);
  if (!out.empty() && out.back() == L'\0') out.pop_back();
  return out;
}

void JsonString(std::string& out, const std::string& text) {
  out.push_back('"');
  for (const unsigned char c : text) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (c < 0x20) {
          char buffer[8];
          snprintf(buffer, sizeof(buffer), "\\u%04x", c);
          out += buffer;
        } else {
          out.push_back(static_cast<char>(c));
        }
    }
  }
  out.push_back('"');
}

void JsonKey(std::string& out, const char* key) {
  if (!out.empty() && out.back() != '{' && out.back() != '[') out.push_back(',');
  JsonString(out, key);
  out.push_back(':');
}

void JsonText(std::string& out, const char* key, const std::string& value) {
  JsonKey(out, key);
  JsonString(out, value);
}

void JsonNumber(std::string& out, const char* key, double value) {
  JsonKey(out, key);
  char buffer[40];
  snprintf(buffer, sizeof(buffer), "%.3f", value);
  out += buffer;
}

void JsonInt(std::string& out, const char* key, long long value) {
  JsonKey(out, key);
  out += std::to_string(value);
}

int32_t CopyOut(const std::string& text, char* out, int32_t capacity) {
  if (out == nullptr || capacity <= 0) return kBadArgument;
  if (text.size() + 1 > static_cast<size_t>(capacity)) return kBufferTooSmall;
  memcpy(out, text.c_str(), text.size() + 1);
  return kOk;
}

void SetDetail(uint32_t* detail, uint32_t value) {
  if (detail != nullptr) *detail = value;
}

// ---------------------------------------------------------------------------
// COM helpers

template <typename T>
class Ref {
 public:
  Ref() = default;
  Ref(const Ref&) = delete;
  Ref& operator=(const Ref&) = delete;
  ~Ref() { Reset(); }
  T* get() const { return pointer_; }
  T* operator->() const { return pointer_; }
  T** Receive() {
    Reset();
    return &pointer_;
  }
  explicit operator bool() const { return pointer_ != nullptr; }
  void Reset() {
    if (pointer_ != nullptr) {
      pointer_->Release();
      pointer_ = nullptr;
    }
  }

 private:
  T* pointer_ = nullptr;
};

class Bstr {
 public:
  explicit Bstr(const wchar_t* text) : value_(::SysAllocString(text)) {}
  Bstr(const Bstr&) = delete;
  Bstr& operator=(const Bstr&) = delete;
  ~Bstr() { ::SysFreeString(value_); }
  BSTR get() const { return value_; }

 private:
  BSTR value_;
};

class Variant {
 public:
  Variant() { ::VariantInit(&value_); }
  Variant(const Variant&) = delete;
  Variant& operator=(const Variant&) = delete;
  ~Variant() { ::VariantClear(&value_); }
  VARIANT* operator&() { return &value_; }
  VARIANT& get() { return value_; }

 private:
  VARIANT value_;
};

class ComScope {
 public:
  ComScope() {
    const HRESULT result = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    // RPC_E_CHANGED_MODE: the thread already has COM in another mode, which
    // is usable; it just is not ours to uninitialize.
    owns_ = SUCCEEDED(result);
    ok_ = owns_ || result == RPC_E_CHANGED_MODE;
  }
  ~ComScope() {
    if (owns_) ::CoUninitialize();
  }
  bool ok() const { return ok_; }

 private:
  bool owns_ = false;
  bool ok_ = false;
};

// One connection to root\WMI and the CISD_WMI class in it.
struct Firmware {
  Ref<IWbemServices> services;
  Ref<IWbemClassObject> type;

  int32_t Connect(uint32_t* detail) {
    Ref<IWbemLocator> locator;
    HRESULT result = ::CoCreateInstance(CLSID_WbemLocator, nullptr,
                                        CLSCTX_INPROC_SERVER, IID_IWbemLocator,
                                        reinterpret_cast<void**>(
                                            locator.Receive()));
    if (FAILED(result)) {
      SetDetail(detail, static_cast<uint32_t>(result));
      return kWmiConnect;
    }
    Bstr space(L"ROOT\\WMI");
    result = locator->ConnectServer(space.get(), nullptr, nullptr, nullptr, 0,
                                    nullptr, nullptr, services.Receive());
    if (FAILED(result)) {
      SetDetail(detail, static_cast<uint32_t>(result));
      return kWmiConnect;
    }
    ::CoSetProxyBlanket(services.get(), RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE,
                        nullptr, RPC_C_AUTHN_LEVEL_CALL,
                        RPC_C_IMP_LEVEL_IMPERSONATE, nullptr, EOAC_NONE);
    Bstr name(L"CISD_WMI");
    result = services->GetObject(name.get(), 0, nullptr, type.Receive(),
                                 nullptr);
    if (FAILED(result)) {
      SetDetail(detail, static_cast<uint32_t>(result));
      return kWmiClass;
    }
    return kOk;
  }
};

// The first property of a method signature that is not WMI's own.
struct Parameter {
  std::wstring name;
  CIMTYPE type = CIM_EMPTY;
};

std::vector<Parameter> Parameters(IWbemClassObject* signature) {
  std::vector<Parameter> out;
  if (signature == nullptr) return out;
  if (FAILED(signature->BeginEnumeration(WBEM_FLAG_NONSYSTEM_ONLY))) return out;
  for (;;) {
    BSTR name = nullptr;
    Variant value;
    CIMTYPE type = CIM_EMPTY;
    if (signature->Next(0, &name, &value, &type, nullptr) != WBEM_S_NO_ERROR) {
      break;
    }
    out.push_back({std::wstring(name, ::SysStringLen(name)), type});
    ::SysFreeString(name);
  }
  signature->EndEnumeration();
  return out;
}

bool BytesOf(VARIANT& value, std::vector<uint8_t>& out) {
  if (value.vt != (VT_ARRAY | VT_UI1) || value.parray == nullptr) return false;
  LONG low = 0, high = -1;
  if (FAILED(::SafeArrayGetLBound(value.parray, 1, &low)) ||
      FAILED(::SafeArrayGetUBound(value.parray, 1, &high))) {
    return false;
  }
  void* data = nullptr;
  if (FAILED(::SafeArrayAccessData(value.parray, &data))) return false;
  const LONG count = high - low + 1;
  if (count > 0) {
    out.assign(static_cast<uint8_t*>(data),
               static_cast<uint8_t*>(data) + count);
  }
  ::SafeArrayUnaccessData(value.parray);
  return true;
}

// What a firmware method hands back, whatever it calls it: a byte array of
// its own, a byte array inside an embedded object (CISD_Package.Bytes), or a
// plain 32-bit value.
bool ReadResult(IWbemClassObject* result, std::vector<uint8_t>& out) {
  bool found = false;
  uint32_t plain = 0;
  bool has_plain = false;
  if (FAILED(result->BeginEnumeration(WBEM_FLAG_NONSYSTEM_ONLY))) return false;
  for (;;) {
    BSTR name = nullptr;
    Variant value;
    if (result->Next(0, &name, &value, nullptr, nullptr) != WBEM_S_NO_ERROR) {
      break;
    }
    const std::wstring key(name, ::SysStringLen(name));
    ::SysFreeString(name);
    VARIANT& item = value.get();
    if (BytesOf(item, out)) {
      found = true;
      break;
    }
    if (item.vt == VT_UNKNOWN && item.punkVal != nullptr) {
      Ref<IWbemClassObject> inner;
      if (SUCCEEDED(item.punkVal->QueryInterface(
              IID_IWbemClassObject,
              reinterpret_cast<void**>(inner.Receive())))) {
        if (SUCCEEDED(inner->BeginEnumeration(WBEM_FLAG_NONSYSTEM_ONLY))) {
          for (;;) {
            BSTR inner_name = nullptr;
            Variant inner_value;
            if (inner->Next(0, &inner_name, &inner_value, nullptr, nullptr) !=
                WBEM_S_NO_ERROR) {
              break;
            }
            ::SysFreeString(inner_name);
            if (BytesOf(inner_value.get(), out)) {
              found = true;
              break;
            }
          }
          inner->EndEnumeration();
        }
      }
      if (found) break;
    } else if (item.vt == VT_I4 && key != L"ReturnValue") {
      plain = static_cast<uint32_t>(item.lVal);
      has_plain = true;
    }
  }
  result->EndEnumeration();
  if (!found && has_plain) {
    out = {static_cast<uint8_t>(plain), static_cast<uint8_t>(plain >> 8),
           static_cast<uint8_t>(plain >> 16),
           static_cast<uint8_t>(plain >> 24)};
    found = true;
  }
  return found;
}

// ---------------------------------------------------------------------------
// Monitor state

std::mutex g_sample_lock;
ULONGLONG g_idle = 0, g_kernel = 0, g_user = 0;
bool g_have_times = false;

PDH_HQUERY g_thermal_query = nullptr;
PDH_HCOUNTER g_thermal_counter = nullptr;
bool g_thermal_tried = false;

ULONGLONG Ticks(const FILETIME& time) {
  return (static_cast<ULONGLONG>(time.dwHighDateTime) << 32) |
         time.dwLowDateTime;
}

// NVIDIA's management library ships with the display driver. Loaded from
// System32 only, never from the app's folder or the search path.
struct Nvml {
  HMODULE module = nullptr;
  bool tried = false;
  bool ready = false;
  int (*init)() = nullptr;
  int (*count)(unsigned int*) = nullptr;
  int (*handle)(unsigned int, void**) = nullptr;
  int (*name)(void*, char*, unsigned int) = nullptr;
  int (*temperature)(void*, int, unsigned int*) = nullptr;
  int (*utilization)(void*, void*) = nullptr;
  int (*memory)(void*, void*) = nullptr;
  int (*fan)(void*, unsigned int*) = nullptr;
  int (*power)(void*, unsigned int*) = nullptr;
} g_nvml;

struct NvmlUtilization {
  unsigned int gpu;
  unsigned int memory;
};

struct NvmlMemory {
  unsigned long long total;
  unsigned long long free;
  unsigned long long used;
};

template <typename T>
bool Bind(HMODULE module, const char* symbol, T& target) {
  target = reinterpret_cast<T>(
      reinterpret_cast<void*>(::GetProcAddress(module, symbol)));
  return target != nullptr;
}

void LoadNvml() {
  if (g_nvml.tried) return;
  g_nvml.tried = true;
  g_nvml.module =
      ::LoadLibraryExW(L"nvml.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (g_nvml.module == nullptr) return;
  const bool bound = Bind(g_nvml.module, "nvmlInit_v2", g_nvml.init) &&
                     Bind(g_nvml.module, "nvmlDeviceGetCount_v2",
                          g_nvml.count) &&
                     Bind(g_nvml.module, "nvmlDeviceGetHandleByIndex_v2",
                          g_nvml.handle) &&
                     Bind(g_nvml.module, "nvmlDeviceGetName", g_nvml.name) &&
                     Bind(g_nvml.module, "nvmlDeviceGetTemperature",
                          g_nvml.temperature) &&
                     Bind(g_nvml.module, "nvmlDeviceGetUtilizationRates",
                          g_nvml.utilization) &&
                     Bind(g_nvml.module, "nvmlDeviceGetMemoryInfo",
                          g_nvml.memory);
  if (!bound) return;
  Bind(g_nvml.module, "nvmlDeviceGetFanSpeed", g_nvml.fan);
  Bind(g_nvml.module, "nvmlDeviceGetPowerUsage", g_nvml.power);
  g_nvml.ready = g_nvml.init() == 0;
}

std::string RegistryText(HKEY root, const wchar_t* key, const wchar_t* value) {
  wchar_t buffer[512];
  DWORD size = sizeof(buffer);
  if (::RegGetValueW(root, key, value, RRF_RT_REG_SZ, nullptr, buffer,
                     &size) != ERROR_SUCCESS) {
    return {};
  }
  return Utf8(buffer);
}

// ---------------------------------------------------------------------------
// Performance driver

struct Request {
  uint32_t code;
  int32_t input;   // exact input size
  int32_t output;  // exact output size
};

// The only requests Ember sends, each with the size the driver expects.
// Anything else is refused here, before it reaches the driver: there is no
// request for a fixed fan duty and none for raw controller or register
// access.
constexpr Request kRequests[] = {
    {0x9C406010, 0, 8},   // read the package power limit
    {0x9C40A014, 8, 0},   // write the package power limit
    {0x9C40A018, 90, 0},  // write a fan table (2021 controller layout)
    {0x9C40A01C, 90, 0},  // write a fan table (2022 controller layout)
    {0x9C406020, 0, 94},  // read the fan table in use
    {0x9C406024, 1, 18},  // read fan types and speeds
    {0x9C406044, 0, 0},   // driver status
    {0x9C406048, 0, 15},  // read controller temperatures
};

const Request* FindRequest(uint32_t code) {
  for (const Request& request : kRequests) {
    if (request.code == code) return &request;
  }
  return nullptr;
}

std::wstring DriverPath() {
  std::wstring path;
  const HDEVINFO set = ::SetupDiGetClassDevsW(
      &kPerformanceDriver, nullptr, nullptr,
      DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
  if (set == INVALID_HANDLE_VALUE) return path;
  SP_DEVICE_INTERFACE_DATA item{};
  item.cbSize = sizeof(item);
  if (::SetupDiEnumDeviceInterfaces(set, nullptr, &kPerformanceDriver, 0,
                                    &item)) {
    DWORD needed = 0;
    ::SetupDiGetDeviceInterfaceDetailW(set, &item, nullptr, 0, &needed,
                                       nullptr);
    if (needed >= sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_W)) {
      std::vector<uint8_t> storage(needed);
      auto* detail =
          reinterpret_cast<SP_DEVICE_INTERFACE_DETAIL_DATA_W*>(storage.data());
      detail->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_W);
      if (::SetupDiGetDeviceInterfaceDetailW(set, &item, detail, needed,
                                             nullptr, nullptr)) {
        path = detail->DevicePath;
      }
    }
  }
  ::SetupDiDestroyDeviceInfoList(set);
  return path;
}

}  // namespace

// ---------------------------------------------------------------------------
// Exports

/// The contract version. The app refuses a DLL that answers another number.
EMBER_API int32_t ember_abi() { return 1; }

/// 1 when this process runs as administrator.
EMBER_API int32_t ember_is_elevated() {
  HANDLE token = nullptr;
  if (!::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token)) return 0;
  TOKEN_ELEVATION elevation{};
  DWORD size = sizeof(elevation);
  const BOOL ok = ::GetTokenInformation(token, TokenElevation, &elevation,
                                        sizeof(elevation), &size);
  ::CloseHandle(token);
  return ok && elevation.TokenIsElevated ? 1 : 0;
}

/// Starts this program again as administrator, with the same arguments
/// given in UTF-8. Windows asks the person first. The caller then exits.
EMBER_API int32_t ember_relaunch_elevated(const char* arguments,
                                          uint32_t* detail) {
  wchar_t path[MAX_PATH * 4];
  const DWORD length =
      ::GetModuleFileNameW(nullptr, path, static_cast<DWORD>(std::size(path)));
  if (length == 0 || length >= std::size(path)) {
    SetDetail(detail, ::GetLastError());
    return kFailed;
  }
  const std::wstring wide = Wide(arguments);
  SHELLEXECUTEINFOW info{};
  info.cbSize = sizeof(info);
  info.lpVerb = L"runas";
  info.lpFile = path;
  info.lpParameters = wide.empty() ? nullptr : wide.c_str();
  info.nShow = SW_SHOWNORMAL;
  if (!::ShellExecuteExW(&info)) {
    SetDetail(detail, ::GetLastError());
    return kFailed;
  }
  return kOk;
}

/// Lists the firmware's methods as JSON: name, WmiMethodId, and the name
/// and CIM type of each input and output parameter. Reads only.
EMBER_API int32_t ember_wmi_methods(char* out, int32_t capacity,
                                    uint32_t* detail) {
  SetDetail(detail, 0);
  ComScope com;
  if (!com.ok()) return kComInit;
  Firmware firmware;
  if (const int32_t stage = firmware.Connect(detail); stage != kOk) {
    return stage;
  }
  std::string json = "[";
  if (FAILED(firmware.type->BeginMethodEnumeration(0))) return kWmiMethod;
  for (;;) {
    BSTR name = nullptr;
    Ref<IWbemClassObject> input, output;
    if (firmware.type->NextMethod(0, &name, input.Receive(),
                                  output.Receive()) != WBEM_S_NO_ERROR) {
      break;
    }
    long id = -1;
    Ref<IWbemQualifierSet> qualifiers;
    if (SUCCEEDED(firmware.type->GetMethodQualifierSet(
            name, qualifiers.Receive()))) {
      Variant value;
      if (SUCCEEDED(qualifiers->Get(L"WmiMethodId", 0, &value, nullptr)) &&
          value.get().vt == VT_I4) {
        id = value.get().lVal;
      }
    }
    if (json.size() > 1) json.push_back(',');
    json.push_back('{');
    JsonText(json, "name", Utf8(name, static_cast<int>(::SysStringLen(name))));
    JsonInt(json, "id", id);
    for (int side = 0; side < 2; ++side) {
      JsonKey(json, side == 0 ? "in" : "out");
      json.push_back('[');
      bool first = true;
      for (const Parameter& parameter :
           Parameters(side == 0 ? input.get() : output.get())) {
        if (!first) json.push_back(',');
        first = false;
        json.push_back('{');
        JsonText(json, "name",
                 Utf8(parameter.name.c_str(),
                      static_cast<int>(parameter.name.size())));
        JsonInt(json, "type", parameter.type);
        json.push_back('}');
      }
      json.push_back(']');
    }
    json.push_back('}');
    ::SysFreeString(name);
  }
  firmware.type->EndMethodEnumeration();
  json.push_back(']');
  return CopyOut(json, out, capacity);
}

/// Calls one firmware method. `input` is the method's command, least
/// significant byte first (four bytes for the published interface). The
/// bytes the firmware returns go to `out`, their count to `out_length`.
EMBER_API int32_t ember_wmi_call(const char* method, const uint8_t* input,
                                 int32_t input_length, uint8_t* out,
                                 int32_t capacity, int32_t* out_length,
                                 uint32_t* detail) {
  SetDetail(detail, 0);
  if (method == nullptr || input == nullptr || input_length < 0 ||
      input_length > 8 || out == nullptr || out_length == nullptr) {
    return kBadArgument;
  }
  *out_length = 0;
  ComScope com;
  if (!com.ok()) return kComInit;
  Firmware firmware;
  if (const int32_t stage = firmware.Connect(detail); stage != kOk) {
    return stage;
  }
  const std::wstring name = Wide(method);
  Ref<IWbemClassObject> signature;
  HRESULT result = firmware.type->GetMethod(name.c_str(), 0,
                                            signature.Receive(), nullptr);
  if (FAILED(result)) {
    SetDetail(detail, static_cast<uint32_t>(result));
    return kWmiMethod;
  }
  Ref<IWbemClassObject> arguments;
  if (signature) {
    result = signature->SpawnInstance(0, arguments.Receive());
    if (FAILED(result)) {
      SetDetail(detail, static_cast<uint32_t>(result));
      return kWmiInput;
    }
    const std::vector<Parameter> parameters = Parameters(signature.get());
    if (parameters.empty()) return kWmiInput;
    // The firmware's methods take one command value. Prefer the name the
    // published classes use; fall back to the only parameter there is.
    const Parameter* target = &parameters.front();
    for (const Parameter& parameter : parameters) {
      if (parameter.name == L"Cmd") target = &parameter;
    }
    uint64_t command = 0;
    for (int32_t i = 0; i < input_length; ++i) {
      command |= static_cast<uint64_t>(input[i]) << (8 * i);
    }
    Variant value;
    VARIANT& item = value.get();
    switch (target->type) {
      case CIM_UINT32:
      case CIM_SINT32:
        item.vt = VT_I4;
        item.lVal = static_cast<LONG>(static_cast<uint32_t>(command));
        break;
      case CIM_UINT64:
      case CIM_SINT64: {
        // WMI carries 64-bit integers as decimal text.
        const std::wstring text = std::to_wstring(command);
        item.vt = VT_BSTR;
        item.bstrVal = ::SysAllocString(text.c_str());
        break;
      }
      case CIM_UINT8 | CIM_FLAG_ARRAY: {
        SAFEARRAY* array = ::SafeArrayCreateVector(
            VT_UI1, 0, static_cast<ULONG>(input_length));
        if (array == nullptr) return kWmiInput;
        void* data = nullptr;
        if (SUCCEEDED(::SafeArrayAccessData(array, &data))) {
          memcpy(data, input, static_cast<size_t>(input_length));
          ::SafeArrayUnaccessData(array);
        }
        item.vt = VT_ARRAY | VT_UI1;
        item.parray = array;
        break;
      }
      default:
        SetDetail(detail, static_cast<uint32_t>(target->type));
        return kWmiInput;
    }
    result = arguments->Put(target->name.c_str(), 0, &item, 0);
    if (FAILED(result)) {
      SetDetail(detail, static_cast<uint32_t>(result));
      return kWmiInput;
    }
  }

  // The firmware object has one instance; the method runs on it.
  Ref<IEnumWbemClassObject> instances;
  Bstr type_name(L"CISD_WMI");
  result = firmware.services->CreateInstanceEnum(
      type_name.get(), WBEM_FLAG_FORWARD_ONLY | WBEM_FLAG_RETURN_IMMEDIATELY,
      nullptr, instances.Receive());
  if (FAILED(result)) {
    SetDetail(detail, static_cast<uint32_t>(result));
    return kWmiInstance;
  }
  ::CoSetProxyBlanket(instances.get(), RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE,
                      nullptr, RPC_C_AUTHN_LEVEL_CALL,
                      RPC_C_IMP_LEVEL_IMPERSONATE, nullptr, EOAC_NONE);
  Ref<IWbemClassObject> instance;
  ULONG fetched = 0;
  result = instances->Next(10000, 1, instance.Receive(), &fetched);
  if (FAILED(result) || fetched == 0) {
    SetDetail(detail, static_cast<uint32_t>(result));
    return kWmiInstance;
  }
  Variant path;
  result = instance->Get(L"__PATH", 0, &path, nullptr, nullptr);
  if (FAILED(result) || path.get().vt != VT_BSTR) {
    SetDetail(detail, static_cast<uint32_t>(result));
    return kWmiInstance;
  }
  Bstr method_name(name.c_str());
  Ref<IWbemClassObject> reply;
  result = firmware.services->ExecMethod(path.get().bstrVal, method_name.get(),
                                         0, nullptr, arguments.get(),
                                         reply.Receive(), nullptr);
  if (FAILED(result)) {
    SetDetail(detail, static_cast<uint32_t>(result));
    return kWmiExec;
  }
  std::vector<uint8_t> bytes;
  if (!reply || !ReadResult(reply.get(), bytes)) return kWmiOutput;
  if (bytes.size() > static_cast<size_t>(capacity)) return kBufferTooSmall;
  if (!bytes.empty()) memcpy(out, bytes.data(), bytes.size());
  *out_length = static_cast<int32_t>(bytes.size());
  return kOk;
}

/// 1 when the NUC Performance Driver's device is present.
EMBER_API int32_t ember_driver_present() { return DriverPath().empty() ? 0 : 1; }

/// Sends one of the known requests to the NUC Performance Driver.
EMBER_API int32_t ember_driver_io(uint32_t code, const uint8_t* input,
                                  int32_t input_length, uint8_t* out,
                                  int32_t capacity, int32_t* out_length,
                                  uint32_t* detail) {
  SetDetail(detail, 0);
  if (out_length != nullptr) *out_length = 0;
  const Request* request = FindRequest(code);
  if (request == nullptr || input_length != request->input ||
      capacity < request->output ||
      (request->input > 0 && input == nullptr) ||
      (request->output > 0 && (out == nullptr || out_length == nullptr))) {
    return kDriverRefused;
  }
  const std::wstring path = DriverPath();
  if (path.empty()) return kDriverMissing;
  const HANDLE device =
      ::CreateFileW(path.c_str(), GENERIC_READ | GENERIC_WRITE,
                    FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
                    FILE_ATTRIBUTE_NORMAL, nullptr);
  if (device == INVALID_HANDLE_VALUE) {
    SetDetail(detail, ::GetLastError());
    return kDriverOpen;
  }
  std::vector<uint8_t> in_copy(input, input + request->input);
  std::vector<uint8_t> out_copy(static_cast<size_t>(request->output));
  DWORD returned = 0;
  const BOOL ok = ::DeviceIoControl(
      device, code, in_copy.empty() ? nullptr : in_copy.data(),
      static_cast<DWORD>(in_copy.size()),
      out_copy.empty() ? nullptr : out_copy.data(),
      static_cast<DWORD>(out_copy.size()), &returned, nullptr);
  const DWORD error = ok ? 0 : ::GetLastError();
  ::CloseHandle(device);
  if (!ok) {
    SetDetail(detail, error);
    return kDriverIo;
  }
  if (request->output > 0) {
    memcpy(out, out_copy.data(), out_copy.size());
    *out_length = static_cast<int32_t>(out_copy.size());
  }
  return kOk;
}

/// Who made this computer and which firmware it runs, as JSON.
EMBER_API int32_t ember_system_info(char* out, int32_t capacity) {
  const wchar_t* bios = L"HARDWARE\\DESCRIPTION\\System\\BIOS";
  std::string json = "{";
  JsonText(json, "manufacturer",
           RegistryText(HKEY_LOCAL_MACHINE, bios, L"SystemManufacturer"));
  JsonText(json, "product",
           RegistryText(HKEY_LOCAL_MACHINE, bios, L"SystemProductName"));
  JsonText(json, "board",
           RegistryText(HKEY_LOCAL_MACHINE, bios, L"BaseBoardProduct"));
  JsonText(json, "bios",
           RegistryText(HKEY_LOCAL_MACHINE, bios, L"BIOSVersion"));
  JsonText(json, "biosDate",
           RegistryText(HKEY_LOCAL_MACHINE, bios, L"BIOSReleaseDate"));
  JsonText(json, "processor",
           RegistryText(HKEY_LOCAL_MACHINE,
                        L"HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0",
                        L"ProcessorNameString"));
  JsonText(json, "windows",
           RegistryText(HKEY_LOCAL_MACHINE,
                        L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion",
                        L"ProductName"));
  JsonText(json, "build",
           RegistryText(HKEY_LOCAL_MACHINE,
                        L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion",
                        L"CurrentBuildNumber"));
  json.push_back('}');
  return CopyOut(json, out, capacity);
}

/// One reading of what Windows itself can tell: processor load, memory,
/// drives, thermal zones, and the NVIDIA card if its driver is installed.
EMBER_API int32_t ember_sample(char* out, int32_t capacity) {
  std::lock_guard<std::mutex> guard(g_sample_lock);
  std::string json = "{";

  FILETIME idle_time, kernel_time, user_time;
  if (::GetSystemTimes(&idle_time, &kernel_time, &user_time)) {
    const ULONGLONG idle = Ticks(idle_time), kernel = Ticks(kernel_time),
                    user = Ticks(user_time);
    if (g_have_times) {
      const ULONGLONG total = (kernel - g_kernel) + (user - g_user);
      const ULONGLONG rest = idle - g_idle;
      if (total > 0 && rest <= total) {
        JsonNumber(json, "cpuLoad",
                   100.0 * static_cast<double>(total - rest) /
                       static_cast<double>(total));
      }
    }
    g_idle = idle;
    g_kernel = kernel;
    g_user = user;
    g_have_times = true;
  }

  MEMORYSTATUSEX memory{};
  memory.dwLength = sizeof(memory);
  if (::GlobalMemoryStatusEx(&memory)) {
    JsonInt(json, "memoryTotal", static_cast<long long>(memory.ullTotalPhys));
    JsonInt(json, "memoryFree", static_cast<long long>(memory.ullAvailPhys));
  }
  JsonInt(json, "uptimeSeconds",
          static_cast<long long>(::GetTickCount64() / 1000));

  JsonKey(json, "drives");
  json.push_back('[');
  const DWORD drives = ::GetLogicalDrives();
  bool first = true;
  for (int letter = 0; letter < 26; ++letter) {
    if ((drives & (1u << letter)) == 0) continue;
    const wchar_t root[] = {static_cast<wchar_t>(L'A' + letter), L':', L'\\',
                            L'\0'};
    if (::GetDriveTypeW(root) != DRIVE_FIXED) continue;
    ULARGE_INTEGER available{}, total{}, free_bytes{};
    if (!::GetDiskFreeSpaceExW(root, &available, &total, &free_bytes)) continue;
    if (!first) json.push_back(',');
    first = false;
    json.push_back('{');
    JsonText(json, "name", Utf8(root, 2));
    JsonInt(json, "total", static_cast<long long>(total.QuadPart));
    JsonInt(json, "free", static_cast<long long>(free_bytes.QuadPart));
    json.push_back('}');
  }
  json.push_back(']');

  // ACPI thermal zones, as Windows reports them, in kelvin.
  if (!g_thermal_tried) {
    g_thermal_tried = true;
    if (::PdhOpenQueryW(nullptr, 0, &g_thermal_query) == ERROR_SUCCESS) {
      if (::PdhAddEnglishCounterW(
              g_thermal_query,
              L"\\Thermal Zone Information(*)\\Temperature", 0,
              &g_thermal_counter) != ERROR_SUCCESS) {
        ::PdhCloseQuery(g_thermal_query);
        g_thermal_query = nullptr;
        g_thermal_counter = nullptr;
      }
    }
  }
  JsonKey(json, "zones");
  json.push_back('[');
  if (g_thermal_query != nullptr &&
      ::PdhCollectQueryData(g_thermal_query) == ERROR_SUCCESS) {
    DWORD size = 0, count = 0;
    if (::PdhGetFormattedCounterArrayW(g_thermal_counter, PDH_FMT_DOUBLE,
                                       &size, &count, nullptr) ==
            static_cast<PDH_STATUS>(PDH_MORE_DATA) &&
        size > 0) {
      std::vector<uint8_t> storage(size);
      auto* items =
          reinterpret_cast<PDH_FMT_COUNTERVALUE_ITEM_W*>(storage.data());
      if (::PdhGetFormattedCounterArrayW(g_thermal_counter, PDH_FMT_DOUBLE,
                                         &size, &count, items) ==
          ERROR_SUCCESS) {
        bool first_zone = true;
        for (DWORD i = 0; i < count; ++i) {
          if (items[i].FmtValue.CStatus != ERROR_SUCCESS &&
              items[i].FmtValue.CStatus != PDH_CSTATUS_NEW_DATA) {
            continue;
          }
          if (!first_zone) json.push_back(',');
          first_zone = false;
          json.push_back('{');
          JsonText(json, "name", Utf8(items[i].szName));
          JsonNumber(json, "celsius", items[i].FmtValue.doubleValue - 273.15);
          json.push_back('}');
        }
      }
    }
  }
  json.push_back(']');

  LoadNvml();
  JsonKey(json, "gpus");
  json.push_back('[');
  if (g_nvml.ready) {
    unsigned int count = 0;
    if (g_nvml.count(&count) == 0) {
      bool first_gpu = true;
      for (unsigned int index = 0; index < count && index < 8; ++index) {
        void* device = nullptr;
        if (g_nvml.handle(index, &device) != 0) continue;
        if (!first_gpu) json.push_back(',');
        first_gpu = false;
        json.push_back('{');
        char name[96] = {};
        if (g_nvml.name(device, name, sizeof(name)) == 0) {
          JsonText(json, "name", name);
        }
        unsigned int value = 0;
        if (g_nvml.temperature(device, 0, &value) == 0) {
          JsonInt(json, "celsius", value);
        }
        NvmlUtilization use{};
        if (g_nvml.utilization(device, &use) == 0) {
          JsonInt(json, "load", use.gpu);
        }
        NvmlMemory ram{};
        if (g_nvml.memory(device, &ram) == 0) {
          JsonInt(json, "memoryTotal", static_cast<long long>(ram.total));
          JsonInt(json, "memoryUsed", static_cast<long long>(ram.used));
        }
        if (g_nvml.fan != nullptr && g_nvml.fan(device, &value) == 0) {
          JsonInt(json, "fanPercent", value);
        }
        if (g_nvml.power != nullptr && g_nvml.power(device, &value) == 0) {
          JsonNumber(json, "watts", value / 1000.0);
        }
        json.push_back('}');
      }
    }
  }
  json.push_back(']');
  json.push_back('}');
  return CopyOut(json, out, capacity);
}
