// ViceJobs effects: the commands ViceJobs (Lua) writes to fx.txt for this plugin, the horn input it reads back from
// input.txt, and the sounds the plugin plays. Pure C++17 (no Windows, no game), so bank/tests/ipc_test.cpp runs it.
//
// fx.txt, written by ViceJobs: one command per line, "<seq> <verb> <args>", seq rising (ticks * 16 + n). The plugin
// runs each line with a seq above the last it ran once, in order. Verbs:
//   banner <ms> <style> <title>|<line>|<line>   centre-screen message; style info, radio, done, fail, status
//   sound <name>                                start, radio, done, fail, status
//   speak <seat> <mood>                         the ped in that seat of the player's vehicle says a line
//                                                (mood scared, angry, thanks, greet)
//   delete <a> <b>                              deletes a ped ViceJobs no longer needs (its two cells, hex)
// input.txt, written by the plugin: "horn=<0|1> since=<ticks> key=<name> pad=<0|1>" whenever the horn goes down or up.
#pragma once
#include <cctype>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <cstdio>
#include <string>
#include <vector>

namespace vjfx {

struct Cmd {
    uint64_t seq = 0;
    std::string verb, args;
};

inline std::vector<Cmd> parseCommands(const std::string& text, uint64_t after) {
    std::vector<Cmd> out;
    size_t pos = 0;
    while (pos < text.size()) {
        size_t end = text.find('\n', pos);
        if (end == std::string::npos) end = text.size();
        std::string line = text.substr(pos, end - pos);
        pos = end + 1;
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty() || line[0] == '#') continue;
        size_t a = line.find(' ');
        if (a == std::string::npos || a == 0 || a > 20) continue;
        uint64_t seq = 0;
        bool ok = true;
        for (size_t i = 0; i < a; ++i) {
            if (line[i] < '0' || line[i] > '9') { ok = false; break; }
            seq = seq * 10 + uint64_t(line[i] - '0');
        }
        if (!ok || seq <= after) continue;
        size_t b = line.find(' ', a + 1);
        Cmd c;
        c.seq = seq;
        c.verb = line.substr(a + 1, b == std::string::npos ? std::string::npos : b - a - 1);
        c.args = b == std::string::npos ? "" : line.substr(b + 1);
        if (c.verb.empty() || c.verb.size() > 12) continue;
        out.push_back(c);
    }
    for (size_t i = 1; i < out.size(); ++i)  // in seq order
        for (size_t j = i; j > 0 && out[j - 1].seq > out[j].seq; --j) std::swap(out[j - 1], out[j]);
    return out;
}

inline uint64_t maxSeq(const std::string& text) {
    uint64_t m = 0;
    for (const Cmd& c : parseCommands(text, 0)) m = c.seq > m ? c.seq : m;
    return m;
}

// "<ms> <style> <title>|<line>|<line>"
struct Banner {
    uint32_t ms = 0;
    std::string style, title;
    std::vector<std::string> lines;
};

inline bool parseBanner(const std::string& args, Banner* b) {
    size_t a = args.find(' ');
    if (a == std::string::npos) return false;
    size_t s = args.find(' ', a + 1);
    if (s == std::string::npos) return false;
    long ms = std::atol(args.substr(0, a).c_str());
    if (ms < 500 || ms > 60000) return false;
    b->ms = uint32_t(ms);
    b->style = args.substr(a + 1, s - a - 1);
    std::string rest = args.substr(s + 1);
    b->lines.clear();
    size_t p = 0;
    std::vector<std::string> parts;
    for (;;) {
        size_t q = rest.find('|', p);
        parts.push_back(rest.substr(p, q == std::string::npos ? std::string::npos : q - p));
        if (q == std::string::npos || parts.size() >= 4) break;
        p = q + 1;
    }
    b->title = parts[0];
    for (size_t i = 1; i < parts.size(); ++i)
        if (!parts[i].empty()) b->lines.push_back(parts[i]);
    return !b->title.empty();
}

// The horn key ViceJobs uses (save.txt "horn=") as a Windows virtual-key code.
inline int hornVk(const std::string& name) {
    if (name.size() == 1 && name[0] >= 'A' && name[0] <= 'Z') return name[0];
    if (name == "PAGEUP") return 0x21;
    if (name == "PAGEDOWN") return 0x22;
    return 'N';
}

// From save.txt: the horn key and whether the pad's L3 is a horn too.
inline void hornFromSave(const std::string& save, std::string* key, bool* pad) {
    *key = "N";
    *pad = true;
    size_t pos = 0;
    while (pos < save.size()) {
        size_t end = save.find('\n', pos);
        if (end == std::string::npos) end = save.size();
        std::string line = save.substr(pos, end - pos);
        pos = end + 1;
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.rfind("horn=", 0) == 0 && line.size() > 5 && line.size() < 14) *key = line.substr(5);
        if (line.rfind("pad_horn=", 0) == 0) *pad = line.substr(9) != "0";
    }
}

inline std::string formatInput(bool down, uint64_t since, const std::string& key, bool pad, uint64_t phoneSeq = 0,
                               const std::string& phoneAnswer = "") {
    std::string s = "# ViceJobsBank: horn (read by ViceJobs)\nhorn=" + std::string(down ? "1" : "0") +
                    " since=" + std::to_string(since) + " key=" + key + " pad=" + (pad ? "1" : "0") + "\n";
    if (phoneSeq) s += "phone=" + std::to_string(phoneSeq) + " " + phoneAnswer + "\n";
    return s;
}

// "phone <seq> <ms>|<caller>|<line>|<line>": an incoming call drawn by the plugin; "phone <seq> off" hangs up.
struct Phone {
    uint64_t seq = 0;
    uint32_t ms = 0;
    std::string caller;
    std::vector<std::string> lines;
    bool off = false;
};

inline bool parsePhone(const std::string& args, Phone* ph) {
    size_t a = args.find(' ');
    if (a == std::string::npos) return false;
    ph->seq = std::strtoull(args.substr(0, a).c_str(), nullptr, 10);
    if (!ph->seq) return false;
    std::string rest = args.substr(a + 1);
    ph->off = rest == "off";
    if (ph->off) return true;
    std::vector<std::string> parts;
    size_t p = 0;
    for (;;) {
        size_t q = rest.find('|', p);
        parts.push_back(rest.substr(p, q == std::string::npos ? std::string::npos : q - p));
        if (q == std::string::npos || parts.size() >= 4) break;
        p = q + 1;
    }
    long ms = std::atol(parts[0].c_str());
    if (ms < 2000 || ms > 120000 || parts.size() < 2 || parts[1].empty()) return false;
    ph->ms = uint32_t(ms);
    ph->caller = parts[1];
    ph->lines.clear();
    for (size_t i = 2; i < parts.size(); ++i)
        if (!parts[i].empty()) ph->lines.push_back(parts[i]);
    return true;
}

// ---- sounds -----------------------------------------------------------------------------------------------------
// Short original sounds made here (no game or third-party audio): a 16-bit mono WAV at 22050 Hz.

constexpr int kRate = 22050;

struct Synth {
    std::vector<float> s;
    uint32_t noise = 0x1234567u;
    void ensure(size_t n) { if (s.size() < n) s.resize(n, 0.f); }
    float rnd() { noise = noise * 1664525u + 1013904223u; return float((noise >> 9) & 0x7FFF) / 16384.f - 1.f; }
    // A tone with a short attack and an exponential (or flat) fall.
    void tone(double at, double dur, double hz, float amp, double decay, bool square = false) {
        size_t a = size_t(at * kRate), n = size_t(dur * kRate);
        ensure(a + n);
        for (size_t i = 0; i < n; ++i) {
            double t = double(i) / kRate;
            double env = std::min(1.0, t / 0.006) * (decay > 0 ? std::exp(-t / decay) : 1.0) * std::min(1.0, (dur - t) / 0.01);
            double ph = 2 * 3.14159265358979 * hz * t;
            double v = square ? (std::sin(ph) > 0 ? 0.6 : -0.6) : std::sin(ph) + 0.25 * std::sin(2 * ph) + 0.1 * std::sin(3 * ph);
            s[a + i] += float(v * env * amp);
        }
    }
    // Radio hiss: noise through a one-pole band, with crackle.
    void hiss(double at, double dur, float amp) {
        size_t a = size_t(at * kRate), n = size_t(dur * kRate);
        ensure(a + n);
        float lp = 0, hp = 0, prev = 0;
        for (size_t i = 0; i < n; ++i) {
            double t = double(i) / kRate;
            float x = rnd();
            lp += 0.35f * (x - lp);
            hp = 0.85f * (hp + lp - prev);
            prev = lp;
            float crack = (rnd() > 0.995f) ? rnd() * 0.8f : 0.f;
            double env = std::min(1.0, t / 0.01) * std::min(1.0, (dur - t) / 0.03);
            s[a + i] += float((hp * 0.9f + crack) * amp * env);
        }
    }
    std::vector<uint8_t> wav() const {
        std::vector<uint8_t> out(44 + s.size() * 2);
        auto u32 = [&](size_t at, uint32_t v) { std::memcpy(&out[at], &v, 4); };
        auto u16 = [&](size_t at, uint16_t v) { std::memcpy(&out[at], &v, 2); };
        std::memcpy(&out[0], "RIFF", 4);
        u32(4, uint32_t(36 + s.size() * 2));
        std::memcpy(&out[8], "WAVEfmt ", 8);
        u32(16, 16);
        u16(20, 1);
        u16(22, 1);
        u32(24, kRate);
        u32(28, kRate * 2);
        u16(32, 2);
        u16(34, 16);
        std::memcpy(&out[36], "data", 4);
        u32(40, uint32_t(s.size() * 2));
        for (size_t i = 0; i < s.size(); ++i) {
            float v = std::max(-1.f, std::min(1.f, s[i]));
            int16_t q = int16_t(std::lround(v * 16000));  // half of full scale: quieter next to the game
            std::memcpy(&out[44 + i * 2], &q, 2);
        }
        return out;
    }
};

// "safe <id> <x> <y> <z>": ViceJobs asks for the nearest pavement around a point (where the passenger will stand).
struct SafeReq {
    int id = 0;
    float x = 0, y = 0, z = 0;
};
inline bool parseSafe(const std::string& args, SafeReq* r) {
    char tail = 0;
    return std::sscanf(args.c_str(), "%d %f %f %f %c", &r->id, &r->x, &r->y, &r->z, &tail) == 4;
}
// One answer per line in safe.txt: "<id> 1 <x> <y> <z>" (pavement found) or "<id> 0".
inline std::string formatSafe(int id, bool ok, float x, float y, float z) {
    char buf[96];
    if (ok) std::snprintf(buf, sizeof buf, "%d 1 %.2f %.2f %.2f\n", id, x, y, z);
    else std::snprintf(buf, sizeof buf, "%d 0\n", id);
    return buf;
}

// "fuel <a hex> <b hex> <factor>": while ViceJobs is on duty in that vehicle (sent every 2 s; the plugin stops after
// 6 s without one), the tank empties at factor x the game's rate.
struct FuelReq {
    uint64_t a = 0, b = 0;
    float factor = 1.f;
};
inline bool parseFuel(const std::string& args, FuelReq* r) {
    unsigned long long a = 0, b = 0;
    float f = 0;
    if (std::sscanf(args.c_str(), "%llx %llx %f", &a, &b, &f) != 3 || f < 0.f || f > 1.f) return false;
    r->a = a, r->b = b, r->factor = f;
    return true;
}
// New level after the game burnt (last - level): only factor of it is kept. A higher level (refuelled) stays.
inline float fuelKeep(float last, float level, float factor) {
    if (level >= last) return level;
    return last - (last - level) * factor;
}

// "language": "<code>" from VODKA's launcher-config.json ("auto" or "" when not set).
inline std::string launcherLanguage(const std::string& json) {
    size_t k = json.find("\"language\"");
    if (k == std::string::npos) return "";
    size_t c = json.find(':', k), q1 = c == std::string::npos ? c : json.find('"', c), q2 = q1 == std::string::npos ? q1 : json.find('"', q1 + 1);
    if (q2 == std::string::npos || q2 - q1 > 16) return "";
    std::string v = json.substr(q1 + 1, q2 - q1 - 1);
    for (char ch : v)
        if (!isalnum(static_cast<unsigned char>(ch)) && ch != '-' && ch != '_') return "";
    return v;
}

inline std::vector<uint8_t> makeSound(const std::string& name) {
    Synth y;
    if (name == "start") {  // radio key-up: click, short static, soft three-note "talk permit" chirp, release
        y.tone(0.00, 0.02, 2200, 0.22f, 0.006, true);
        y.hiss(0.01, 0.14, 0.22f);
        y.tone(0.16, 0.075, 783.99, 0.30f, 0.06);
        y.tone(0.24, 0.075, 987.77, 0.30f, 0.06);
        y.tone(0.32, 0.16, 1174.66, 0.30f, 0.10);
        y.hiss(0.50, 0.10, 0.12f);
        y.tone(0.60, 0.02, 1800, 0.16f, 0.006, true);
    } else if (name == "radio") {  // squelch, three alert tones, hiss, closing click
        y.hiss(0.00, 0.18, 0.45f);
        for (int i = 0; i < 3; ++i) y.tone(0.20 + i * 0.13, 0.09, 1050, 0.33f, 0, true);
        y.hiss(0.60, 0.55, 0.30f);
        y.tone(1.16, 0.03, 2400, 0.25f, 0.01, true);
    } else if (name == "done") {  // rising arpeggio and a chord
        const double notes[] = {523.25, 659.25, 783.99, 1046.5};
        for (int i = 0; i < 4; ++i) y.tone(i * 0.11, 0.5, notes[i], 0.22f, 0.25);
        y.tone(0.46, 0.9, 523.25, 0.16f, 0.45);
        y.tone(0.46, 0.9, 659.25, 0.14f, 0.45);
        y.tone(0.46, 0.9, 783.99, 0.14f, 0.45);
        y.tone(0.46, 0.9, 1046.5, 0.12f, 0.45);
    } else if (name == "fail") {  // two falling tones
        y.tone(0.00, 0.26, 466, 0.30f, 0.4, true);
        y.tone(0.28, 0.40, 349, 0.30f, 0.4, true);
    } else if (name == "ring") {  // an emergency call: a hi-lo alert (two-tone, as fire sirens go), twice, then a pulse
        for (int i = 0; i < 4; ++i) y.tone(i * 0.28, 0.26, (i & 1) ? 740 : 980, 0.22f, 0.02, true);
        for (int i = 0; i < 3; ++i) y.tone(1.18 + i * 0.12, 0.07, 1480, 0.16f, 0.01, true);
    } else if (name == "ring1") {  // dispatch tones: three rising alert beeps, twice (a pager / station alert)
        for (int r = 0; r < 2; ++r)
            for (int i = 0; i < 3; ++i) y.tone(r * 0.9 + i * 0.22, 0.18, 880 + i * 220, 0.22f, 0.03, true);
    } else if (name == "ring2") {  // European hi-lo siren, slow: four long notes
        for (int i = 0; i < 4; ++i) y.tone(i * 0.42, 0.40, (i & 1) ? 660 : 880, 0.22f, 0.03);
    } else if (name == "ring3") {  // fire station bell: fast strikes of a bright bell
        for (int i = 0; i < 12; ++i) {
            y.tone(i * 0.11, 0.30, 1568, 0.16f, 0.25);
            y.tone(i * 0.11, 0.30, 2349, 0.08f, 0.20);
        }
    } else if (name == "ring4") {  // radio alert: squelch, a long rising tone and two pips
        y.hiss(0.00, 0.12, 0.30f);
        for (int i = 0; i < 16; ++i) y.tone(0.14 + i * 0.04, 0.045, 600 + i * 45, 0.20f, 0.005);
        y.tone(0.86, 0.10, 1320, 0.22f, 0.02, true);
        y.tone(1.02, 0.10, 1320, 0.22f, 0.02, true);
    } else if (name == "ring5") {  // phone trill with an urgent edge: a warble that climbs, twice
        for (int r = 0; r < 2; ++r)
            for (int i = 0; i < 12; ++i) y.tone(r * 0.7 + i * 0.04, 0.04, ((i & 1) ? 1200 : 960) + i * 20, 0.16f, 0.005, true);
    } else if (name == "pickup") {  // the call is taken: a soft click and a low tone
        y.tone(0.00, 0.02, 1600, 0.18f, 0.006, true);
        y.tone(0.04, 0.12, 520, 0.20f, 0.08);
    } else if (name == "status") {  // a short low blip
        y.tone(0.00, 0.12, 330, 0.30f, 0.08, true);
    } else {
        return {};
    }
    return y.wav();
}

// Speech contexts (the game's line names without their number; the context id is the unfinished one-at-a-time hash
// of the lowercase name, as VISE found for 1.0.2.1): tried in turn until the ped says one.
inline uint32_t contextHash(const std::string& name) {
    uint32_t h = 0;
    for (char ch : name) {
        unsigned char c = (unsigned char)(ch >= 'A' && ch <= 'Z' ? ch + 32 : ch);
        h += c;
        h += h << 10;
        h ^= h >> 6;
    }
    return h;
}

inline std::vector<std::string> moodContexts(const std::string& mood) {
    if (mood == "scared")
        return {"GENERIC_FRIGHTENED_HIGH", "GENERIC_SHOCKED_HIGH", "GENERIC_SHOCKED", "DODGE_CAR", "GENERIC_CURSE_HIGH"};
    if (mood == "angry")
        return {"GENERIC_CURSE_HIGH", "GENERIC_OUTRAGE_INSULT", "BUMP", "INSULT_RESPONSE", "GENERIC_CURSE_TO_SELF",
                "GENERIC_SHOCKED_HIGH"};
    if (mood == "thanks") return {"THANKS_FRIENDLY", "THANKS_COMPLIMENT", "GOODBYE_RESPONSE", "GREET_FRIENDLY"};
    if (mood == "greet") return {"GREET_FRIENDLY", "GENERIC_GREET", "GREET_SHOUTED"};
    if (mood == "chat") return {"GENERIC_HOWS_IT_GOING", "GREET_FRIENDLY", "THANKS_FRIENDLY", "GENERIC_GREET"};
    if (mood == "shout") return {"GREET_SHOUTED", "GENERIC_SHOCKED_HIGH", "GENERIC_SHOCKED"};
    return {};
}

}  // namespace vjfx
