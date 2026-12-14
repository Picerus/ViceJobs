#!/usr/bin/env bash
# Runs ViceJobs through ViceHook's real Lua host (menu/luahost.cpp, the code ViceMenu runs mods with) on Linux:
# clones ViceHook (tag below) and Lua 5.4.7, builds them with a small windows.h stand-in (shim/), and runs
# hostcheck.cpp: load, pages, hotkeys, an ambulance job (GPS waypoint, pay, the payout handed to ViceJobsBank through
# the bank_*.txt files), save and reload, a civil Stanier G2 (no job) and a yellow taxi (a job), cancel.
#   tools/hostcheck/run.sh [vicehook-tag]        (needs git, g++, python3)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
tag="${1:-v0.9.0}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" https://github.com/0x000NULL/vicehook "$work/vicehook"
git -c advice.detachedHead=false clone -q --depth 1 --branch v5.4.7 https://github.com/lua/lua.git "$work/lua"
L=""
for f in lapi lcode lctype ldebug ldo ldump lfunc lgc llex lmem lobject lopcodes lparser lstate lstring ltable ltm \
         lundump lvm lzio lauxlib lbaselib lcorolib ldblib liolib lmathlib loadlib loslib lstrlib ltablib lutf8lib linit; do
  L="$L $work/lua/$f.c"
done
# Lua is built as C++, as ViceMenu builds it (a Lua error unwinds through C++ frames).
g++ -std=c++17 -O1 -w -I "$here/shim" -I "$work/lua" -I "$work/vicehook/menu" -I "$work/vicehook/sdk/inc" -DLUA_USE_LINUX \
    -x c++ $L "$work/vicehook/menu/luahost.cpp" "$here/hostcheck.cpp" -o "$work/hostcheck" -ldl
mkdir -p "$work/scripts/vicejobs"
cp "$root"/mod/* "$work/scripts/vicejobs/"
printf "launcher=en\nwindows=en-US\n" > "$work/scripts/vicejobs/lang.txt"   # as the plugin writes it (VODKA in English)
python3 - "$work/scripts/vicejobs/roads.txt" <<'PY'
import sys
# Road points every 150 m around (-1300, 300), as after some driving; the curb 4.5 m south.
lines = ["# hostcheck"]
for i in range(-30, 31):
    for k in range(-30, 31):
        x, y = -1300 + i * 150, 300 + k * 150
        lines.append(f"{x:.1f} {y:.1f} 5.0 {x:.1f} {y - 4.5:.1f}")
open(sys.argv[1], "w").write("\n".join(lines) + "\n")
PY
echo "ViceHook $tag, Lua 5.4.7:"
"$work/hostcheck" "$work/scripts"
