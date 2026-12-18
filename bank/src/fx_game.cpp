// ViceJobs effects in the game: centre-screen messages and the "job done" flash through ViceHook's overlay (GTA VI has
// no script drawing natives), sounds through winmm, the passenger's spoken lines through the game's own ambient speech,
// and the horn key held down (ViceJobs cancels on a 3 s hold) read with ViceHook's keyboard handler and pad state.
#include <windows.h>

#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstdio>
#include <map>
#include <string>
#include <vector>

#include "fx.hpp"
#include "fx_game.h"
#include "main.h"

namespace {

std::wstring g_dir;
uint64_t g_lastSeq = 0, g_nextPoll = 0, g_nextSaveCheck = 0;
FILETIME g_fxTime = {}, g_saveTime = {};
std::string g_hornKey = "N";
bool g_padHorn = true;
volatile int g_hornVk = 'N';
volatile bool g_keyDown = false;
bool g_padDown = false, g_hornDown = false, g_inputDirty = true;
uint64_t g_hornSince = 0;
std::map<std::string, std::vector<uint8_t>> g_sounds;
std::vector<vjfx::SafeReq> g_safeReqs;  // pavement queries, run from the frame loop when in game
std::vector<std::string> g_safeAnswers;
struct Fuel {
    bool on = false, have = false;
    uint64_t a = 0, b = 0, until = 0, next = 0;
    float factor = 1.f, last = 0.f;
};
Fuel g_fuel;

struct Shown {
    vjfx::Banner b;
    uint64_t start = 0;
};
Shown g_main, g_radio, g_status;
// The phone: an incoming call (Y answers, the horn key's neighbour is not used; pad: D-pad up answers, down declines)
vjfx::Phone g_phone;
uint64_t g_phoneStart = 0, g_nextRing = 0, g_answerSeq = 0;
std::string g_answer;
bool g_keyY = false, g_keyNo = false;
uint64_t g_flashStart = 0;
uint32_t g_flashColor = 0;

void log(const char* fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    logLine((std::string("ViceJobsBank: ") + buf).c_str());
}

bool fileTime(const std::wstring& path, FILETIME* out) {
    WIN32_FILE_ATTRIBUTE_DATA a;
    if (!GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &a)) return false;
    *out = a.ftLastWriteTime;
    return true;
}

bool readText(const std::wstring& path, std::string* out) {
    HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size;
    bool ok = GetFileSizeEx(f, &size) && size.QuadPart < (1 << 20);
    if (ok) {
        out->assign(size_t(size.QuadPart), '\0');
        DWORD got = 0;
        ok = size.QuadPart == 0 || (ReadFile(f, &(*out)[0], DWORD(size.QuadPart), &got, nullptr) && got == size.QuadPart);
    }
    CloseHandle(f);
    return ok;
}

bool writeText(const std::wstring& path, const std::string& text) {
    const std::wstring tmp = path + L".tmp";
    HANDLE f = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD put = 0;
    bool ok = WriteFile(f, text.data(), DWORD(text.size()), &put, nullptr) && put == text.size();
    CloseHandle(f);
    return ok && MoveFileExW(tmp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING);
}

// ---- natives ------------------------------------------------------------------------------------------------------

constexpr uint64_t kPlayerPedId = 0x6471F11FF69D8A77ull, kVehiclePedIsUsing = 0xE5D157829F6B52FEull,
                   kPedInSeat = 0x8F49AC9944BF22DDull, kPlaySpeech = 0xD72BDB9D71FB0122ull,
                   kPlayingContext = 0x56C92433B5671DD7ull, kDoesEntityExist = 0xD1F0E9882BD42914ull,
                   kDeleteEntity = 0x42E65B68B32C7387ull,
                   kSafeCoord = 0x75BE663549E37178ull,
                   kSetPetrol = 0x27AF2B2CB362AC7Bull,   // _SET_PETROL_LEVEL_FRACTION (vehicle, 0..1), Kerosene fuel.cpp
                   kReadPetrol = 0x9D3825FF88C2ACF0ull;  // _GET_VEHICLE_PETROL_CAPACITY_AND_LEVEL (vehicle, float*, float*)  // PATHFIND::GET_SAFE_COORD_FOR_PED (V, b, out*, i)

struct Ent { uint64_t a = 0, b = 0; bool valid() const { return (a | b) != 0; } };

Ent entResult() {
    const uint64_t* r = nativeCall();
    Ent e;
    if (r) e.a = r[0], e.b = r[1];
    return e;
}

Ent playerVehicle() {
    nativeInit(kPlayerPedId);
    Ent p = entResult();
    if (!p.valid()) return {};
    nativeInit(kVehiclePedIsUsing);
    nativePush64(p.a);
    nativePush64(p.b);
    nativePush64(0);
    return entResult();
}

Ent pedInSeat(Ent v, int seat) {
    nativeInit(kPedInSeat);
    nativePush64(v.a);
    nativePush64(v.b);
    nativePush64(uint64_t(int64_t(seat)));
    return entResult();
}

bool exists(Ent e) {
    if (!e.valid()) return false;
    nativeInit(kDoesEntityExist);
    nativePush64(e.a);
    nativePush64(e.b);
    const uint64_t* r = nativeCall();
    return r && (r[0] & 0xFFFFFFFFull) != 0;
}

// The trailer hooked to the player's vehicle: GET_VEHICLE_TRAILER_VEHICLE writes it through a pointer (Lua can't
// pass one), then its model key (GET_ENTITY_MODEL gives the 64-bit key) and its parts (ViceHook's getVehicleParts,
// looked up at run time: ViceHook 0.9.0 and later). Answer: "<id> 1 <model key hex> <n> <part> <part> ..." or "<id> 0".
constexpr uint64_t kTrailerOf = 0x613CF8BE307985DCull, kEntityModel = 0x6DEF2C9A2589560Cull;
typedef int (*GetPartsFn)(Vehicle, uint32_t*, int);

std::string trailerReport(uint64_t id) {
    char head[96];
    snprintf(head, sizeof head, "# ViceJobsBank: the trailer behind the player\n%llu ", (unsigned long long)id);
    Ent v = playerVehicle();
    if (!v.valid()) return std::string(head) + "0 no-vehicle\n";
    alignas(16) Ent t;
    nativeInit(kTrailerOf);
    nativePush64(v.a);
    nativePush64(v.b);
    nativePush64(reinterpret_cast<uint64_t>(&t));
    const uint64_t* r = nativeCall();
    if (!r || !(r[0] & 0xFFFFFFFFull) || !t.valid()) return std::string(head) + "0 no-trailer\n";
    nativeInit(kEntityModel);
    nativePush64(t.a);
    nativePush64(t.b);
    r = nativeCall();
    const uint64_t model = r ? r[0] : 0;
    std::string out = head;
    char buf[64];
    snprintf(buf, sizeof buf, "1 %016llX", (unsigned long long)model);
    out += buf;
    HMODULE vhm = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCSTR>(&getPadState), &vhm);
    GetPartsFn parts = vhm ? reinterpret_cast<GetPartsFn>(GetProcAddress(vhm, "getVehicleParts")) : nullptr;
    std::vector<uint32_t> ids(512);
    Vehicle tv;
    tv.a = t.a, tv.b = t.b;
    int n = parts ? parts(tv, ids.data(), int(ids.size())) : -1;
    if (n > int(ids.size())) ids.resize(n), n = parts(tv, ids.data(), n);
    snprintf(buf, sizeof buf, " %d", n);
    out += buf;
    for (int i = 0; i < n && i < int(ids.size()); ++i) {
        snprintf(buf, sizeof buf, " %08X", ids[i]);
        out += buf;
    }
    log("trailer: model %016llX, %d parts", (unsigned long long)model, n);
    return out + "\n";
}

// DELETE_ENTITY takes a pointer to the 16-byte entity (ViceMenu deletes its peds the same way).
void deleteEntity(Ent e) {
    if (!exists(e)) return;
    alignas(16) Ent copy = e;
    nativeInit(kDeleteEntity);
    nativePush64(reinterpret_cast<uint64_t>(&copy));
    nativeCall();
}

// Nearest pavement around a point, as the game finds it for its own pedestrians. Flags: only pavement (1),
// not in an interior (4), not in water (8). The vector goes in as two cells (x, y, z, pad), the answer comes back
// through a pointer to the same 16-byte vector.
bool safeCoord(const vjfx::SafeReq& q, float out[3]) {
    alignas(16) float in[4] = {q.x, q.y, q.z, 0.f};
    alignas(16) float res[8] = {};
    uint64_t cells[2];
    std::memcpy(cells, in, 16);
    nativeInit(kSafeCoord);
    nativePush64(cells[0]);
    nativePush64(cells[1]);
    nativePush64(1);
    nativePush64(reinterpret_cast<uint64_t>(&res[0]));
    nativePush64(1 | 4 | 8);
    const uint64_t* r = nativeCall();
    if (!r || (r[0] & 0xFF) == 0) return false;
    if (res[0] == 0.f && res[1] == 0.f) return false;
    out[0] = res[0], out[1] = res[1], out[2] = res[2];
    return true;
}

void runSafe() {
    if (g_safeReqs.empty()) return;
    for (const vjfx::SafeReq& q : g_safeReqs) {
        float o[3] = {};
        bool ok = safeCoord(q, o);
        float dx = o[0] - q.x, dy = o[1] - q.y;
        log("pavement %d near %.1f %.1f %.1f: %s %.1f %.1f %.1f (%.1f m)", q.id, q.x, q.y, q.z, ok ? "found" : "none",
            o[0], o[1], o[2], ok ? std::sqrt(dx * dx + dy * dy) : 0.f);
        g_safeAnswers.push_back(vjfx::formatSafe(q.id, ok, o[0], o[1], o[2]));
    }
    g_safeReqs.clear();
    while (g_safeAnswers.size() > 6) g_safeAnswers.erase(g_safeAnswers.begin());
    std::string text;
    for (const std::string& a : g_safeAnswers) text += a;
    writeText(g_dir + L"safe.txt", text);
}

// Fuel while on duty: once a second, the tank is read and only factor of what the game burnt since is kept.
bool readPetrol(Ent v, float* cap, float* lvl) {
    alignas(16) float c[4] = {}, l[4] = {};
    nativeInit(kReadPetrol);
    nativePush64(v.a);
    nativePush64(v.b);
    nativePush64(reinterpret_cast<uint64_t>(&c[0]));
    nativePush64(reinterpret_cast<uint64_t>(&l[0]));
    nativeCall();
    *cap = c[0], *lvl = l[0];
    return c[0] > 0.f && l[0] >= 0.f && l[0] <= c[0] * 1.01f;
}

void setPetrol(Ent v, float fraction) {
    uint32_t bits;
    std::memcpy(&bits, &fraction, 4);
    nativeInit(kSetPetrol);
    nativePush64(v.a);
    nativePush64(v.b);
    nativePush64(bits);
    nativeCall();
}

void tickFuel(uint64_t now) {
    Fuel& f = g_fuel;
    if (!f.on || now < f.next) return;
    f.next = now + 1000;
    Ent v;
    v.a = f.a, v.b = f.b;
    if (now > f.until || !exists(v)) {
        f.on = f.have = false;
        log("fuel: back to normal");
        return;
    }
    float cap = 0, lvl = 0;
    if (!readPetrol(v, &cap, &lvl)) return;
    if (!f.have) {
        f.have = true, f.last = lvl;
        log("fuel: x%.2f while on duty (tank %.1f / %.1f)", f.factor, lvl, cap);
        return;
    }
    float keep = vjfx::fuelKeep(f.last, lvl, f.factor);
    if (keep > lvl + 0.0005f) setPetrol(v, keep / cap);
    f.last = keep;
}

// PLAY_PED_AMBIENT_SPEECH_NATIVE with the request as the game's scripts fill it (VISE, ambient-speech-1.0.2.1.md,
// section 2): context at +0x10, variation -1 and params 0xA7D938A5 at +0x18, 4 and 2 at +0x24/+0x28, the flags cell
// at +0x40, nobody spoken to.
bool requestSpeech(Ent ped, uint32_t context) {
    alignas(16) uint64_t req[32] = {};
    req[2] = context;
    req[3] = 0xA7D938A5FFFFFFFFull;
    req[4] = 0x0000000400000000ull;
    req[5] = 2;
    req[8] = 0x0001010100000002ull;
    nativeInit(kPlaySpeech);
    nativePush64(ped.a);
    nativePush64(ped.b);
    nativePush64(reinterpret_cast<uint64_t>(&req[0]));
    const uint64_t* r = nativeCall();
    return r && (r[0] & 0xFF) != 0;
}

uint32_t playingContext(Ent ped) {
    nativeInit(kPlayingContext);
    nativePush64(ped.a);
    nativePush64(ped.b);
    const uint64_t* r = nativeCall();
    return r ? uint32_t(r[0]) : 0;
}

struct Speech {
    Ent ped;
    std::vector<std::string> contexts;
    size_t next = 0;
    uint64_t checkAt = 0;
    std::string mood;
    bool active = false;
    uint64_t started = 0;
};
Speech g_speech;
std::vector<Ent> g_deletes;  // run from the frame loop when in game
std::map<std::string, std::string> g_spoke;  // mood -> context that played (tried first next time)

void startSpeech(int seat, const std::string& mood, uint64_t now) {
    if (g_speech.active && now - g_speech.started < 6000) { log("speech: %s skipped, another line is on", mood.c_str()); return; }
    Ent v = playerVehicle();
    if (!v.valid()) { log("speech: %s skipped, the player is in no vehicle", mood.c_str()); return; }
    Ent ped = pedInSeat(v, seat);
    if (!exists(ped)) { log("speech: %s skipped, nobody in seat %d", mood.c_str(), seat); return; }
    // "ctx:NAME": one context by name (the passenger chat test tries the game's line names one by one)
    std::vector<std::string> list = mood.rfind("ctx:", 0) == 0 ? std::vector<std::string>{mood.substr(4)} : vjfx::moodContexts(mood);
    if (list.empty()) return;
    auto known = g_spoke.find(mood);
    if (known != g_spoke.end()) {  // the one that played before, first; the rest after, shifted for variety
        std::vector<std::string> l = {known->second};
        for (auto& c : list) if (c != known->second) l.push_back(c);
        list = l;
    }
    g_speech = {ped, list, 0, now, mood, true, now};
}

void tickSpeech(uint64_t now) {
    Speech& s = g_speech;
    if (!s.active || now < s.checkAt) return;
    if (s.next > 0 && playingContext(s.ped) != 0) {  // the last request is being said
        g_spoke[s.mood] = s.contexts[s.next - 1];
        s.active = false;
        return;
    }
    if (s.next >= s.contexts.size() || s.next >= 4) {
        if (s.next > 0) log("speech: no line played for %s (%zu tried)", s.mood.c_str(), s.next);
        s.active = false;
        return;
    }
    if (!exists(s.ped)) { s.active = false; return; }
    const std::string& name = s.contexts[s.next++];
    bool ok = requestSpeech(s.ped, vjfx::contextHash(name));
    if (g_spoke.find(s.mood) == g_spoke.end()) log("speech: %s -> %s", name.c_str(), ok ? "accepted" : "refused");
    s.checkAt = now + 400;
}

// ---- horn ---------------------------------------------------------------------------------------------------------

void onKey(DWORD key, WORD, BYTE, BOOL, BOOL, BOOL, BOOL isUpNow) {
    if (int(key) == g_hornVk) g_keyDown = !isUpNow;
    if (key == VK_UP) g_keyY = !isUpNow;     // as the game takes a call: up answers, down declines
    if (key == VK_DOWN) g_keyNo = !isUpNow;
}

void play(const std::string& name);

void phoneAnswer(const char* what, uint64_t now) {
    g_answerSeq = g_phone.seq, g_answer = what;
    g_phoneStart = 0;
    g_inputDirty = true;
    log("phone: call %llu %s", (unsigned long long)g_phone.seq, what);
    (void)now;
}

void tickPhone(uint64_t now) {
    if (!g_phoneStart) return;
    if (now - g_phoneStart > g_phone.ms) return phoneAnswer("missed", now);
    VhPad pad;
    const bool padOk = getPadState(&pad);
    if (g_keyY || (padOk && (pad.buttons & 0x0001))) {   // XINPUT_GAMEPAD_DPAD_UP
        play("pickup");
        return phoneAnswer("answer", now);
    }
    if (g_keyNo || (padOk && (pad.buttons & 0x0002))) return phoneAnswer("decline", now);   // DPAD_DOWN
    if (now >= g_nextRing) g_nextRing = now + 2600, play("ring3");   // the fire station bell (picked by ear)
}

void tickHorn(uint64_t now) {
    if (now >= g_nextSaveCheck) {  // the horn key and pad setting, from ViceJobs' save.txt when it changes
        g_nextSaveCheck = now + 2000;
        FILETIME t;
        if (fileTime(g_dir + L"save.txt", &t) && CompareFileTime(&t, &g_saveTime) != 0) {
            g_saveTime = t;
            std::string text;
            if (readText(g_dir + L"save.txt", &text)) {
                vjfx::hornFromSave(text, &g_hornKey, &g_padHorn);
                g_hornVk = vjfx::hornVk(g_hornKey);
                g_inputDirty = true;
            }
        }
    }
    VhPad pad;
    g_padDown = g_padHorn && getPadState(&pad) && (pad.buttons & 0x0040);  // XINPUT_GAMEPAD_LEFT_THUMB (L3)
    const bool down = g_keyDown || g_padDown;
    if (down != g_hornDown) {
        g_hornDown = down;
        g_hornSince = now;
        g_inputDirty = true;
    }
    if (g_inputDirty) {
        g_inputDirty = false;
        writeText(g_dir + L"input.txt", vjfx::formatInput(g_hornDown, g_hornSince, g_hornKey, g_padHorn, g_answerSeq, g_answer));
    }
}

// ---- commands -----------------------------------------------------------------------------------------------------

// winmm is loaded when the first sound plays, not imported: if the layer refused it, the plugin (and the payouts)
// would not load at all. Without it there is no sound, and the rest works.
using PlaySoundFn = BOOL(WINAPI*)(LPCSTR, HMODULE, DWORD);
PlaySoundFn playSoundFn() {
    static PlaySoundFn fn = nullptr;
    static bool tried = false;
    if (!tried) {
        tried = true;
        HMODULE m = LoadLibraryW(L"winmm.dll");
        fn = m ? reinterpret_cast<PlaySoundFn>(reinterpret_cast<void*>(GetProcAddress(m, "PlaySoundA"))) : nullptr;
        if (!fn) log("sounds: winmm.dll not available (%lu)", GetLastError());
    }
    return fn;
}

void play(const std::string& name) {
    PlaySoundFn fn = playSoundFn();
    if (!fn) return;
    auto it = g_sounds.find(name);
    if (it == g_sounds.end()) {
        std::vector<uint8_t> w = vjfx::makeSound(name);
        if (w.empty()) return;
        it = g_sounds.emplace(name, std::move(w)).first;
    }
    fn(reinterpret_cast<LPCSTR>(it->second.data()), nullptr, 0x0004 | 0x0001 | 0x0002);  // SND_MEMORY|SND_ASYNC|SND_NODEFAULT
}

void run(const vjfx::Cmd& c, uint64_t now) {
    if (c.verb == "banner") {
        vjfx::Banner b;
        if (!vjfx::parseBanner(c.args, &b)) return;
        Shown& s = b.style == "radio" ? g_radio : b.style == "status" ? g_status : g_main;
        // The same banner again while it is still up (a standing notice, re-sent every second):
        // keep it on screen without replaying the fade-in.
        if (s.start && now - s.start + 300 < s.b.ms && s.b.style == b.style && s.b.title == b.title &&
            s.b.lines == b.lines) {
            s.b.ms = uint32_t(now - s.start) + b.ms;
            return;
        }
        s.b = b;
        s.start = now;
        if (b.style == "done") g_flashStart = now, g_flashColor = 0xFFD24A00;
        if (b.style == "fail") g_flashStart = now, g_flashColor = 0xE0303000;
    } else if (c.verb == "phone") {
        vjfx::Phone ph;
        if (!vjfx::parsePhone(c.args, &ph)) return;
        if (ph.off) { if (ph.seq == g_phone.seq) g_phoneStart = 0; return; }
        g_phone = ph, g_phoneStart = now, g_nextRing = now;
        g_keyY = g_keyNo = false;
    } else if (c.verb == "sound") {
        play(c.args);
    } else if (c.verb == "delete") {  // "<a hex> <b hex>": a ped ViceJobs no longer needs, far from the player
        Ent e;
        if (std::sscanf(c.args.c_str(), "%llx %llx", reinterpret_cast<unsigned long long*>(&e.a),
                        reinterpret_cast<unsigned long long*>(&e.b)) == 2)
            g_deletes.push_back(e);
    } else if (c.verb == "fuel") {
        vjfx::FuelReq q;
        if (!vjfx::parseFuel(c.args, &q)) return;
        if (!g_fuel.on || g_fuel.a != q.a || g_fuel.b != q.b) g_fuel = Fuel(), g_fuel.a = q.a, g_fuel.b = q.b;
        g_fuel.on = true, g_fuel.factor = q.factor, g_fuel.until = now + 6000;
    } else if (c.verb == "trailer") {   // "trailer <id>": the trailer hooked to the player's vehicle -> trailer.txt
        writeText(g_dir + L"trailer.txt", trailerReport(std::strtoull(c.args.c_str(), nullptr, 10)));
    } else if (c.verb == "safe") {
        vjfx::SafeReq q;
        if (vjfx::parseSafe(c.args, &q) && g_safeReqs.size() < 8) g_safeReqs.push_back(q);
    } else if (c.verb == "speak") {
        size_t sp = c.args.find(' ');
        if (sp == std::string::npos) return;
        startSpeech(std::atoi(c.args.substr(0, sp).c_str()), c.args.substr(sp + 1), now);
    }
}

void poll(uint64_t now) {
    if (now < g_nextPoll) return;
    g_nextPoll = now + 100;
    FILETIME t;
    if (!fileTime(g_dir + L"fx.txt", &t) || CompareFileTime(&t, &g_fxTime) == 0) return;
    g_fxTime = t;
    std::string text;
    if (!readText(g_dir + L"fx.txt", &text)) return;
    // Numbers lower than the newest seen: ViceJobs started over (a Lua reload with an older fx.txt). Only its
    // newest command is taken, not the whole file again.
    const uint64_t top = vjfx::maxSeq(text);
    if (top && top < g_lastSeq) {
        log("fx: numbers started over (%llu < %llu)", (unsigned long long)top, (unsigned long long)g_lastSeq);
        g_lastSeq = top - 1;
    }
    for (const vjfx::Cmd& c : vjfx::parseCommands(text, g_lastSeq)) {
        g_lastSeq = c.seq;
        run(c, now);
    }
}

// ---- drawing ------------------------------------------------------------------------------------------------------

uint32_t withAlpha(uint32_t rgb0, float a) {
    a = a < 0 ? 0 : a > 1 ? 1 : a;
    return (rgb0 & 0xFFFFFF00u) | uint32_t(a * 255.f + 0.5f);
}

// 0..1: fades in over 250 ms and out over the last 400 ms.
float fade(const Shown& s, uint64_t now) {
    if (!s.start || s.b.ms == 0) return 0;
    uint64_t t = now - s.start;
    if (t >= s.b.ms) return 0;
    float in = float(t) / 250.f, out = float(s.b.ms - t) / 400.f;
    float a = in < out ? in : out;
    return a > 1 ? 1 : a;
}

uint32_t titleColor(const std::string& style) {
    if (style == "done") return 0xFFD24AFF;
    if (style == "fail") return 0xFF5A4AFF;
    if (style == "radio") return 0x7FD8FFFF;
    if (style == "status") return 0xFFB347FF;
    return 0x5EE0C8FF;
}

// "Job done", as a finished mission looks: a dark band across the whole screen, a big gold title sliding in, the pay
// in green under it, gold lines above and below.
void drawDone(const Shown& s, uint64_t now) {
    float a = fade(s, now);
    if (a <= 0) return;
    const float t = float(now - s.start) / 1000.f;
    const float slide = t < 0.35f ? (1.f - t / 0.35f) * 0.064f : 0.f;
    const float y = 0.20f, h = 0.176f;  // 80% of the first size, higher on screen
    drawRect(0, y, 1, h, withAlpha(0x000000FF, 0.62f * a));
    drawRect(0, y, 1, 0.003f, withAlpha(0xFFD24AFF, a));
    drawRect(0, y + h - 0.003f, 1, 0.003f, withAlpha(0xFFD24AFF, a));
    drawText(s.b.title.c_str(), 0.5f + slide, y + 0.02f, 0.060f, withAlpha(0xFFD24AFF, a), 1);
    float ly = y + 0.092f;
    for (size_t i = 0; i < s.b.lines.size(); ++i) {
        float size = i == 0 ? 0.040f : 0.021f;
        drawText(s.b.lines[i].c_str(), 0.5f - slide, ly, size, withAlpha(i == 0 ? 0x6CF08AFF : 0xF2F2F2FF, a), 1);
        ly += size * 1.25f;
    }
}

void drawBanner(const Shown& s, float y, float titleSize, uint64_t now) {
    if (s.b.style == "done") return drawDone(s, now);
    float a = fade(s, now);
    if (a <= 0) return;
    const bool done = false;
    const float lineSize = done ? 0.040f : 0.026f;
    const float h = titleSize * 1.35f + lineSize * 1.3f * float(s.b.lines.size()) + 0.02f;
    drawRect(0.27f, y, 0.46f, h, withAlpha(0x0A0E14FF, 0.72f * a));
    drawRect(0.27f, y, 0.46f, 0.004f, withAlpha(titleColor(s.b.style), a));
    drawText(s.b.title.c_str(), 0.5f, y + 0.01f, titleSize, withAlpha(titleColor(s.b.style), a), 1);
    float ly = y + 0.01f + titleSize * 1.3f;
    for (size_t i = 0; i < s.b.lines.size(); ++i) {
        uint32_t c = done && i == 0 ? 0x6CF08AFF : 0xF2F2F2FF;
        drawText(s.b.lines[i].c_str(), 0.5f, ly, lineSize, withAlpha(c, a), 1);
        ly += lineSize * 1.3f;
    }
}

void drawRadio(const Shown& s, uint64_t now) {
    float a = fade(s, now);
    if (a <= 0) return;
    const float y = 0.09f, h = 0.05f + 0.027f * float(s.b.lines.size());
    drawRect(0.30f, y, 0.40f, h, withAlpha(0x061018FF, 0.78f * a));
    drawRect(0.30f, y, 0.005f, h, withAlpha(0x7FD8FFFF, a));
    bool blink = ((now - s.start) / 400) % 2 == 0;
    drawRect(0.315f, y + 0.017f, 0.008f, 0.014f, withAlpha(blink ? 0xFF4040FF : 0x602020FF, a));
    drawText(s.b.title.c_str(), 0.33f, y + 0.01f, 0.030f, withAlpha(0x7FD8FFFF, a), 0);
    float ly = y + 0.048f;
    for (const std::string& l : s.b.lines) {
        drawText(l.c_str(), 0.33f, ly, 0.024f, withAlpha(0xF2F2F2FF, a), 0);
        ly += 0.027f;
    }
}

void drawStatus(const Shown& s, uint64_t now) {
    float a = fade(s, now);
    if (a <= 0) return;
    const float y = 0.80f;
    drawRect(0.36f, y, 0.28f, 0.046f, withAlpha(0x0A0E14FF, 0.7f * a));
    std::string text = s.b.title;
    for (const std::string& l : s.b.lines) text += "  " + l;
    drawText(text.c_str(), 0.5f, y + 0.01f, 0.026f, withAlpha(titleColor("status"), a), 1);
}

// A rectangle with rounded corners, from stacked strips (the overlay draws rectangles only).
void drawRound(float x, float y, float w, float h, float r, uint32_t c) {
    const int steps = 5;
    const float sh = r / steps;
    drawRect(x, y + r, w, h - 2 * r, c);
    for (int i = 0; i < steps; ++i) {
        const float k = (float(i) + 0.5f) / steps;   // 0 next to the straight part, 1 at the edge
        const float inset = r * (1.f - std::sqrt(1.f - k * k));
        drawRect(x + inset, y + r - (i + 1) * sh, w - 2 * inset, sh, c);   // top
        drawRect(x + inset, y + h - r + i * sh, w - 2 * inset, sh, c);     // bottom
    }
}

// An upward arrow, as the game's key icon: a tall, narrow head and a thin shaft. Widths are corrected for the
// screen's shape (16:9), so it is not squashed.
void drawUpArrow(float cx, float y, float size, uint32_t c) {
    const float ax = 9.f / 16.f;              // x units per y unit on a 16:9 screen
    const int rows = 10;
    const float head = size * 0.55f, rowH = head / rows;
    for (int i = 0; i < rows; ++i) {
        const float w = size * 0.85f * ax * float(i + 1) / rows;
        drawRect(cx - w / 2, y + i * rowH, w, rowH * 1.05f, c);
    }
    const float sw = size * 0.22f * ax;
    drawRect(cx - sw / 2, y + head - rowH * 0.2f, sw, size * 0.45f, c);
}

// An incoming call as the game shows one (seen in game): a see-through dark card with round corners low on the
// right, the caller's picture with a small green handset badge, the name and "Incoming Call..", and the key hint
// (an arrow) in a small round box left of the card.
void drawPhone(uint64_t now) {
    if (!g_phoneStart) return;
    const float t = float(now - g_phoneStart);
    const float a = t < 200 ? t / 200.f : 1.f;
    const float w = 0.17f, h = 0.066f, x = 0.955f - w, y = 0.80f + (t < 200 ? (1.f - a) * 0.03f : 0.f);
    drawRound(x, y, w, h, 0.014f, withAlpha(0x2E2E2EFF, 0.55f * a));
    const float px = x + 0.009f, py = y + 0.010f, ps = 0.046f, pw = ps * 0.56f;
    drawRound(px - 0.002f, py - 0.003f, pw + 0.004f, ps + 0.006f, 0.010f, withAlpha(0xF2F2F2FF, a));
    drawRound(px, py, pw, ps, 0.009f, withAlpha(0xC62828FF, a));
    drawText("FD", px + pw / 2, py + 0.011f, 0.021f, withAlpha(0xFFFFFFFF, a), 1);
    const bool pulse = (now / 500) % 2 == 0;
    const float gx = px + pw - 0.009f, gy = py + ps - 0.017f;
    drawRound(gx, gy, 0.013f, 0.022f, 0.005f, withAlpha(pulse ? 0x2ECC71FF : 0x22B060FF, a));
    drawRect(gx + 0.003f, gy + 0.012f, 0.007f, 0.003f, withAlpha(0xFFFFFFFF, a));
    drawRect(gx + 0.002f, gy + 0.007f, 0.002f, 0.007f, withAlpha(0xFFFFFFFF, a));
    drawRect(gx + 0.009f, gy + 0.007f, 0.002f, 0.007f, withAlpha(0xFFFFFFFF, a));
    drawText(g_phone.caller.c_str(), x + 0.045f, y + 0.010f, 0.021f, withAlpha(0xFFFFFFFF, a), 0);
    drawText("Incoming Call..", x + 0.045f, y + 0.036f, 0.019f, withAlpha(0xE6E6E6FF, a), 0);
    drawRound(x - 0.027f, y + 0.019f, 0.021f, 0.030f, 0.007f, withAlpha(0x2E2E2EFF, 0.55f * a));
    drawUpArrow(x - 0.0165f, y + 0.024f, 0.022f, withAlpha(0xFFFFFFFF, a));
}

void draw(uint64_t now) {
    if (g_flashStart && now - g_flashStart < 1200) {  // a soft full-screen flash
        float t = float(now - g_flashStart) / 1200.f;
        float a = (1.f - t) * 0.40f;
        drawRect(0, 0, 1, 1, withAlpha(g_flashColor | 0xFF, a));
    }
    drawRadio(g_radio, now);
    drawBanner(g_main, 0.24f, g_main.b.style == "done" ? 0.058f : 0.044f, now);
    drawStatus(g_status, now);
    drawPhone(now);
}

}  // namespace

// lang.txt for ViceJobs: VODKA's language (launcher-config.json in %APPDATA%\\app.skuza.vodka) and Windows'.
void writeLanguage() {
    std::string launcher, json;
    wchar_t appdata[MAX_PATH] = {};
    DWORD n = GetEnvironmentVariableW(L"APPDATA", appdata, MAX_PATH);
    if (n > 0 && n < MAX_PATH && readText(std::wstring(appdata) + L"\\app.skuza.vodka\\launcher-config.json", &json))
        launcher = vjfx::launcherLanguage(json);
    wchar_t loc[LOCALE_NAME_MAX_LENGTH] = {};
    char win[LOCALE_NAME_MAX_LENGTH] = {};
    if (GetUserDefaultLocaleName(loc, LOCALE_NAME_MAX_LENGTH) > 0)
        WideCharToMultiByte(CP_UTF8, 0, loc, -1, win, sizeof win, nullptr, nullptr);
    writeText(g_dir + L"lang.txt", "launcher=" + launcher + "\nwindows=" + win + "\n");
    log("language: VODKA \"%s\", Windows \"%s\"", launcher.c_str(), win);
}

void fxStart(const std::wstring& dir) {
    g_dir = dir;
    std::string text;
    if (readText(g_dir + L"fx.txt", &text)) g_lastSeq = vjfx::maxSeq(text);  // old commands are not replayed
    fileTime(g_dir + L"fx.txt", &g_fxTime);
    keyboardHandlerRegister(onKey);
    writeLanguage();
}

void fxStop() { keyboardHandlerUnregister(onKey); }

void fxFrame(uint64_t now, bool inGame) {
    poll(now);
    if (inGame) {
        tickSpeech(now);
        for (const Ent& e : g_deletes) deleteEntity(e);
        g_deletes.clear();
        runSafe();
        tickFuel(now);
    }
    tickHorn(now);
    tickPhone(now);
    draw(now);
}
