#include <cmath>
// The file protocol between ViceJobs (Lua) and ViceJobsBank, natively on Linux: g++ -std=c++17 tests/ipc_test.cpp
#include <cstdio>
#include <string>

#include "../src/ipc.hpp"
#include "../src/fx.hpp"
#include <cstring>

static int g_fail, g_pass;
static void check(const char* what, bool ok) {
    printf("%s %s\n", ok ? "pass" : "FAIL", what);
    (ok ? g_pass : g_fail)++;
}

int main() {
    // ---- effects (fx.hpp) ----
    {
        auto cmds = vjfx::parseCommands("# x\n15 sound done\n12 banner 4000 info Hello|World\nbad\n9 sound old\n20 speak 2 scared\r\n", 10);
        check("fx: new commands in seq order", cmds.size() == 3 && cmds[0].seq == 12 && cmds[1].verb == "sound" &&
              cmds[2].verb == "speak" && cmds[2].args == "2 scared");
        check("fx: max seq", vjfx::maxSeq("5 a b\n77 c d\n") == 77);
        vjfx::Banner b;
        check("fx: banner", vjfx::parseBanner("6000 done JOB COMPLETE|+$480|x2 bonus", &b) && b.ms == 6000 &&
              b.style == "done" && b.title == "JOB COMPLETE" && b.lines.size() == 2 && b.lines[1] == "x2 bonus");
        check("fx: banner refuses junk", !vjfx::parseBanner("10 info x", &b) && !vjfx::parseBanner("4000 info", &b));
        std::string key; bool pad = false;
        vjfx::hornFromSave("version=1\nhorn=PAGEUP\r\npad_horn=0\n", &key, &pad);
        check("fx: horn from save", key == "PAGEUP" && !pad && vjfx::hornVk(key) == 0x21 && vjfx::hornVk("N") == 'N');
        check("fx: input line", vjfx::formatInput(true, 123, "N", true).find("horn=1 since=123 key=N pad=1") != std::string::npos);
        check("fx: speech context hash (VISE: generic_greet 0x9C023ECA, greet_friendly 0x9123729A)",
              vjfx::contextHash("GENERIC_GREET") == 0x9C023ECAu && vjfx::contextHash("greet_friendly") == 0x9123729Au);
        auto w = vjfx::makeSound("done");
        check("fx: sounds are WAV", w.size() > 44 && std::memcmp(w.data(), "RIFF", 4) == 0 && !vjfx::makeSound("radio").empty() &&
              !vjfx::makeSound("start").empty() && !vjfx::makeSound("fail").empty() && vjfx::makeSound("nope").empty());
    }

    using namespace vjb;
    // requests: good lines, broken lines, a repeated id, CRLF
    auto q = parseRequests("# comment\r\n17-99 345 bank\r\n18-99 120 cash\nbad line\n19-99 0 bank\n20-99 12 card\n"
                           "21-99 99999999999 bank\n17-99 345 bank\n22$x 10 bank\n23-99 55 bank");
    check("requests: 3 good ones", q.size() == 3);
    check("request fields", q.size() == 3 && q[0].id == "17-99" && q[0].amount == 345 && q[0].target == "bank" &&
                                q[1].target == "cash" && q[2].id == "23-99");
    check("empty requests", parseRequests("").empty());

    // results round trip
    std::vector<Result> rs;
    Result a; a.id = "17-99"; a.ok = true; a.amount = 345; a.before = 1000; a.after = 1345; a.where = "bank";
    Result b; b.id = "18-99"; b.ok = false; b.amount = 120; b.error = "unsupported";
    rs.push_back(a), rs.push_back(b);
    std::string text = formatResults(rs, "0.2.0");
    auto back = parseResults(text);
    check("results round trip", back.size() == 2 && back[0].ok && back[0].after == 1345 && back[0].where == "bank" &&
                                    !back[1].ok && back[1].error == "unsupported");
    check("hasResult", hasResult(back, "18-99") && !hasResult(back, "19-99"));
    check("broken result lines skipped", parseResults("x ok 1 2\n17-99 ok a b c d\n18-99 fail\n").empty());

    // journal trim: keeps every requested id, plus the newest others up to the limit
    std::vector<Result> many;
    for (int i = 0; i < 500; ++i) {
        Result r; r.id = "id" + std::to_string(i); r.ok = true; r.amount = 1; r.where = "bank";
        many.push_back(r);
    }
    std::vector<Request> asked(1);
    asked[0].id = "id3", asked[0].amount = 1, asked[0].target = "bank";
    auto kept = trimResults(many, asked);
    check("trim keeps the requested old one", hasResult(kept, "id3"));
    check("trim keeps the newest", hasResult(kept, "id499") && !hasResult(kept, "id150"));
    check("trim size", kept.size() == kKeepResults + 1);

    // status
    std::string st = formatStatus("0.2.0", 123456, "ready", "line1\nline2", 500, 15000, true);
    check("status one line why", st.find("why=line1 line2\n") != std::string::npos);
    check("status fields", st.find("ticks=123456\n") != std::string::npos && st.find("bank=15000\n") != std::string::npos &&
                               st.find("credit=1\n") != std::string::npos);

    // pavement and fuel commands
    vjfx::SafeReq sq;
    check("safe parse", vjfx::parseSafe("7 300.00 294.50 5.30", &sq) && sq.id == 7 && sq.y > 294.4f && sq.y < 294.6f);
    check("safe broken", !vjfx::parseSafe("7 300 294", &sq) && !vjfx::parseSafe("7 1 2 3 x", &sq));
    check("safe answer", vjfx::formatSafe(7, true, 1.f, 2.5f, 3.f) == "7 1 1.00 2.50 3.00\n" &&
                             vjfx::formatSafe(8, false, 0, 0, 0) == "8 0\n");
    vjfx::FuelReq fq;
    check("fuel parse", vjfx::parseFuel("078C0D0ED308CA52 0002008E6B1FCB6C 0.2", &fq) && fq.a == 0x078C0D0ED308CA52ull &&
                            fq.b == 0x0002008E6B1FCB6Cull && fq.factor > 0.19f && fq.factor < 0.21f);
    check("fuel bad factor", !vjfx::parseFuel("1 2 5", &fq) && !vjfx::parseFuel("1 2", &fq));
    check("fuel keeps a fifth of the burn", std::fabs(vjfx::fuelKeep(40.f, 39.f, 0.2f) - 39.8f) < 1e-4f);
    vjfx::Phone ph;
    check("phone call", vjfx::parsePhone("7 20000|Fire Dispatch|House fire|Little Haiti", &ph) && ph.seq == 7 &&
                            ph.ms == 20000 && ph.caller == "Fire Dispatch" && ph.lines.size() == 2 && !ph.off);
    check("phone hang up", vjfx::parsePhone("7 off", &ph) && ph.off && ph.seq == 7);
    check("phone bad", !vjfx::parsePhone("0 20000|X", &ph) && !vjfx::parsePhone("3 100|X", &ph) && !vjfx::parsePhone("3 20000|", &ph));
    check("phone answer line", vjfx::formatInput(false, 0, "N", true, 7, "answer").find("phone=7 answer") != std::string::npos);
    check("ring sound", !vjfx::makeSound("ring").empty() && !vjfx::makeSound("pickup").empty());
    check("fuel refuel stays", vjfx::fuelKeep(20.f, 50.f, 0.2f) == 50.f);

    check("launcher language", vjfx::launcherLanguage("{\"a\":1,\"language\": \"pt-BR\",\"x\":2}") == "pt-BR" &&
                                    vjfx::launcherLanguage("{\"language\":\"auto\"}") == "auto" &&
                                    vjfx::launcherLanguage("{}") == "" && vjfx::launcherLanguage("{\"language\":\"a b\"}") == "");
    printf("%s: %d passed, %d failed\n", g_fail ? "FAIL" : "PASS", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
