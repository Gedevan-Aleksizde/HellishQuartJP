#define HQJP_SUPPORT_TEST
#include "../installer/Support.cpp"
#include <iostream>
using namespace hq;
void test(bool ok, const char *msg) {
  if (!ok)
    throw std::runtime_error(msg);
}
void file(const fs::path &p, const std::wstring &s) { writeUtf8(p, s); }
std::wstring escaped(std::wstring s) {
  std::wstring r;
  for (auto c : s) {
    if (c == L'\\' || c == L'"')
      r += L'\\';
    r += c;
  }
  return r;
}
void makeGame(const fs::path &g) {
  fs::create_directories(g / L"Hellish Quart_Data");
  file(g / L"Hellish Quart.exe", L"game sentinel");
  file(g / L"Hellish Quart_Data/save.sentinel", L"do not change");
}
void payload(const fs::path &p, const fs::path &manifestPath,
             const std::wstring &ver, const std::wstring &lang) {
  file(p / L"winhttp.dll", ver);
  file(p / L"HQJP/Installer/Support.exe", L"test support");
  file(p / Uninstaller, L"test uninstaller");
  file(p / L"HQJP/BepInEx/config/hellishquartjp.localization.cfg",
       L"[Localization]\nLanguageCode = " + lang +
           L"\nLanguageName = name\nLanguageAliases = aliases\n[Display]\nFont "
           L"= package font\n");
  file(p / (L"HQJP/Translations/" + lang + L".mo"), L"dictionary");
  Ini m(manifestPath);
  m.reset();
  m.set(L"Meta", L"Magic", L"HQJP-Payload-1");
  m.set(L"Meta", L"Version", ver);
  m.set(L"Meta", L"Language", lang);
  m.set(L"Meta", L"LanguageName", lang);
  std::vector<std::wstring> files{
      L"winhttp.dll", L"HQJP/Installer/Support.exe",
      L"HQJP/BepInEx/config/hellishquartjp.localization.cfg",
      L"HQJP/Translations/" + lang + L".mo"};
  m.set(L"Meta", L"Count", std::to_wstring(files.size()));
  int n = 0;
  for (auto &f : files) {
    auto sec = L"File" + std::to_wstring(n++);
    m.set(sec, L"Path", f);
    m.set(sec, L"Hash", hash(p / f));
  }
  m.flush();
}
int wmain() {
  fs::path scratch;
  try {
    wchar_t temp[32768];
    GetTempPathW(32768, temp);
    scratch = fs::path(temp) / (L"hqjp-installer-native-" + guid());
    fs::create_directories(scratch);
    auto steam = scratch / L"Steam root", lib = scratch / L"Library 日本語",
         g = lib / L"steamapps/common/Hellish Quart";
    makeGame(g);
    file(steam / L"steamapps/libraryfolders.vdf",
         L"// comment\n\"libraryfolders\" { \"0\" {\"path\" \"" +
             escaped(steam.wstring()) + L"\"} \"1\" {\"path\" \"" +
             escaped(lib.wstring()) + L"\" \"apps\" {\"1000360\" \"1\"}} }");
    file(lib / L"steamapps/appmanifest_1000360.acf",
         L"\"AppState\" {\"appid\" \"1000360\" \"installdir\" \"Hellish "
         L"Quart\"}");
    auto found = discover({steam});
    test(found.size() == 1 &&
             lower(found[0].wstring()) == lower(fs::canonical(g).wstring()),
         "Modern multi-library VDF discovery failed");
    file(steam / L"steamapps/libraryfolders.vdf",
         L"\"libraryfolders\" {\"1\" \"" + escaped(lib.wstring()) + L"\"}");
    test(discover({steam}).size() == 1, "Legacy VDF discovery failed");
    file(lib / L"steamapps/appmanifest_1000360.acf",
         L"\"AppState\" {\"appid\" \"1000360\" \"installdir\" "
         L"\"../../escape\"}");
    test(discover({steam}).empty(), "Traversal in Steam manifest accepted");
    for (auto bad :
         {L"../file", L"C:/Windows/file", L"Hellish Quart_Data/save.sentinel",
          L"HQJP/Installer/state.ini", L"HQJP/NUL.txt"}) {
      bool rejected = false;
      try {
        relative(bad);
      } catch (...) {
        rejected = true;
      }
      test(rejected, "Unsafe destination accepted");
    }
    auto p = scratch / L"payload", mf = scratch / L"manifest.ini";
    payload(p, mf, L"first", L"ja");
    file(g / L"winhttp.dll", L"original loader");
    bool failed = false;
    try {
      install(g, p, mf, 5);
    } catch (...) {
      failed = true;
    }
    test(failed && readText(g / L"winhttp.dll") == L"original loader" &&
             !fs::exists(base(g) / L"state.ini"),
         "Rollback failed");
    // Simulate an interrupted ready transaction and verify recovery before
    // attempting a new install. The game and original loader must survive.
    {
      auto fresh = manifest(p, mf);
      Transaction interrupted(g, unionFiles({}, fresh));
      file(g / L"winhttp.dll", L"interrupted write");
    }
    recover(g);
    test(readText(g / L"winhttp.dll") == L"original loader" &&
             !fs::exists(base(g) / L"transaction"),
         "Interrupted recovery failed");
    file(p / L"winhttp.dll", L"tampered payload");
    bool tampered = false;
    try {
      install(g, p, mf);
    } catch (...) {
      tampered = true;
    }
    test(tampered && readText(g / L"winhttp.dll") == L"original loader",
         "Tampered payload accepted or destination changed");
    payload(p, mf, L"first", L"ja");
    install(g, p, mf);
    test(readText(g / L"winhttp.dll") == L"first", "Initial install failed");
    auto first = readState(g);
    auto original = first.files[L"winhttp.dll"].backup;
    test(!original.empty(), "Original not backed up");
    file(g / L"HQJP/BepInEx/config/hellishquartjp.localization.cfg",
         L"[Localization]\nLanguageCode = ja\n[Display]\nFont = user font\n");
    payload(p, mf, L"second", L"ja");
    install(g, p, mf);
    test(readState(g).files[L"winhttp.dll"].backup == original,
         "Update replaced original backup");
    test(cfgValue(
             readText(g /
                      L"HQJP/BepInEx/config/hellishquartjp.localization.cfg"),
             L"Display", L"Font") == L"user font",
         "User font was lost");
    payload(p, mf, L"third", L"fr");
    install(g, p, mf);
    test(!fs::exists(g / L"HQJP/Translations/ja.mo") &&
             fs::exists(g / L"HQJP/Translations/fr.mo"),
         "Language switch left obsolete catalog");
    test(cfgValue(
             readText(g /
                      L"HQJP/BepInEx/config/hellishquartjp.localization.cfg"),
             L"Localization", L"LanguageCode") == L"fr",
         "Language switch did not update settings");
    file(g / L"HQJP/Translations/fr.mo", L"user edited translation");
    test(uninstall(g) == 2, "Modified translation/settings not preserved");
    test(readText(g / L"winhttp.dll") == L"original loader" &&
             readText(g / L"HQJP/Translations/fr.mo") ==
                 L"user edited translation",
         "Uninstall restore/preserve failed");
    test(readText(g / L"Hellish Quart.exe") == L"game sentinel" &&
             readText(g / L"Hellish Quart_Data/save.sentinel") ==
                 L"do not change",
         "Game files changed");
    auto noBackupGame = scratch / L"No backup game";
    makeGame(noBackupGame);
    file(noBackupGame / L"winhttp.dll", L"original without backup");
    payload(p, mf, L"no-backup", L"ja");
    bool noBackupFailed = false;
    try {
      install(noBackupGame, p, mf, 5, false);
    } catch (...) {
      noBackupFailed = true;
    }
    test(noBackupFailed && readText(noBackupGame / L"winhttp.dll") ==
                               L"original without backup",
         "No-backup rollback failed");
    install(noBackupGame, p, mf, 0, false);
    test(readState(noBackupGame).files[L"winhttp.dll"].backup.empty(),
         "No-backup install recorded original backup");
    file(noBackupGame / L"winhttp.dll", L"modified loader");
    install(noBackupGame, p, mf, 0, false);
    test(!fs::exists(base(noBackupGame) / L"backups"),
         "No-backup update created permanent backups");
    uninstall(noBackupGame);
    test(!fs::exists(noBackupGame / L"winhttp.dll"),
         "No-backup uninstall unexpectedly restored overwritten file");
    // A no-backup update must not discard originals retained earlier.
    file(noBackupGame / L"winhttp.dll", L"retained original");
    install(noBackupGame, p, mf);
    auto retained = readState(noBackupGame).files[L"winhttp.dll"].backup;
    install(noBackupGame, p, mf, 0, false);
    test(readState(noBackupGame).files[L"winhttp.dll"].backup == retained,
         "No-backup update discarded previous backup");
    uninstall(noBackupGame);
    test(readText(noBackupGame / L"winhttp.dll") == L"retained original",
         "Previous original backup not restored");
    fs::remove_all(scratch);
    std::cout << "PASS: modern/legacy Steam VDF, Unicode/multiple libraries, "
                 "unsafe paths, rollback, updates, language switch, backup "
                 "restoration and user-file preservation\n";
    return 0;
  } catch (const std::exception &e) {
    std::cerr << "FAIL: " << e.what() << "\n";
    if (!scratch.empty())
      std::cerr << "Fixture: " << utf8(scratch.wstring()) << "\n";
    return 1;
  }
}
