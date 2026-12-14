// Runs ViceJobs through ViceHook's real Lua host (menu/luahost.cpp) with a small stand-in world: load, pages,
// hotkeys, a full ambulance job (horn, GPS waypoint, drive, patient boards, hospital, pay), the payout handed to
// ViceJobsBank.asi through the bank_*.txt files, save and reload, a civil Stanier G2 (no job) and a yellow taxi (a
// job). Argument cells are decoded and results encoded exactly as the game's natives take them.
#include <windows.h>

#include <cmath>
#include <cstdio>
#include <map>
#include <string>
#include <vector>

#include "lauxlib.h"
#include "lua.h"
#include "luahost.h"
#include "luanatives.h"

namespace {

int g_fail, g_pass;
void check(const char* what, bool ok, const std::string& detail = "") {
    printf("%s %s%s%s\n", ok ? "pass" : "FAIL", what, ok || detail.empty() ? "" : ": ", ok ? "" : detail.c_str());
    (ok ? g_pass : g_fail)++;
}

struct Ent { int kind; float x, y, z, heading; uint64_t model; bool alive = true; std::vector<uint32_t> parts; };  // kind 0 ped, 1 vehicle
struct Pending { uint64_t at; uint64_t ped, veh; int seat; bool enter; };

const uint64_t AMB = 0x3B0670BEA7102573ull, SEDAN = 0x1111222233334444ull, STANIER = 0xBF0A70C52349C98Full;

struct World : lh::Game {
    std::map<uint64_t, const LuaNative*> byId;
    std::map<uint64_t, Ent> ents;
    std::map<uint64_t, std::map<int, uint64_t>> seats;  // vehicle -> seat -> ped
    std::vector<Pending> pending;
    std::map<int, bool> blips;
    std::vector<std::string> notes, logs;
    std::map<std::string, int> calls;
    uint64_t next = 10, player = 1, playerVeh = 0, now = 5000000;
    int nextBlip = 500;
    float speed = 0;
    bool wpOn = false;
    float wpX = 0, wpY = 0, wpZ = 0;
    int wpFlag = -1;

    World() {
        for (auto& n : kLuaNatives) byId[n.id] = &n;
        ents[player] = {0, -1300, 300, 5, 0, 1};
    }
    uint64_t add(int kind, float x, float y, float z, uint64_t model) { ents[++next] = {kind, x, y, z, 0, model}; return next; }

    bool native(uint64_t id, const uint64_t* c, int n, uint64_t* r, std::string* why) override {
        auto it = byId.find(id);
        if (it == byId.end()) return *why = "unknown id", false;
        std::string name = it->second->name;
        calls[name]++;
        const char* sig = it->second->sig;
        // decode
        struct Arg { uint64_t e = 0; float x = 0, y = 0, z = 0, f = 0; int64_t i = 0; };
        std::vector<Arg> a;
        int k = 0;
        for (const char* s = sig + 1; *s; ++s) {
            Arg v;
            switch (*s) {
            case 'E': v.e = c[k] ? c[k] : 0; if (c[k + 1] != 0xE) v.e = 0; k += 2; break;
            case 'V': { float f[4]; memcpy(f, c + k, 16); v.x = f[0], v.y = f[1], v.z = f[2]; k += 2; break; }
            case 'f': memcpy(&v.f, c + k, 4); k++; break;
            case 'i': case 'b': { int32_t x; memcpy(&x, c + k, 4); v.i = x; k++; break; }
            case 'h': { uint32_t x; memcpy(&x, c + k, 4); v.i = x; k++; break; }
            default: v.i = static_cast<int64_t>(c[k]); k++;
            }
            a.push_back(v);
        }
        if (k != n) return *why = "cell count", false;
        auto ent = [&](uint64_t e) { r[0] = e, r[1] = e ? 0xE : 0; };
        auto vec = [&](float x, float y, float z) { float f[4] = {x, y, z, 0}; memcpy(r, f, 16); };
        auto i32 = [&](int32_t x) { memcpy(r, &x, 4); };
        auto f32 = [&](float x) { memcpy(r, &x, 4); };
        if (name == "PLAYER::PLAYER_PED_ID") ent(player);
        else if (name == "PED::GET_VEHICLE_PED_IS_USING") ent(a[0].e == player ? playerVeh : 0);
        else if (name == "VEHICLE::GET_PED_IN_VEHICLE_SEAT") {
            if (a[1].i == -1) ent(a[0].e && a[0].e == playerVeh ? player : 0);
            else ent(seats[a[0].e].count(static_cast<int>(a[1].i)) ? seats[a[0].e][static_cast<int>(a[1].i)] : 0);
        } else if (name == "VEHICLE::IS_VEHICLE_SEAT_FREE") i32(a[1].i >= 0 && a[1].i <= 3 && !seats[a[0].e].count(static_cast<int>(a[1].i)));
        else if (name == "ENTITY::GET_ENTITY_COORDS") { auto& e = ents[a[0].e]; vec(e.x, e.y, e.z); }
        else if (name == "ENTITY::GET_ENTITY_MODEL") r[0] = ents[a[0].e].model;
        else if (name == "ENTITY::GET_ENTITY_HEADING") f32(ents[a[0].e].heading);
        else if (name == "ENTITY::GET_ENTITY_SPEED") f32(a[0].e == playerVeh ? speed : 0);
        else if (name == "ENTITY::DOES_ENTITY_EXIST") i32(ents.count(a[0].e) != 0);
        else if (name == "ENTITY::IS_ENTITY_DEAD") i32(0);
        else if (name == "ENTITY::GET_ENTITY_HEALTH" || name == "ENTITY::GET_ENTITY_MAX_HEALTH") i32(1000);
        else if (name == "VEHICLE::GET_VEHICLE_BODY_HEALTH" || name == "VEHICLE::GET_VEHICLE_ENGINE_HEALTH") f32(1000);
        else if (name == "VEHICLE::IS_VEHICLE_ON_ALL_WHEELS") i32(1);
        else if (name == "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS") {
            auto& e = ents[a[0].e];
            float h = e.heading;
            vec(e.x + a[1].x * cosf(h) - a[1].y * sinf(h), e.y + a[1].x * sinf(h) + a[1].y * cosf(h), e.z + a[1].z);
        } else if (name == "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS") {
            auto& e = ents[a[0].e];
            float h = e.heading, dx = a[1].x - e.x, dy = a[1].y - e.y;
            vec(dx * cosf(h) + dy * sinf(h), -dx * sinf(h) + dy * cosf(h), a[1].z - e.z);
        } else if (name == "ENTITY::SET_ENTITY_COORDS") {   // a ped placed somewhere leaves its seat
            auto& e = ents[a[0].e];
            e.x = a[1].x, e.y = a[1].y, e.z = a[1].z;
            for (auto& v : seats) for (auto it = v.second.begin(); it != v.second.end();) it = it->second == a[0].e ? v.second.erase(it) : std::next(it);
        } else if (name == "TASK::TASK_GO_TO_COORD_ANY_MEANS") {   // walking: there at once
            auto& e = ents[a[0].e];
            e.x = a[1].x, e.y = a[1].y, e.z = a[1].z;
        }
        else if (name == "TASK::TASK_ENTER_VEHICLE") pending.push_back({now + 2000, a[0].e, a[1].e, static_cast<int>(a[3].i), true});
        else if (name == "TASK::TASK_LEAVE_ANY_VEHICLE") pending.push_back({now + 1000, a[0].e, 0, 0, false});
        else if (name == "PED::SET_PED_INTO_VEHICLE") seats[a[1].e][static_cast<int>(a[2].i)] = a[0].e;
        else if (name == "MAP::BLIP_ADD_FOR_COORDS") { blips[++nextBlip] = true; i32(nextBlip); }
        else if (name == "HUD::DOES_BLIP_EXIST") i32(blips.count(static_cast<int>(a[0].i)) != 0);
        else if (name == "HUD::SET_BLIP_COORDS" || name == "HUD::SET_BLIP_SCALE") i32(1);
        else if (name == "TASK::_0x43D5F41AED047FF0") wpOn = true, wpX = a[0].f, wpY = a[1].f, wpZ = a[2].f, wpFlag = static_cast<int>(a[3].i);
        else if (name == "HUD::IS_WAYPOINT_ACTIVE") i32(wpOn);
        else if (name == "MAP::_GET_WAYPOINT_COORDS") vec(wpOn ? wpX : 0, wpOn ? wpY : 0, wpOn ? wpZ : 0);
        else if (name == "HUD::SET_WAYPOINT_OFF") wpOn = false;
        return true;
    }
    void step() {
        for (size_t i = 0; i < pending.size();) {
            if (now >= pending[i].at) {
                auto p = pending[i];
                if (p.enter) seats[p.veh][p.seat] = p.ped;
                else for (auto& v : seats) for (auto it = v.second.begin(); it != v.second.end();) it = it->second == p.ped ? v.second.erase(it) : std::next(it);
                pending.erase(pending.begin() + static_cast<long>(i));
            } else ++i;
        }
    }
    void notify(const std::string& t) override { notes.push_back(t); }
    void log(const std::string& t) override { logs.push_back(t); }
    bool spawn(lh::ModelKind kind, uint64_t model, Vector3 at, float heading, Entity* out) override {
        uint64_t e = add(kind == lh::PED ? 0 : 1, at.x, at.y, at.z, model);
        ents[e].heading = heading;
        out->a = e, out->b = 0xE;
        return true;
    }
    bool modelInfo(uint64_t key, std::string* name, lh::ModelKind* kind) override {
        if (key == AMB) return *name = "ambulance", *kind = lh::VEHICLE, true;
        if (key == SEDAN) return *name = "sentinel", *kind = lh::VEHICLE, true;
        if (key == STANIER) return *name = "stanierg2", *kind = lh::VEHICLE, true;
        return false;
    }
    bool findModel(const std::string&, uint64_t*, lh::ModelKind*) override { return false; }
    std::vector<uint32_t> parts(Entity v, bool* full) override {
        *full = ents.count(v.a) != 0;
        return *full ? ents[v.a].parts : std::vector<uint32_t>{};
    }
    bool addPart(Entity, uint32_t) override { return false; }
    bool removePart(Entity, uint32_t) override { return false; }
    // ViceHook 0.9.1 added these to the host's Game; under 0.9.0 they are just unused methods.
    bool changeModel(uint64_t) { return false; }
    bool backToOwn() { return false; }
    uint64_t session() override { return 7; }
    uint64_t ticks() override { return now; }
    uint32_t version() override { return 0x000900; }
};

// Runs Lua CODE in the mod's state; its result as text.
std::string eval(lh::Mod& m, const std::string& code) {
    if (luaL_loadstring(m.L, code.c_str()) != LUA_OK || lua_pcall(m.L, 0, 1, 0) != LUA_OK) {
        std::string e = lua_tostring(m.L, -1);
        lua_pop(m.L, 1);
        return "ERROR " + e;
    }
    const char* s = luaL_tolstring(m.L, -1, nullptr);
    std::string out = s ? s : "";
    lua_pop(m.L, 2);
    return out;
}

void run(World& w, lh::Host& h, int ms) {
    for (int t = 0; t < ms; t += 16) { w.now += 16; w.step(); h.frame(); }
}

bool noted(World& w, const char* s) {
    for (auto& n : w.notes) if (n.find(s) != std::string::npos) return true;
    return false;
}

std::string readFile(const std::string& path) {
    FILE* f = fopen(path.c_str(), "rb");
    std::string s;
    if (f) { char b[4096]; size_t n; while ((n = fread(b, 1, sizeof b, f)) > 0) s.append(b, n); fclose(f); }
    return s;
}
void writeFile(const std::string& path, const std::string& s) {
    FILE* f = fopen(path.c_str(), "wb");
    if (f) fwrite(s.data(), 1, s.size(), f), fclose(f);
}

void selectItem(lh::Host& h, size_t mod, const char* page, const char* label) {
    auto& m = *h.mods()[mod];
    for (size_t p = 0; p < m.pages.size(); ++p)
        if (m.pages[p].title == page)
            for (size_t i = 0; i < m.pages[p].items.size(); ++i)
                if (m.pages[p].items[i].label == label) return h.select(h.generation(), mod, p, i);
    check((std::string("menu item ") + page + " > " + label).c_str(), false, "not found");
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) { printf("usage: hostcheck <scripts dir>\n"); return 2; }
    std::wstring dir;
    for (const char* p = argv[1]; *p; ++p) dir += static_cast<wchar_t>(*p);
    setvbuf(stdout, nullptr, _IONBF, 0);
    World w;
    lh::Host h(w);
    int running = h.loadAll(dir);
    check("ViceJobs loads in the real host", running == 1, std::to_string(running) + " running; logs: " + (w.logs.empty() ? "" : w.logs.back()));
    if (running != 1) { printf("FAIL: %d passed, %d failed\n", g_pass, g_fail); return 1; }
    auto& m = *h.mods()[0];
    check("manifest name", m.name == "ViceJobs", m.name);
    check("six pages", m.pages.size() == 6, std::to_string(m.pages.size()));
    check("hotkey N", h.bound('N'));
    check("no cancel hotkey (a 3 s horn cancels)", !h.bound(VK_NEXT));
    check("welcome note", noted(w, "to start jobs"));
    check("places loaded", eval(m, "return #VICEJOBS.places") == "936", eval(m, "return #VICEJOBS.places"));

    // Ambulance job.
    uint64_t amb = w.add(1, -1300, 300, 5, AMB);
    w.playerVeh = amb;
    h.hotkey('N');
    run(w, h, 400);
    check("on duty after the horn", eval(m, "local d = VICEJOBS.duty() return d and d.kind") == "amb");
    run(w, h, 13000);
    check("ambulance job after the horn", eval(m, "local j = VICEJOBS.job() return j and j.kind .. ' ' .. j.phase") == "amb to_pickup",
          eval(m, "local j = VICEJOBS.job() return j and j.kind .. ' ' .. j.phase"));
    check("no extra blip by default", w.calls["MAP::BLIP_ADD_FOR_COORDS"] == 0);
    check("GPS waypoint at the scene", w.wpOn && w.wpFlag == 0 &&
          std::fabs(w.wpX - std::stof(eval(m, "return VICEJOBS.job().pickup.x"))) < 1 &&
          std::fabs(w.wpY - std::stof(eval(m, "return VICEJOBS.job().pickup.y"))) < 1,
          std::to_string(w.wpX) + " " + std::to_string(w.wpY));
    if (eval(m, "return VICEJOBS.job() ~= nil") != "true") {
        for (auto& n : w.notes) printf("  note: %s\n", n.c_str());
        printf("FAIL: %d passed, %d failed\n", g_pass, g_fail);
        return 1;
    }
    float px = std::stof(eval(m, "return VICEJOBS.job().pickup.x")), py = std::stof(eval(m, "return VICEJOBS.job().pickup.y"));
    w.ents[amb].x = px + 100, w.ents[amb].y = py;
    run(w, h, 400);
    bool hasPed = eval(m, "return VICEJOBS.job().ped ~= nil") == "true";
    float sx = px, sy = py;
    if (hasPed) {
        for (auto& e : w.ents) if (e.second.kind == 0 && e.first != w.player) sx = e.second.x, sy = e.second.y;
    }
    w.ents[amb].x = sx + 4, w.ents[amb].y = sy;
    run(w, h, 4500);
    check("patient on board", eval(m, "return VICEJOBS.job().phase") == "to_drop", eval(m, "return VICEJOBS.job().phase"));
    float dx = std::stof(eval(m, "return VICEJOBS.job().dest.x")), dy = std::stof(eval(m, "return VICEJOBS.job().dest.y"));
    check("GPS waypoint at the hospital", w.wpOn && std::fabs(w.wpX - dx) < 1 && std::fabs(w.wpY - dy) < 1);
    w.ents[amb].x = dx + 10, w.ents[amb].y = dy;
    run(w, h, 600);
    check("patient gets out at the hospital", eval(m, "return VICEJOBS.job() == nil or VICEJOBS.job().phase == 'dropoff'") == "true");
    run(w, h, 2500);
    std::string earned = eval(m, "return VICEJOBS.stats.earned");
    check("job paid (x2 for a patient at 100%)", eval(m, "return VICEJOBS.job() == nil") == "true" && std::stoi(earned) >= 160 &&
          std::stoi(earned) <= 500, earned);
    check("pay note", noted(w, "JOB COMPLETE"));
    check("waypoint cleared", !w.wpOn);

    // Payout: ViceJobs asks ViceJobsBank.asi through bank_requests.txt; the plugin's answer marks it paid.
    const std::string folder = std::string(argv[1]) + "/vicejobs/";
    std::string req = readFile(folder + "bank_requests.txt");
    std::string id;
    {
        size_t at = req.find('\n');
        std::string line = at == std::string::npos ? "" : req.substr(at + 1, req.find('\n', at + 1) - at - 1);
        id = line.substr(0, line.find(' '));
        check("transfer requested", line == id + " " + earned + " bank", line);
    }
    writeFile(folder + "bank_status.txt", "version=0.2.0\nticks=" + std::to_string(w.now) + "\nstate=ready\nwhy=\ncash=100\nbank=" +
              std::to_string(5000 + std::stoi(earned)) + "\ncredit=1\n");
    writeFile(folder + "bank_results.txt", "# ViceJobsBank 0.2.0\n" + id + " ok " + earned + " 5000 " +
              std::to_string(5000 + std::stoi(earned)) + " bank\n");
    run(w, h, 1200);
    check("transfer done", eval(m, "return VICEJOBS.bank.list[#VICEJOBS.bank.list].state") == "done" &&
          eval(m, "return VICEJOBS.stats.paid") == earned, eval(m, "return VICEJOBS.stats.paid"));
    check("bank note", noted(w, "[Bank] BuckMe: transfer"));
    check("nothing waits", readFile(folder + "bank_requests.txt").find(id) == std::string::npos);
    run(w, h, 3000);
    check("patient got out", w.seats[amb].empty());

    // Save on disk, reload keeps it.
    std::string save = readFile(folder + "save.txt");
    check("save.txt written", save.find("earned=" + earned) != std::string::npos && save.find("paid=" + earned) != std::string::npos,
          save.substr(0, 160));
    running = h.loadAll(dir);
    auto& m2 = *h.mods()[0];
    check("earnings after Reload Lua mods", running == 1 && eval(m2, "return VICEJOBS.stats.earned") == earned, eval(m2, "return VICEJOBS.stats.earned"));

    // Taxi: a civil Stanier G2 gets no job; the yellow taxi (with its TAXI parts) does.
    uint64_t civil = w.add(1, -1300, 300, 5, STANIER);
    w.ents[civil].parts = {0x0A0B0C0Du};
    w.playerVeh = civil;
    h.hotkey('N');
    run(w, h, 1000);
    check("civil Stanier: no job", eval(m2, "return VICEJOBS.job() == nil") == "true");
    check("civil Stanier: hint", noted(w, "civilian version"));
    uint64_t taxi = w.add(1, -1300, 300, 5, STANIER);
    w.ents[taxi].parts = {0x11111111u, 0x2E381AF0u, 0x2B262ED7u};
    w.playerVeh = taxi;
    run(w, h, 800);
    selectItem(h, 0, "ViceJobs", "Stop jobs (like holding the horn 3 s)");
    run(w, h, 2500);
    h.hotkey('N');
    run(w, h, 13000);
    check("taxi job", eval(m2, "local j = VICEJOBS.job() return j and j.kind") == "taxi", eval(m2, "local j = VICEJOBS.job() return j and j.kind"));
    selectItem(h, 0, "ViceJobs: diagnostics", "Vehicle: model and condition");
    check("vehicle report: taxi", noted(w, "Taxi: yes (TAXI parts: 2, parts list complete)"));
    selectItem(h, 0, "ViceJobs", "Stop jobs (like holding the horn 3 s)");
    run(w, h, 200);
    check("menu ends the job and the duty", eval(m2, "return VICEJOBS.job() == nil and VICEJOBS.duty() == nil") == "true");

    check("mod still on", m2.on, m2.error);
    for (auto& l : w.logs) if (l.find("error") != std::string::npos) printf("  log: %s\n", l.c_str());
    printf("%s: %d passed, %d failed\n", g_fail ? "FAIL" : "PASS", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
