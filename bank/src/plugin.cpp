// ViceJobsBank.asi: pays ViceJobs' earnings into the game's own money, BuckMe (the phone's bank app) or pocket cash.
// A ViceHook plugin (put it beside ViceHook.dll and ViceMenu.asi, in the mods folder). The Lua mod can't reach the
// game's money (there is no native for it), so it asks this plugin through files in mods\scripts\vicejobs\ (ipc.hpp).
// The game side is bank_game.c, a port of Kerosene's wallet (MIT): build 1.0.2.1 only, checked before anything runs.
#include <windows.h>

#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

#include "bank_game.h"
#include "fx_game.h"
#include "ipc.hpp"
#include "main.h"

namespace {

constexpr const char* kVersion = "0.3.0";
constexpr uint64_t kPlayerPedId = 0x6471F11FF69D8A77ull;  // PLAYER::PLAYER_PED_ID (verified-medium in ViceHook's NativeDB)

HMODULE g_module;
std::wstring g_dir;  // mods\scripts\vicejobs\ (ViceHook answers GetModuleFileName with the mods folder for its copies)

void log(const char* fmt, ...) {
    char text[600] = "ViceJobsBank: ";
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(text + 14, sizeof(text) - 14, fmt, ap);
    va_end(ap);
    logLine(text);
}

std::wstring folderOf(HMODULE module) {
    wchar_t path[MAX_PATH];
    DWORD n = module ? GetModuleFileNameW(module, path, MAX_PATH) : 0;
    if (n == 0 || n >= MAX_PATH) return L"";
    std::wstring s(path, n);
    s.resize(s.find_last_of(L"\\/") + 1);
    return s;
}

bool isDir(const std::wstring& path) {
    const DWORD a = GetFileAttributesW(path.c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

// ViceJobs' folder: scripts\vicejobs\ beside this .asi (ViceHook answers GetModuleFileName with the mods folder for the
// copy it loads); if ViceHook couldn't hook that and we see the copy in %TEMP%, the one beside ViceHook.dll.
std::wstring modFolder() {
    const std::wstring mine = folderOf(g_module) + L"scripts\\vicejobs\\";
    if (isDir(mine)) return mine;
    const std::wstring hook = folderOf(GetModuleHandleW(L"ViceHook.dll"));
    if (!hook.empty() && isDir(hook + L"scripts\\vicejobs\\")) return hook + L"scripts\\vicejobs\\";
    return mine;
}

bool readAll(const std::wstring& path, std::string* out) {
    HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size{};
    bool ok = GetFileSizeEx(h, &size) && size.QuadPart >= 0 && size.QuadPart < 4 * 1024 * 1024;
    out->clear();
    if (ok && size.QuadPart > 0) {
        out->resize(static_cast<size_t>(size.QuadPart));
        DWORD got = 0;
        ok = ReadFile(h, &(*out)[0], static_cast<DWORD>(size.QuadPart), &got, nullptr) && got == size.QuadPart;
    }
    CloseHandle(h);
    return ok;
}

bool writeAll(const std::wstring& path, const std::string& text) {
    std::wstring tmp = path + L".tmp";
    HANDLE h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    DWORD put = 0;
    bool ok = WriteFile(h, text.data(), static_cast<DWORD>(text.size()), &put, nullptr) && put == text.size();
    CloseHandle(h);
    return ok && MoveFileExW(tmp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
}

void waitMs(uint32_t ms) { scriptWait(ms); }

void playerRef(uint64_t ref[2]) {
    nativeInit(kPlayerPedId);
    const uint64_t* r = nativeCall();
    ref[0] = r ? r[0] : 0;
    ref[1] = r ? r[1] : 0;
}

bool nativeBool(uint64_t id, const uint64_t* args, int n) {
    nativeInit(id);
    for (int i = 0; i < n; ++i) nativePush64(args[i]);
    const uint64_t* r = nativeCall();
    return r && (r[0] & 0xFFFFFFFFull) != 0;
}

// In the world: the player's ped exists and is alive, no loading or faded screen, no character switch. Only natives
// (the same ones every script uses) are called here; the game's own functions are called only once this has held
// for kSettleMs without a break, so nothing is touched while the game is starting or loading.
constexpr uint64_t kDoesEntityExist = 0xD1F0E9882BD42914ull, kIsEntityDead = 0x18AFB44582A4E077ull,
                   kIsScreenFadedOut = 0x20D007B80AB8D37Full, kIsSwitchInProgress = 0xAD6886E212DF34E0ull;
constexpr uint64_t kSettleMs = 20000;
uint64_t g_inWorldSince = 0;

bool settled(uint64_t now) {
    uint64_t ref[2];
    playerRef(ref);
    const bool in = (ref[0] | ref[1]) != 0 && nativeBool(kDoesEntityExist, ref, 2) && !nativeBool(kIsEntityDead, ref, 2) &&
                    !nativeBool(kIsScreenFadedOut, nullptr, 0) && !nativeBool(kIsSwitchInProgress, nullptr, 0);
    if (!in) { g_inWorldSince = 0; return false; }
    if (g_inWorldSince == 0) g_inWorldSince = now;
    return now - g_inWorldSince >= kSettleMs;
}

const char* codeName(int r) {
    switch (r) {
        case VJB_OK: return "ok";
        case VJB_UNSUPPORTED: return "unsupported";
        case VJB_NOPLAYER: return "no-player";
        case VJB_NOTREADY: return "not-ready";
        case VJB_NOCASHITEM: return "no-cash-item";
        case VJB_INVALID: return "invalid";
        case VJB_ATLIMIT: return "at-limit";
        case VJB_FAULTED: return "faulted";
        case VJB_NOOWNWALLET: return "no-own-wallet";
        case VJB_REFUSED: return "refused";
        case VJB_UNCONFIRMED: return "unconfirmed";
    }
    return "error";
}

bool transient(int r) { return r == VJB_NOPLAYER || r == VJB_NOTREADY; }

// Cash through the game's own transaction (works from $0), else the wallet's own change. 1 done, 0 retry, -1 not paid.
int payCash(const vjb::Request& q, vjb::Result* res) {
    int64_t b = 0, a = 0;
    if (vjb_credit_supported()) {
        uint64_t ref[2];
        playerRef(ref);
        int64_t paid = 0;
        const int r = vjb_credit(ref, q.amount, &paid, &b, &a, waitMs);
        if (r == VJB_OK || r == VJB_UNCONFIRMED) {  // unconfirmed: taken by the game, booked a little later
            res->ok = true, res->before = b, res->after = r == VJB_OK ? a : b + paid, res->where = "cash";
            if (paid < q.amount) {  // the wallet's $20,000 cap: the rest to BuckMe
                int64_t b2 = 0, a2 = 0;
                const int r2 = vjb_add(VJB_BANK, q.amount - paid, &b2, &a2);
                res->where = r2 == VJB_OK ? "cash+bank" : "cash-partial";
                if (r2 != VJB_OK) log("%lld of %lld paid in cash (the wallet is full); BuckMe refused the rest: %s",
                                      (long long)paid, (long long)q.amount, codeName(r2));
            }
            return 1;
        }
        if (transient(r)) return 0;
        if (r == VJB_FAULTED) return res->error = codeName(r), -1;
        log("cash through the transaction call: %s; trying the wallet's own change", codeName(r));
    }
    const int r = vjb_add(VJB_WALLET, q.amount, &b, &a);
    if (r == VJB_OK) return res->ok = true, res->before = b, res->after = a, res->where = "cash", 1;
    if (transient(r)) return 0;
    res->error = codeName(r);
    return -1;
}

// One transfer. True when it is final (paid, or failed for good); false: try again in a few seconds.
bool pay(const vjb::Request& q, vjb::Result* res) {
    *res = vjb::Result{};
    res->id = q.id;
    res->amount = q.amount;
    int64_t bal[4] = {0, 0, 0, 0};
    const bool known = vjb_balances(bal) == VJB_OK;
    const char* where = "bank";  // where the money went, for ViceJobs' note: bank, or bank because cash couldn't take it
    if (q.target == "cash") {
        if (known && bal[0] + q.amount > VJB_WALLET_CAP) {
            log("transfer %s: the wallet would pass $20,000, so BuckMe instead", q.id.c_str());
            where = "bank-cash-full";
        } else {
            const int c = payCash(q, res);
            if (c != -1) return c == 1;
            if (res->error == "faulted") return true;
            log("transfer %s: cash not paid (%s), so BuckMe instead", q.id.c_str(), res->error.c_str());
            where = "bank-cash-failed";
        }
    }
    int64_t b = 0, a = 0;
    int r = vjb_add(VJB_BANK, q.amount, &b, &a);
    if (r == VJB_OK) {
        res->ok = true, res->before = b, res->after = a, res->where = where;
        res->error.clear();
        return true;
    }
    if (transient(r)) return false;
    if (r == VJB_NOCASHITEM && q.target == "bank") {  // no BuckMe item yet: cash then
        log("transfer %s: BuckMe has no balance item, paying cash", q.id.c_str());
        const int c = payCash(q, res);
        if (c != -1) return c == 1;
        return true;
    }
    res->ok = false;
    res->error = codeName(r);
    return true;
}

void scriptMain() {
    g_dir = modFolder();
    const char* why = "";
    const bool usable = vjb_check(reinterpret_cast<uint64_t>(getGameBase()), &why) != 0;
    log("%s %s (game build %u, folder %ls)", kVersion, usable ? "ready" : "not usable:", getGameVersion(), g_dir.c_str());
    if (!usable) log("%s", why);
    std::string text;
    std::vector<vjb::Result> results;
    if (readAll(g_dir + L"bank_results.txt", &text)) results = vjb::parseResults(text);
    struct Wait { std::string id; uint64_t until; };
    std::vector<Wait> backoff;
    uint64_t nextRequests = 0, nextStatus = 0, nextBalances = 0, nextSettle = 0;
    int64_t bal[4] = {-1, -1, -1, -1};
    bool inGame = false;
    fxStart(g_dir);
    for (;;) {
        const uint64_t now = GetTickCount64();
        if (now >= nextSettle) nextSettle = now + 250, inGame = settled(now);
        fxFrame(now, inGame);
        if (!inGame) bal[0] = bal[1] = -1;
        if (inGame && now >= nextRequests) {
            nextRequests = now + 1000;
            if (readAll(g_dir + L"bank_requests.txt", &text)) {
                const std::vector<vjb::Request> requests = vjb::parseRequests(text);
                bool dirty = false;
                for (const vjb::Request& q : requests) {
                    if (vjb::hasResult(results, q.id)) continue;
                    bool waiting = false;
                    for (const Wait& w : backoff) waiting = waiting || (w.id == q.id && now < w.until);
                    if (waiting) continue;
                    vjb::Result res;
                    if (!vjb_check(reinterpret_cast<uint64_t>(getGameBase()), &why)) {
                        res.id = q.id, res.amount = q.amount, res.error = "unsupported";
                    } else if (!pay(q, &res)) {
                        backoff.push_back({q.id, now + 5000});
                        continue;
                    }
                    results.push_back(res);
                    dirty = true;
                    if (res.ok)
                        log("transfer %s: $%lld to %s (%lld -> %lld)", q.id.c_str(), (long long)q.amount, res.where.c_str(),
                            (long long)res.before, (long long)res.after);
                    else
                        log("transfer %s: $%lld not paid: %s", q.id.c_str(), (long long)q.amount, res.error.c_str());
                }
                if (dirty) {
                    results = vjb::trimResults(results, requests);
                    if (!writeAll(g_dir + L"bank_results.txt", vjb::formatResults(results, kVersion)))
                        log("could not write bank_results.txt in %ls", g_dir.c_str());
                }
                for (size_t i = backoff.size(); i-- > 0;)
                    if (now >= backoff[i].until) backoff.erase(backoff.begin() + static_cast<long>(i));
            }
        }
        if (now >= nextStatus) {
            nextStatus = now + 3000;
            const bool ok = vjb_check(reinterpret_cast<uint64_t>(getGameBase()), &why) != 0;
            if (ok && inGame && now >= nextBalances) {  // balances for the menu: in the world, every 15 s
                nextBalances = now + 15000;
                if (vjb_balances(bal) != VJB_OK) bal[0] = bal[1] = -1;
            }
            const char* state = !ok ? (std::string(why).find("fault") != std::string::npos ? "faulted" : "unsupported")
                                    : (inGame ? "ready" : "waiting");
            writeAll(g_dir + L"bank_status.txt",
                     vjb::formatStatus(kVersion, now, state, why, bal[0], bal[1], ok && vjb_credit_supported()));
        }
        scriptWait(0);  // every frame: the overlay is drawn each frame
    }
}

}  // namespace

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_module = module;
        scriptRegister(module, scriptMain);
    } else if (reason == DLL_PROCESS_DETACH) {
        fxStop();
        scriptUnregister(module);
    }
    return TRUE;
}
