// ViceJobsBank <-> ViceJobs (the Lua mod): three small text files in mods\scripts\vicejobs\, written whole (temp file,
// then renamed), so neither side ever reads half a file.
//   bank_requests.txt  (Lua -> plugin)  "<id> <amount> <target>" per transfer still waiting; target: bank | cash
//   bank_results.txt   (plugin -> Lua)  "<id> ok <amount> <before> <after> <where>" or "<id> fail <reason>": a journal of
//                                       transfers done, so one id is never paid twice (also across a crash or restart)
//   bank_status.txt    (plugin -> Lua)  key=value: version, ticks (GetTickCount64 at writing), state, why, cash, bank
// Pure C++17, no Windows: tests/ipc_test.cpp runs it on Linux.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace vjb {

constexpr int64_t kMaxTransfer = 10000000;  // a ViceJobs payout is $10-$500; anything bigger is a broken file
constexpr size_t kKeepResults = 300;        // the journal keeps the newest results (and every one still requested)

struct Request {
    std::string id;
    int64_t amount = 0;
    std::string target;  // "bank" (BuckMe) or "cash"
};

struct Result {
    std::string id;
    bool ok = false;
    int64_t amount = 0, before = 0, after = 0;
    std::string where;  // ok: "bank", "cash", "bank-cash-full" ...
    std::string error;  // fail: a reason word
};

inline bool validId(const std::string& s) {
    if (s.empty() || s.size() > 40) return false;
    for (char c : s)
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_')) return false;
    return true;
}

inline bool parseInt(const std::string& s, int64_t* out) {
    if (s.empty() || s.size() > 19) return false;
    size_t i = s[0] == '-' ? 1 : 0;
    if (i == s.size()) return false;
    int64_t v = 0;
    for (; i < s.size(); ++i) {
        if (s[i] < '0' || s[i] > '9') return false;
        v = v * 10 + (s[i] - '0');
    }
    *out = s[0] == '-' ? -v : v;
    return true;
}

inline std::vector<std::string> words(const std::string& line) {
    std::vector<std::string> w;
    std::string cur;
    for (char c : line) {
        if (c == ' ' || c == '\t' || c == '\r') {
            if (!cur.empty()) w.push_back(cur), cur.clear();
        } else {
            cur += c;
        }
    }
    if (!cur.empty()) w.push_back(cur);
    return w;
}

inline std::vector<std::string> lines(const std::string& text) {
    std::vector<std::string> out;
    size_t at = 0;
    while (at <= text.size()) {
        size_t end = text.find('\n', at);
        if (end == std::string::npos) end = text.size();
        std::string l = text.substr(at, end - at);
        if (!l.empty() && l.back() == '\r') l.pop_back();
        if (!l.empty() && l[0] != '#') out.push_back(l);
        at = end + 1;
    }
    return out;
}

// Requests: malformed lines are skipped; a repeated id counts once.
inline std::vector<Request> parseRequests(const std::string& text) {
    std::vector<Request> out;
    for (const std::string& l : lines(text)) {
        std::vector<std::string> w = words(l);
        Request r;
        if (w.size() != 3 || !validId(w[0]) || !parseInt(w[1], &r.amount) || r.amount < 1 || r.amount > kMaxTransfer ||
            (w[2] != "bank" && w[2] != "cash"))
            continue;
        r.id = w[0];
        r.target = w[2];
        bool seen = false;
        for (const Request& o : out) seen = seen || o.id == r.id;
        if (!seen) out.push_back(r);
    }
    return out;
}

inline std::vector<Result> parseResults(const std::string& text) {
    std::vector<Result> out;
    for (const std::string& l : lines(text)) {
        std::vector<std::string> w = words(l);
        Result r;
        if (w.size() < 3 || !validId(w[0])) continue;
        r.id = w[0];
        if (w[1] == "ok" && w.size() == 6 && parseInt(w[2], &r.amount) && parseInt(w[3], &r.before) && parseInt(w[4], &r.after)) {
            r.ok = true;
            r.where = w[5];
        } else if (w[1] == "fail" && w.size() == 3) {
            r.error = w[2];
        } else {
            continue;
        }
        out.push_back(r);
    }
    return out;
}

inline std::string formatResult(const Result& r) {
    if (r.ok)
        return r.id + " ok " + std::to_string(r.amount) + " " + std::to_string(r.before) + " " + std::to_string(r.after) +
               " " + r.where;
    return r.id + " fail " + (r.error.empty() ? std::string("error") : r.error);
}

inline std::string formatResults(const std::vector<Result>& results, const std::string& version) {
    std::string s = "# ViceJobsBank " + version + ": transfers done (id ok amount before after where | id fail reason)\n";
    for (const Result& r : results) s += formatResult(r) + "\n";
    return s;
}

inline bool hasResult(const std::vector<Result>& results, const std::string& id) {
    for (const Result& r : results)
        if (r.id == id) return true;
    return false;
}

// The journal kept: every result still requested, and the newest others up to kKeepResults in all.
inline std::vector<Result> trimResults(const std::vector<Result>& results, const std::vector<Request>& requested) {
    std::vector<Result> keep;
    size_t others = 0;
    for (size_t i = results.size(); i-- > 0;) {
        bool asked = false;
        for (const Request& q : requested) asked = asked || q.id == results[i].id;
        if (asked || others < kKeepResults) {
            keep.insert(keep.begin(), results[i]);
            if (!asked) others++;
        }
    }
    return keep;
}

inline std::string oneLine(std::string s) {
    for (char& c : s)
        if (c == '\n' || c == '\r') c = ' ';
    return s;
}

inline std::string formatStatus(const std::string& version, uint64_t ticks, const std::string& state, const std::string& why,
                                int64_t cash, int64_t bank, bool credit) {
    return "# ViceJobsBank status (read by ViceJobs)\nversion=" + version + "\nticks=" + std::to_string(ticks) +
           "\nstate=" + state + "\nwhy=" + oneLine(why) + "\ncash=" + std::to_string(cash) + "\nbank=" + std::to_string(bank) +
           "\ncredit=" + (credit ? "1" : "0") + "\nfx=1\n";
}

}  // namespace vjb
