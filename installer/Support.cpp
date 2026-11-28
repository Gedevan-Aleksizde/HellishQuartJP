#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <algorithm>
#include <bcrypt.h>
#include <cwctype>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <objbase.h>
#include <set>
#include <shellapi.h>
#include <sstream>
#include <stdexcept>
#include <tlhelp32.h>
#include <vector>

#pragma comment(lib, "bcrypt.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "shell32.lib")
namespace hq {
namespace fs = std::filesystem;
const wchar_t *Uninstaller = L"Uninstall-HellishQuartTranslation.exe";
struct Error : std::runtime_error {
  int code;
  Error(const std::string &s, int c = 2) : std::runtime_error(s), code(c) {}
};
std::wstring lower(std::wstring s) {
  std::transform(s.begin(), s.end(), s.begin(), ::towlower);
  return s;
}
std::wstring trim(std::wstring s) {
  auto b = s.find_first_not_of(L" \t\r\n");
  return b == s.npos ? L""
                     : s.substr(b, s.find_last_not_of(L" \t\r\n") - b + 1);
}
std::wstring wide(const std::string &s) {
  if (s.empty())
    return L"";
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(),
                              (int)s.size(), 0, 0);
  if (!n)
    throw Error("Invalid UTF-8");
  std::wstring r(n, 0);
  MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), r.data(), n);
  return r;
}
std::string utf8(const std::wstring &s) {
  if (s.empty())
    return "";
  int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), 0, 0, 0, 0);
  std::string r(n, 0);
  WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), r.data(), n, 0, 0);
  return r;
}
void require(bool ok, const std::string &msg) {
  if (!ok)
    throw Error(msg);
}
std::wstring guid() {
  GUID g;
  require(CoCreateGuid(&g) == S_OK, "Cannot create transaction ID");
  wchar_t b[40];
  swprintf_s(b, L"%08lx%04x%04x%02x%02x%02x%02x%02x%02x%02x%02x", g.Data1,
             g.Data2, g.Data3, g.Data4[0], g.Data4[1], g.Data4[2], g.Data4[3],
             g.Data4[4], g.Data4[5], g.Data4[6], g.Data4[7]);
  return b;
}
#pragma comment(lib, "ole32.lib")
void copyFile(const fs::path &a, const fs::path &b) {
  fs::create_directories(b.parent_path());
  if (!CopyFileW(a.c_str(), b.c_str(), FALSE)) {
    DWORD e = GetLastError();
    throw Error("Cannot copy file: " + utf8(b.wstring()),
                e == ERROR_ACCESS_DENIED ? 740 : 2);
  }
}
std::wstring readText(const fs::path &p) {
  std::ifstream f(p, std::ios::binary);
  require((bool)f, "Cannot read " + utf8(p.wstring()));
  std::string s((std::istreambuf_iterator<char>(f)), {});
  require(s.size() < 16 * 1024 * 1024, "Input file too large");
  if (s.size() >= 2 && (unsigned char)s[0] == 255 &&
      (unsigned char)s[1] == 254) {
    require(s.size() % 2 == 0, "Invalid UTF-16");
    return std::wstring((const wchar_t *)(s.data() + 2), (s.size() - 2) / 2);
  }
  if (s.compare(0, 3, "\xef\xbb\xbf") == 0)
    s.erase(0, 3);
  return wide(s);
}
void writeUtf8(const fs::path &p, const std::wstring &s) {
  fs::create_directories(p.parent_path());
  std::ofstream f(p, std::ios::binary | std::ios::trunc);
  auto bytes = utf8(s);
  f.write(bytes.data(), bytes.size());
  require((bool)f, "Cannot write file");
}
struct Ini {
  fs::path path;
  Ini(fs::path p) : path(fs::absolute(p)) {}
  void reset() {
    fs::create_directories(path.parent_path());
    std::ofstream f(path, std::ios::binary | std::ios::trunc);
    f.put((char)0xff);
    f.put((char)0xfe);
    require((bool)f, "Cannot initialize metadata");
  }
  std::wstring get(const std::wstring &sec, const std::wstring &key,
                   const wchar_t *fallback = L"") const {
    wchar_t b[32768];
    GetPrivateProfileStringW(sec.c_str(), key.c_str(), fallback, b, 32768,
                             path.c_str());
    return b;
  }
  void set(const std::wstring &s, const std::wstring &k, std::wstring v) {
    std::replace(v.begin(), v.end(), L'\n', L' ');
    std::replace(v.begin(), v.end(), L'\r', L' ');
    require(WritePrivateProfileStringW(s.c_str(), k.c_str(), v.c_str(),
                                       path.c_str()) != 0,
            "Cannot write metadata");
  }
  void flush() { WritePrivateProfileStringW(0, 0, 0, path.c_str()); }
  int count(const std::wstring &key = L"Count") const {
    auto s = get(L"Meta", key);
    require(!s.empty() && s.size() < 6 &&
                s.find_first_not_of(L"0123456789") == s.npos,
            "Invalid metadata count");
    int n = std::stoi(s);
    require(n <= 4096, "Too many manifest entries");
    return n;
  }
};
std::wstring hash(const fs::path &p) {
  BCRYPT_ALG_HANDLE alg = 0;
  BCRYPT_HASH_HANDLE h = 0;
  std::vector<unsigned char> object;
  unsigned char digest[32];
  DWORD n = 0, len = 0;
  HANDLE file = INVALID_HANDLE_VALUE;
  try {
    require(BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, 0, 0) >=
                0,
            "SHA256 unavailable");
    require(BCryptGetProperty(alg, BCRYPT_OBJECT_LENGTH, (PUCHAR)&len,
                              sizeof(len), &n, 0) >= 0,
            "SHA256 initialization failed");
    object.resize(len);
    require(BCryptCreateHash(alg, &h, object.data(), len, 0, 0, 0) >= 0,
            "SHA256 initialization failed");
    file = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ, 0,
                       OPEN_EXISTING, 0, 0);
    require(file != INVALID_HANDLE_VALUE, "Cannot hash " + utf8(p.wstring()));
    unsigned char buf[65536];
    BOOL ok;
    while ((ok = ReadFile(file, buf, sizeof(buf), &n, 0)) && n)
      require(BCryptHashData(h, buf, n, 0) >= 0, "SHA256 failed");
    require(ok != 0, "File read failed");
    require(BCryptFinishHash(h, digest, 32, 0) >= 0, "SHA256 failed");
    CloseHandle(file);
    BCryptDestroyHash(h);
    BCryptCloseAlgorithmProvider(alg, 0);
    std::wstring out;
    for (auto c : digest) {
      out += L"0123456789abcdef"[c >> 4];
      out += L"0123456789abcdef"[c & 15];
    }
    return out;
  } catch (...) {
    if (file != INVALID_HANDLE_VALUE)
      CloseHandle(file);
    if (h)
      BCryptDestroyHash(h);
    if (alg)
      BCryptCloseAlgorithmProvider(alg, 0);
    throw;
  }
}
bool digestValid(const std::wstring &s) {
  return s.size() == 64 &&
         s.find_first_not_of(L"0123456789abcdefABCDEF") == s.npos;
}
bool reparse(const fs::path &p) {
  DWORD a = GetFileAttributesW(p.c_str());
  return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_REPARSE_POINT);
}
fs::path gamePath(const fs::path &p) {
  require(fs::is_directory(p), "Select the existing game folder");
  auto g = fs::canonical(p);
  require(
      fs::is_regular_file(g / L"Hellish Quart.exe") &&
          fs::is_directory(g / L"Hellish Quart_Data"),
      "Select the folder containing Hellish Quart.exe and Hellish Quart_Data");
  return g;
}
std::wstring relative(const std::wstring &raw) {
  require(!raw.empty() && raw.size() < 500, "Invalid payload path");
  std::wstring s = raw;
  std::replace(s.begin(), s.end(), L'/', L'\\');
  fs::path p(s);
  require(!p.is_absolute() && !p.has_root_name(),
          "Absolute payload path refused");
  for (auto &c : p) {
    auto v = c.wstring();
    require(!v.empty() && v != L"." && v != L".." &&
                v.find_first_of(L":*?\"<>|\r\n") == v.npos &&
                v.back() != L'.' && v.back() != L' ',
            "Unsafe payload path");
    auto stem = lower(c.stem().wstring());
    require(
        stem != L"con" && stem != L"nul" && stem != L"prn" && stem != L"aux" &&
            !(stem.size() == 4 &&
              (stem.substr(0, 3) == L"com" || stem.substr(0, 3) == L"lpt") &&
              stem[3] >= L'0' && stem[3] <= L'9'),
        "Reserved payload path");
  }
  auto l = lower(s);
  bool root = l == L"version.dll" || l == L"winhttp.dll" ||
              l == L"doorstop_config.ini" || l == L".doorstop_version" ||
              l == L"readme.md" || l == L"readme-hellishquartjp.txt" ||
              l == lower(Uninstaller);
  bool hqjp =
      l.rfind(L"hqjp\\", 0) == 0 && l.rfind(L"hqjp\\installer\\", 0) != 0;
  require(root || hqjp || l == L"hqjp\\installer\\support.exe",
          "Payload is outside the Mod file allowlist");
  return s;
}
void checkLinks(const fs::path &game, const std::wstring &rel) {
  auto p = game;
  for (auto &c : fs::path(rel)) {
    p /= c;
    require(!reparse(p), "A Mod destination is a symbolic link or junction");
  }
}
void notRunning(const fs::path &game) {
  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  require(snap != INVALID_HANDLE_VALUE, "Cannot inspect running processes");
  PROCESSENTRY32W pe{sizeof(pe)};
  bool found = false;
  if (Process32FirstW(snap, &pe))
    do {
      if (lower(pe.szExeFile) != L"hellish quart.exe")
        continue;
      HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE,
                             pe.th32ProcessID);
      if (!h) {
        found = true;
        break;
      }
      wchar_t p[32768];
      DWORD n = 32768;
      bool ok = QueryFullProcessImageNameW(h, 0, p, &n) != 0;
      CloseHandle(h);
      if (!ok ||
          lower(fs::path(p).parent_path().wstring()) == lower(game.wstring())) {
        found = true;
        break;
      }
    } while (Process32NextW(snap, &pe));
  CloseHandle(snap);
  require(!found, "Close Hellish Quart before installing or uninstalling");
}
fs::path base(const fs::path &g) { return g / L"HQJP/Installer"; }
void checkPrivate(const fs::path &g) {
  require(!reparse(g / L"HQJP") && !reparse(base(g)),
          "Installer directory is a link");
  for (auto &d : {L"backups", L"transaction"})
    require(!reparse(base(g) / d), "Installer metadata directory is a link");
}
void writable(const fs::path &g) {
  auto p = g / (L".hqjp-write-" + guid());
  HANDLE h =
      CreateFileW(p.c_str(), GENERIC_WRITE, 0, 0, CREATE_NEW,
                  FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, 0);
  if (h == INVALID_HANDLE_VALUE)
    throw Error("Write permission is required for the game folder",
                GetLastError() == ERROR_ACCESS_DENIED ? 740 : 2);
  CloseHandle(h);
}
struct Record {
  std::wstring file, digest, backup;
};
struct State {
  std::wstring version, language, name, game;
  std::map<std::wstring, Record> files;
};
std::wstring key(const fs::path &g) {
  auto s = utf8(lower(g.wstring()));
  BCRYPT_ALG_HANDLE a = 0;
  BCRYPT_HASH_HANDLE h = 0;
  unsigned char d[32];
  require(BCryptOpenAlgorithmProvider(&a, BCRYPT_SHA256_ALGORITHM, 0, 0) >= 0,
          "Hash unavailable");
  auto status = BCryptCreateHash(a, &h, 0, 0, 0, 0, 0);
  if (status >= 0)
    status = BCryptHashData(h, (PUCHAR)s.data(), (ULONG)s.size(), 0);
  if (status >= 0)
    status = BCryptFinishHash(h, d, 32, 0);
  if (h)
    BCryptDestroyHash(h);
  BCryptCloseAlgorithmProvider(a, 0);
  require(status >= 0, "Hash unavailable");
  std::wstring r = L"HellishQuartTranslation-";
  for (int i = 0; i < 12; i++) {
    r += L"0123456789abcdef"[d[i] >> 4];
    r += L"0123456789abcdef"[d[i] & 15];
  }
  return r;
}
State readState(const fs::path &g) {
  State s;
  auto path = base(g) / L"state.ini";
  if (!fs::exists(path))
    return s;
  require(!reparse(path), "State file is a link");
  Ini i(path);
  require(i.get(L"Meta", L"Magic") == L"HQJP-Installer-1",
          "Invalid installer state");
  s.version = i.get(L"Meta", L"Version");
  s.language = i.get(L"Meta", L"Language");
  s.name = i.get(L"Meta", L"LanguageName");
  s.game = i.get(L"Meta", L"Game");
  for (int n = 0; n < i.count(); n++) {
    auto sec = L"File" + std::to_wstring(n);
    Record r{relative(i.get(sec, L"Path")), i.get(sec, L"Hash"),
             i.get(sec, L"Backup")};
    require(digestValid(r.digest), "Invalid installed hash");
    if (!r.backup.empty()) {
      require(r.backup.find_first_not_of(L"0123456789abcdef.bin") ==
                      r.backup.npos &&
                  fs::is_regular_file(base(g) / L"backups" / r.backup) &&
                  !reparse(base(g) / L"backups" / r.backup),
              "Missing original-file backup");
    }
    require(s.files.emplace(lower(r.file), r).second,
            "Duplicate installed path");
  }
  return s;
}
void writeState(const fs::path &g, const State &s) {
  auto temp = base(g) / L"state.new";
  Ini i(temp);
  i.reset();
  i.set(L"Meta", L"Magic", L"HQJP-Installer-1");
  i.set(L"Meta", L"Version", s.version);
  i.set(L"Meta", L"Language", s.language);
  i.set(L"Meta", L"LanguageName", s.name);
  i.set(L"Meta", L"Game", g.wstring());
  i.set(L"Meta", L"Count", std::to_wstring(s.files.size()));
  int n = 0;
  for (auto &e : s.files) {
    auto sec = L"File" + std::to_wstring(n++);
    i.set(sec, L"Path", e.second.file);
    i.set(sec, L"Hash", e.second.digest);
    i.set(sec, L"Backup", e.second.backup);
  }
  i.flush();
  require(MoveFileExW(temp.c_str(), (base(g) / L"state.ini").c_str(),
                      MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0,
          "Cannot commit installer state");
}
State manifest(const fs::path &payload, const fs::path &path) {
  Ini i(path);
  require(i.get(L"Meta", L"Magic") == L"HQJP-Payload-1",
          "Invalid payload manifest");
  State s;
  s.version = i.get(L"Meta", L"Version");
  s.language = i.get(L"Meta", L"Language");
  s.name = i.get(L"Meta", L"LanguageName");
  require(!s.version.empty() && !s.language.empty(),
          "Missing package metadata");
  for (int n = 0; n < i.count(); n++) {
    auto sec = L"File" + std::to_wstring(n);
    Record r{relative(i.get(sec, L"Path")), lower(i.get(sec, L"Hash")), L""};
    checkLinks(payload, r.file);
    require(digestValid(r.digest) && fs::is_regular_file(payload / r.file) &&
                hash(payload / r.file) == r.digest,
            "Payload checksum mismatch: " + utf8(r.file));
    require(s.files.emplace(lower(r.file), r).second,
            "Duplicate payload entry");
  }
  require(fs::is_regular_file(payload / Uninstaller),
          "Uninstaller has not been generated");
  s.files[lower(Uninstaller)] = {Uninstaller, hash(payload / Uninstaller), L""};
  return s;
}
std::set<std::wstring> unionFiles(const State &a, const State &b) {
  std::set<std::wstring> r;
  for (auto &s : {a, b})
    for (auto &e : s.files)
      r.insert(e.second.file);
  return r;
}
void tidy(const fs::path &g, const std::set<std::wstring> &files) {
  std::set<fs::path> dirs;
  for (auto &r : files) {
    auto p = (g / r).parent_path();
    while (p != g && p.wstring().size() > g.wstring().size()) {
      dirs.insert(p);
      p = p.parent_path();
    }
  }
  std::vector<fs::path> list(dirs.begin(), dirs.end());
  std::sort(list.begin(), list.end(), [](auto &a, auto &b) {
    return a.wstring().size() > b.wstring().size();
  });
  std::error_code ec;
  for (auto &p : list)
    if (fs::is_directory(p) && !reparse(p) && fs::is_empty(p))
      fs::remove(p, ec);
}
struct Transaction {
  fs::path g, dir;
  std::set<std::wstring> files;
  std::vector<std::wstring> addedBackups;
  bool active = false;
  Transaction(const fs::path &game, const std::set<std::wstring> &f)
      : g(game), dir(base(g) / L"transaction"), files(f) {
    require(!fs::exists(dir),
            "An unfinished transaction exists; recover it before proceeding");
    checkPrivate(g);
    for (auto &r : files)
      checkLinks(g, r);
    fs::create_directories(dir);
    try {
      Ini i(dir / L"tx.ini");
      i.reset();
      i.set(L"Meta", L"Magic", L"HQJP-Transaction-1");
      i.set(L"Meta", L"Count", std::to_wstring(files.size()));
      int n = 0;
      for (auto &r : files) {
        auto sec = L"File" + std::to_wstring(n);
        i.set(sec, L"Path", r);
        if (fs::exists(g / r)) {
          require(fs::is_regular_file(g / r), "A target file is a directory");
          copyFile(g / r, dir / (std::to_wstring(n) + L".bin"));
          i.set(sec, L"Exists", L"1");
        }
        n++;
      }
      if (fs::exists(base(g) / L"state.ini"))
        copyFile(base(g) / L"state.ini", dir / L"old-state.ini");
      i.set(L"Meta", L"Ready", L"1");
      i.flush();
      active = true;
    } catch (...) {
      fs::remove_all(dir);
      throw;
    }
  }
  void rollback() {
    if (!active)
      return;
    Ini i(dir / L"tx.ini");
    int n = 0;
    for (auto &r : files) {
      auto sec = L"File" + std::to_wstring(n);
      if (i.get(sec, L"Exists") == L"1")
        copyFile(dir / (std::to_wstring(n) + L".bin"), g / r);
      else if (fs::is_regular_file(g / r))
        fs::remove(g / r);
      n++;
    }
    if (fs::exists(dir / L"old-state.ini"))
      copyFile(dir / L"old-state.ini", base(g) / L"state.ini");
    else
      fs::remove(base(g) / L"state.ini");
    for (auto &b : addedBackups)
      fs::remove(base(g) / L"backups" / b);
    finish();
  }
  void finish() {
    require(active, "No active transaction");
    require(Ini(dir / L"tx.ini").get(L"Meta", L"Magic") ==
                L"HQJP-Transaction-1",
            "Invalid transaction marker");
    fs::remove_all(dir);
    active = false;
    tidy(g, files);
  }
};
void recover(const fs::path &g) {
  auto dir = base(g) / L"transaction";
  if (!fs::exists(dir))
    return;
  checkPrivate(g);
  Ini i(dir / L"tx.ini");
  require(i.get(L"Meta", L"Magic") == L"HQJP-Transaction-1",
          "Unrecognized transaction folder; preserve it for manual recovery");
  if (i.get(L"Meta", L"Ready") == L"1") {
    std::set<std::wstring> paths;
    for (int n = 0; n < i.count(); n++) {
      auto sec = L"File" + std::to_wstring(n);
      auto r = relative(i.get(sec, L"Path"));
      paths.insert(r);
      checkLinks(g, r);
      if (i.get(sec, L"Exists") == L"1") {
        auto snapshot = dir / (std::to_wstring(n) + L".bin");
        require(fs::is_regular_file(snapshot) && !reparse(snapshot),
                "Transaction snapshot is missing");
        copyFile(snapshot, g / r);
      } else if (fs::is_regular_file(g / r))
        fs::remove(g / r);
    }
    if (fs::exists(dir / L"old-state.ini"))
      copyFile(dir / L"old-state.ini", base(g) / L"state.ini");
    else
      fs::remove(base(g) / L"state.ini");
  }
  fs::remove_all(dir);
}
std::wstring cfgValue(const std::wstring &text, const std::wstring &section,
                      const std::wstring &key) {
  std::wistringstream f(text);
  std::wstring line, current;
  while (std::getline(f, line)) {
    auto s = trim(line);
    if (s.size() > 1 && s.front() == L'[' && s.back() == L']')
      current = lower(s.substr(1, s.size() - 2));
    auto eq = s.find(L'=');
    if (current == lower(section) && eq != s.npos &&
        lower(trim(s.substr(0, eq))) == lower(key))
      return trim(s.substr(eq + 1));
  }
  return L"";
}
std::wstring mergeLocale(const std::wstring &existing,
                         const std::wstring &source, const std::wstring &lang) {
  auto previous = cfgValue(existing, L"Localization", L"LanguageCode");
  bool same = lower(previous) == lower(lang) ||
              (previous.empty() && lower(lang) == L"ja");
  std::map<std::wstring, std::pair<std::wstring, std::wstring>> updates;
  for (auto k : {L"LanguageCode", L"LanguageName", L"LanguageAliases"})
    updates[L"localization/" + lower(k)] = {
        k, cfgValue(source, L"Localization", k)};
  if (!same)
    updates[L"display/font"] = {L"Font", cfgValue(source, L"Display", L"Font")};
  std::set<std::wstring> seen;
  std::wstring out, current, line;
  std::wistringstream f(existing);
  while (std::getline(f, line)) {
    auto s = trim(line);
    if (s.size() > 1 && s.front() == L'[' && s.back() == L']')
      current = lower(s.substr(1, s.size() - 2));
    auto eq = s.find(L'=');
    auto id = current + L"/" + lower(trim(s.substr(0, eq)));
    if (eq != s.npos && updates.count(id)) {
      out += updates[id].first + L" = " + updates[id].second + L"\r\n";
      seen.insert(id);
    } else
      out += line + L"\n";
  }
  for (auto section : {L"localization", L"display"}) {
    bool heading = false;
    for (auto &u : updates)
      if (u.first.rfind(std::wstring(section) + L"/", 0) == 0 &&
          !seen.count(u.first)) {
        if (!heading) {
          out += std::wstring(L"\r\n[") +
                 (std::wstring(section) == L"display" ? L"Display"
                                                      : L"Localization") +
                 L"]\r\n";
          heading = true;
        }
        out += u.second.first + L" = " + u.second.second + L"\r\n";
      }
  }
  return out;
}
int conflicts(const fs::path &g, const State &old, const State &payload) {
  int count = 0;
  for (auto &e : payload.files) {
    auto p = g / e.second.file;
    checkLinks(g, e.second.file);
    if (!fs::exists(p))
      continue;
    require(fs::is_regular_file(p), "A target is not a file");
    auto it = old.files.find(e.first);
    if (it == old.files.end() || (hash(p) != it->second.digest &&
                                  e.first.find(L"config\\") == e.first.npos))
      count++;
  }
  return count;
}
bool removeOwned(const fs::path &g, const Record &r) {
  auto p = g / r.file;
  checkLinks(g, r.file);
  if (!fs::exists(p))
    return true;
  if (!fs::is_regular_file(p) || hash(p) != r.digest)
    return false;
  if (r.backup.empty())
    fs::remove(p);
  else
    copyFile(base(g) / L"backups" / r.backup, p);
  return true;
}
void install(const fs::path &input, const fs::path &payload, const fs::path &mf,
             int failAfter = 0, bool backupExisting = true) {
  auto g = gamePath(input);
  notRunning(g);
  checkPrivate(g);
  writable(g);
  recover(g);
  auto old = readState(g), fresh = manifest(payload, mf);
  writable(g);
  auto paths = unionFiles(old, fresh);
  Transaction tx(g, paths);
  std::vector<std::wstring> used;
  try {
    State next = fresh;
    next.files = old.files;
    for (auto &e : old.files)
      if (!fresh.files.count(e.first) && removeOwned(g, e.second)) {
        next.files.erase(e.first);
        if (!e.second.backup.empty())
          used.push_back(e.second.backup);
      }
    int copied = 0;
    for (auto &e : fresh.files) {
      Record r = e.second;
      auto prior = old.files.find(e.first);
      auto dest = g / r.file;
      if (prior != old.files.end())
        r.backup = prior->second.backup;
      else if (backupExisting && fs::exists(dest)) {
        r.backup = guid() + L".bin";
        copyFile(dest, base(g) / L"backups" / r.backup);
        tx.addedBackups.push_back(r.backup);
      }
      if (backupExisting && prior != old.files.end() && fs::exists(dest) &&
          hash(dest) != prior->second.digest &&
          e.first.find(L"config\\") == e.first.npos) {
        auto extra = L"changed-" + guid() + L".bin";
        copyFile(dest, base(g) / L"backups" / extra);
      }
      if (fs::exists(dest) &&
          e.first == L"hqjp\\bepinex\\config\\bepinex.cfg") {
      } else if (fs::exists(dest) &&
                 e.first ==
                     L"hqjp\\bepinex\\config\\hellishquartjp.localization.cfg")
        writeUtf8(dest, mergeLocale(readText(dest), readText(payload / r.file),
                                    fresh.language));
      else
        copyFile(payload / r.file, dest);
      // Retain the package hash: user settings preserved/merged during an
      // update must remain distinguishable from files owned by the package.
      r.digest = e.second.digest;
      next.files[e.first] = r;
      if (failAfter && ++copied == failAfter)
        throw Error("Injected copy failure");
    }
    writeState(g, next);
    tx.finish();
    for (auto &b : used) {
      std::error_code ec;
      fs::remove(base(g) / L"backups" / b, ec);
    }
  } catch (...) {
    try {
      tx.rollback();
    } catch (...) {
      throw Error("Installation failed and rollback was incomplete; keep "
                  "HQJP/Installer/transaction for recovery");
    }
    throw;
  }
}
int uninstall(const fs::path &input) {
  auto g = gamePath(input);
  notRunning(g);
  checkPrivate(g);
  writable(g);
  recover(g);
  require(fs::exists(base(g) / L"state.ini"), "Installer state is missing");
  auto old = readState(g);
  writable(g);
  auto paths = unionFiles(old, {});
  Transaction tx(g, paths);
  auto left = old;
  std::vector<std::wstring> used;
  try {
    for (auto &e : old.files)
      if (removeOwned(g, e.second)) {
        left.files.erase(e.first);
        if (!e.second.backup.empty())
          used.push_back(e.second.backup);
      }
    if (left.files.empty())
      fs::remove(base(g) / L"state.ini");
    else
      writeState(g, left);
    tx.finish();
    for (auto &b : used) {
      std::error_code ec;
      fs::remove(base(g) / L"backups" / b, ec);
    }
    std::error_code ec;
    for (auto p : {base(g) / L"backups", base(g), g / L"HQJP"})
      if (fs::is_directory(p) && fs::is_empty(p))
        fs::remove(p, ec);
    tidy(g, paths);
    return (int)left.files.size();
  } catch (...) {
    tx.rollback();
    throw;
  }
}

struct Node {
  std::wstring value;
  std::map<std::wstring, Node> child;
};
struct Vdf {
  std::wstring s;
  size_t p = 0;
  std::wstring token() {
    while (p < s.size()) {
      if (iswspace(s[p])) {
        p++;
        continue;
      }
      if (s[p] == L'/' && p + 1 < s.size() && s[p + 1] == L'/') {
        while (p < s.size() && s[p] != L'\n')
          p++;
        continue;
      }
      break;
    }
    if (p == s.size())
      return L"";
    wchar_t c = s[p++];
    if (c == L'{' || c == L'}')
      return std::wstring(1, c);
    std::wstring r;
    if (c == L'"') {
      while (p < s.size()) {
        c = s[p++];
        if (c == L'"')
          return r;
        if (c == L'\\' && p < s.size() && (s[p] == L'\\' || s[p] == L'"'))
          c = s[p++];
        r += c;
      }
      throw Error("Unclosed VDF string");
    }
    r += c;
    while (p < s.size() && !iswspace(s[p]) && s[p] != L'{' && s[p] != L'}')
      r += s[p++];
    return r;
  }
  Node parse(int depth = 0) {
    require(depth < 32, "VDF nesting too deep");
    Node n;
    for (;;) {
      auto k = token();
      if (k.empty()) {
        require(depth == 0, "Unclosed VDF block");
        return n;
      }
      if (k == L"}") {
        require(depth > 0, "Unexpected VDF block end");
        return n;
      }
      require(k != L"{", "Unexpected VDF block");
      auto v = token();
      require(v != L"}", "Missing VDF value");
      Node c;
      if (v == L"{")
        c = parse(depth + 1);
      else
        c.value = v;
      n.child[lower(k)] = c;
    }
  }
};
std::vector<fs::path> discover(const std::vector<fs::path> &roots) {
  std::vector<fs::path> found;
  std::set<std::wstring> visited, unique;
  auto add = [&](const fs::path &p) {
    try {
      auto g = gamePath(p);
      if (unique.insert(lower(g.wstring())).second)
        found.push_back(g);
    } catch (...) {
    }
  };
  for (auto &root : roots) {
    std::vector<fs::path> libraries{root};
    try {
      Vdf p{readText(root / L"steamapps/libraryfolders.vdf")};
      auto doc = p.parse();
      for (auto &e : doc.child[L"libraryfolders"].child) {
        auto path = e.second.child.count(L"path")
                        ? e.second.child[L"path"].value
                        : e.second.value;
        if (!path.empty())
          libraries.emplace_back(path);
      }
    } catch (...) {
    }
    for (auto &lib : libraries) {
      if (!visited.insert(lower(lib.wstring())).second)
        continue;
      try {
        Vdf p{readText(lib / L"steamapps/appmanifest_1000360.acf")};
        auto app = p.parse().child[L"appstate"];
        require(app.child[L"appid"].value == L"1000360", "Wrong AppID");
        auto name = fs::path(app.child[L"installdir"].value);
        require(!name.empty() && !name.is_absolute() && !name.has_root_name(),
                "Bad Steam install directory");
        for (auto &part : name)
          require(part != L"..", "Bad Steam install directory");
        add(lib / L"steamapps/common" / name);
      } catch (...) {
      }
    }
  }
  return found;
}
std::wstring registry(HKEY hive, REGSAM view, const wchar_t *path,
                      const wchar_t *name) {
  HKEY k;
  std::wstring value;
  if (RegOpenKeyExW(hive, path, 0, KEY_READ | view, &k) == ERROR_SUCCESS) {
    DWORD type = 0, n = 0;
    if (RegQueryValueExW(k, name, 0, &type, 0, &n) == ERROR_SUCCESS &&
        (type == REG_SZ || type == REG_EXPAND_SZ) && n < 65536) {
      std::vector<wchar_t> b(n / 2 + 2, 0);
      if (RegQueryValueExW(k, name, 0, &type, (LPBYTE)b.data(), &n) ==
          ERROR_SUCCESS)
        value = b.data();
    }
    RegCloseKey(k);
  }
  return value;
}
std::vector<fs::path> steamGames() {
  std::vector<fs::path> roots;
  for (auto view : {KEY_WOW64_32KEY, KEY_WOW64_64KEY}) {
    for (auto spec : {std::make_pair(HKEY_CURRENT_USER, L"SteamPath"),
                      std::make_pair(HKEY_LOCAL_MACHINE, L"InstallPath")}) {
      auto p =
          registry(spec.first, view, L"Software\\Valve\\Steam", spec.second);
      if (!p.empty())
        roots.emplace_back(p);
    }
  }
  auto found = discover(roots);
  for (auto view : {KEY_WOW64_32KEY, KEY_WOW64_64KEY}) {
    auto p = registry(HKEY_LOCAL_MACHINE, view,
                      L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall"
                      L"\\Steam App 1000360",
                      L"InstallLocation");
    try {
      if (!p.empty()) {
        auto g = gamePath(p);
        if (std::none_of(found.begin(), found.end(), [&](auto &a) {
              return lower(a.wstring()) == lower(g.wstring());
            }))
          found.push_back(g);
      }
    } catch (...) {
    }
  }
  return found;
}
} // namespace hq
#ifndef HQJP_SUPPORT_TEST
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  int argc = 0;
  wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (!argv || argc < 3)
    return 2;
  hq::fs::path result = argv[argc - 1];
  int code = 0;
  try {
    hq::Ini out(result);
    out.reset();
    out.set(L"Result", L"Code", L"2");
    std::wstring action = argv[1];
    if (action == L"detect") {
      auto games = hq::steamGames();
      out.set(L"Steam", L"Count", std::to_wstring(games.size()));
      for (size_t n = 0; n < games.size(); n++)
        out.set(L"Steam", std::to_wstring(n), games[n].wstring());
    } else {
      hq::require(argc >= 4, "Missing game folder");
      auto g = hq::gamePath(argv[2]);
      out.set(L"Result", L"Game", g.wstring());
      out.set(L"Result", L"InstallKey", hq::key(g));
      if (action == L"validate")
        hq::notRunning(g);
      else if (action == L"check") {
        hq::require(argc == 6, "Invalid check arguments");
        hq::notRunning(g);
        hq::checkPrivate(g);
        auto old = hq::readState(g), payload = hq::manifest(argv[3], argv[4]);
        out.set(L"Result", L"Conflicts",
                std::to_wstring(hq::conflicts(g, old, payload)));
        hq::writable(g);
      } else if (action == L"install") {
        hq::require(argc == 6 ||
                        (argc == 7 && std::wstring(argv[5]) == L"--no-backup"),
                    "Invalid install arguments");
        hq::install(g, argv[3], argv[4], 0, argc == 6);
      } else if (action == L"uninstall")
        out.set(L"Result", L"Preserved", std::to_wstring(hq::uninstall(g)));
      else
        throw hq::Error("Unknown installer action");
    }
    out.set(L"Result", L"Code", L"0");
    out.flush();
  } catch (const hq::Error &e) {
    code = e.code;
    try {
      hq::Ini out(result);
      out.set(L"Result", L"Code", std::to_wstring(code));
      out.set(L"Result", L"Message", hq::wide(e.what()));
      out.flush();
    } catch (...) {
    }
  } catch (const std::filesystem::filesystem_error &e) {
    code = (e.code().value() == ERROR_ACCESS_DENIED || e.code().value() == 13)
               ? 740
               : 2;
    try {
      hq::Ini out(result);
      out.set(L"Result", L"Code", std::to_wstring(code));
      out.set(L"Result", L"Message", hq::wide(e.what()));
      out.flush();
    } catch (...) {
    }
  } catch (const std::exception &e) {
    code = 2;
    try {
      hq::Ini out(result);
      out.set(L"Result", L"Code", L"2");
      out.set(L"Result", L"Message", hq::wide(e.what()));
      out.flush();
    } catch (...) {
    }
  }
  LocalFree(argv);
  return code;
}
#endif
