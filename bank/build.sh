#!/usr/bin/env bash
# Builds ViceJobsBank.asi (Windows x64) on Linux with llvm-mingw, and runs the file-protocol test natively.
#   bank/build.sh                      uses $LLVM_MINGW, else downloads llvm-mingw 20261202 into bank/.toolchain
# bank_game.c (the game side) is C for the MSVC target with asynchronous SEH: clang's MinGW target accepts __try but
# does not guard anything with it. plugin.cpp is MinGW C++. Both link into one DLL; __C_specific_handler (the SEH
# handler the scope tables name) is imported from the Universal CRT (api-ms-win-crt-private, Windows 10 and later).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tc="${LLVM_MINGW:-}"
if [ -z "$tc" ]; then
  tc="$here/.toolchain/llvm-mingw-20261202-ucrt-ubuntu-22.04-x86_64"
  if [ ! -x "$tc/bin/clang" ]; then
    mkdir -p "$here/.toolchain"
    curl -sSL -o "$here/.toolchain/llvm-mingw.tar.xz" \
      https://github.com/mstorsjo/llvm-mingw/releases/download/20261202/llvm-mingw-20261202-ucrt-ubuntu-22.04-x86_64.tar.xz
    tar xJf "$here/.toolchain/llvm-mingw.tar.xz" -C "$here/.toolchain"
  fi
fi
export PATH="$tc/bin:$PATH"
out="$here/build"
mkdir -p "$out"

g++ -std=c++17 -O1 -Wall -Wextra -I "$here/src" "$here/tests/ipc_test.cpp" -o "$out/ipc_test"
"$out/ipc_test"

clang --target=x86_64-pc-windows-msvc -ffreestanding -fms-extensions -fasync-exceptions -fno-stack-protector -O2 \
  -Wall -Wextra -Werror -c "$here/src/bank_game.c" -o "$out/bank_game.o"
x86_64-w64-mingw32-clang++ -std=c++17 -O2 -Wall -Wextra -Werror -DWIN32_LEAN_AND_MEAN -DNOMINMAX -I "$here/sdk" -I "$here/src" \
  -c "$here/src/plugin.cpp" -o "$out/plugin.o"
x86_64-w64-mingw32-clang++ -std=c++17 -O2 -Wall -Wextra -Werror -DWIN32_LEAN_AND_MEAN -DNOMINMAX -I "$here/sdk" -I "$here/src" \
  -c "$here/src/fx_game.cpp" -o "$out/fx_game.o"
x86_64-w64-mingw32-clang++ -shared -static -s -o "$out/ViceJobsBank.asi" "$out/plugin.o" "$out/fx_game.o" "$out/bank_game.o" \
  "$here/sdk/ViceHook.lib" -lntdll -Wl,--no-insert-timestamp
echo "Built $out/ViceJobsBank.asi"
llvm-readobj --coff-imports "$out/ViceJobsBank.asi" | grep "Name:" | sort | uniq
