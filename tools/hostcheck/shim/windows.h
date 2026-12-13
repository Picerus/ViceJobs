// Minimal Linux stand-in for the parts of <windows.h> that ViceHook's menu/luahost.cpp and menu/settings.h use,
// so the real Lua host can run ViceJobs offline. Paths: backslashes become slashes.
#pragma once
#include <dirent.h>
#include <strings.h>
#include <sys/stat.h>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <algorithm>
#include <cwchar>

typedef int BOOL;
typedef uint32_t DWORD;
typedef uint16_t WORD;
typedef uint8_t BYTE;
typedef void* HANDLE;
typedef void* HGLOBAL;
typedef void* HMODULE;
typedef void* LPVOID;
typedef int16_t SHORT;
#ifndef TRUE
#define TRUE 1
#define FALSE 0
#endif
#define WINAPI
#define APIENTRY
#define CP_UTF8 65001
#define MOVEFILE_REPLACE_EXISTING 1
#define MOVEFILE_WRITE_THROUGH 8
#define FILE_ATTRIBUTE_DIRECTORY 0x10
#define INVALID_FILE_ATTRIBUTES ((DWORD)-1)
#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)
#define GMEM_MOVEABLE 2
#define CF_UNICODETEXT 13

// Virtual keys (winuser.h values).
#define VK_LBUTTON 0x01
#define VK_XBUTTON2 0x06
#define VK_BACK 0x08
#define VK_TAB 0x09
#define VK_RETURN 0x0D
#define VK_SHIFT 0x10
#define VK_CONTROL 0x11
#define VK_MENU 0x12
#define VK_PAUSE 0x13
#define VK_CAPITAL 0x14
#define VK_ESCAPE 0x1B
#define VK_SPACE 0x20
#define VK_PRIOR 0x21
#define VK_NEXT 0x22
#define VK_END 0x23
#define VK_HOME 0x24
#define VK_LEFT 0x25
#define VK_UP 0x26
#define VK_RIGHT 0x27
#define VK_DOWN 0x28
#define VK_SNAPSHOT 0x2C
#define VK_INSERT 0x2D
#define VK_DELETE 0x2E
#define VK_LWIN 0x5B
#define VK_RWIN 0x5C
#define VK_APPS 0x5D
#define VK_NUMPAD0 0x60
#define VK_NUMPAD2 0x62
#define VK_NUMPAD4 0x64
#define VK_NUMPAD5 0x65
#define VK_NUMPAD6 0x66
#define VK_NUMPAD8 0x68
#define VK_NUMPAD9 0x69
#define VK_MULTIPLY 0x6A
#define VK_ADD 0x6B
#define VK_SUBTRACT 0x6D
#define VK_DECIMAL 0x6E
#define VK_DIVIDE 0x6F
#define VK_F1 0x70
#define VK_F4 0x73
#define VK_F24 0x87
#define VK_NUMLOCK 0x90
#define VK_SCROLL 0x91
#define VK_LSHIFT 0xA0
#define VK_RSHIFT 0xA1
#define VK_LCONTROL 0xA2
#define VK_RCONTROL 0xA3
#define VK_LMENU 0xA4
#define VK_RMENU 0xA5
#define VK_OEM_MINUS 0xBD
#define VK_OEM_3 0xC0
#define VK_GAMEPAD_A 0xC3
#define VK_GAMEPAD_RIGHT_THUMBSTICK_LEFT 0xDA

inline int _stricmp(const char* a, const char* b) { return strcasecmp(a, b); }
#define sscanf_s sscanf

inline std::string shimNarrow(const wchar_t* w) {
    std::string s;
    for (; *w; ++w) {
        uint32_t c = static_cast<uint32_t>(*w);
        if (c == L'\\') c = '/';
        if (c < 0x80) s += static_cast<char>(c);
        else if (c < 0x800) { s += static_cast<char>(0xC0 | (c >> 6)); s += static_cast<char>(0x80 | (c & 0x3F)); }
        else if (c < 0x10000) { s += static_cast<char>(0xE0 | (c >> 12)); s += static_cast<char>(0x80 | ((c >> 6) & 0x3F)); s += static_cast<char>(0x80 | (c & 0x3F)); }
        else { s += static_cast<char>(0xF0 | (c >> 18)); s += static_cast<char>(0x80 | ((c >> 12) & 0x3F)); s += static_cast<char>(0x80 | ((c >> 6) & 0x3F)); s += static_cast<char>(0x80 | (c & 0x3F)); }
    }
    return s;
}

inline int MultiByteToWideChar(unsigned, DWORD, const char* s, int n, wchar_t* out, int cap) {
    std::wstring w;
    size_t len = n < 0 ? strlen(s) + 1 : static_cast<size_t>(n);
    for (size_t i = 0; i < len;) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        uint32_t cp; int k;
        if (c < 0x80) cp = c, k = 1;
        else if ((c >> 5) == 6) cp = c & 0x1F, k = 2;
        else if ((c >> 4) == 14) cp = c & 0x0F, k = 3;
        else cp = c & 0x07, k = 4;
        for (int j = 1; j < k && i + j < len; ++j) cp = (cp << 6) | (static_cast<unsigned char>(s[i + j]) & 0x3F);
        w += static_cast<wchar_t>(cp);
        i += k;
    }
    if (out && cap) memcpy(out, w.data(), std::min<size_t>(cap, w.size()) * sizeof(wchar_t));
    return static_cast<int>(w.size());
}
inline int WideCharToMultiByte(unsigned, DWORD, const wchar_t* w, int n, char* out, int cap, const char*, BOOL*) {
    std::wstring ws(w, n < 0 ? wcslen(w) + 1 : static_cast<size_t>(n));
    std::string s;
    for (wchar_t c : ws) { wchar_t t[2] = {c, 0}; if (c == 0) s += '\0'; else { std::string part = shimNarrow(t); if (c == L'\\') part = "\\"; s += part; } }
    if (out && cap) memcpy(out, s.data(), std::min<size_t>(cap, s.size()));
    return static_cast<int>(s.size());
}

inline FILE* _wfopen(const wchar_t* path, const wchar_t* mode) { return fopen(shimNarrow(path).c_str(), shimNarrow(mode).c_str()); }
inline BOOL MoveFileExW(const wchar_t* from, const wchar_t* to, DWORD) { return rename(shimNarrow(from).c_str(), shimNarrow(to).c_str()) == 0; }
inline DWORD GetFileAttributesW(const wchar_t* path) {
    struct stat st;
    if (stat(shimNarrow(path).c_str(), &st) != 0) return INVALID_FILE_ATTRIBUTES;
    return S_ISDIR(st.st_mode) ? FILE_ATTRIBUTE_DIRECTORY : 0x80;
}

struct WIN32_FIND_DATAW { DWORD dwFileAttributes; wchar_t cFileName[260]; };
struct ShimFind { DIR* d; std::string dir; };
inline BOOL ShimNext(ShimFind* f, WIN32_FIND_DATAW* fd) {
    while (dirent* e = readdir(f->d)) {
        std::string full = f->dir + "/" + e->d_name;
        struct stat st;
        if (stat(full.c_str(), &st) != 0) continue;
        fd->dwFileAttributes = S_ISDIR(st.st_mode) ? FILE_ATTRIBUTE_DIRECTORY : 0x80;
        MultiByteToWideChar(CP_UTF8, 0, e->d_name, -1, fd->cFileName, 260);
        return TRUE;
    }
    return FALSE;
}
inline HANDLE FindFirstFileW(const wchar_t* pattern, WIN32_FIND_DATAW* fd) {
    std::string p = shimNarrow(pattern);
    if (p.size() >= 2 && p.compare(p.size() - 2, 2, "/*") == 0) p.resize(p.size() - 2);
    DIR* d = opendir(p.c_str());
    if (!d) return INVALID_HANDLE_VALUE;
    auto* f = new ShimFind{d, p};
    if (!ShimNext(f, fd)) { closedir(d); delete f; return INVALID_HANDLE_VALUE; }
    return f;
}
inline BOOL FindNextFileW(HANDLE h, WIN32_FIND_DATAW* fd) { return ShimNext(static_cast<ShimFind*>(h), fd); }
inline BOOL FindClose(HANDLE h) { auto* f = static_cast<ShimFind*>(h); closedir(f->d); delete f; return TRUE; }

// Clipboard (settings.h's copyText): never used by the host.
inline HGLOBAL GlobalAlloc(unsigned, size_t n) { return malloc(n); }
inline void* GlobalLock(HGLOBAL g) { return g; }
inline BOOL GlobalUnlock(HGLOBAL) { return TRUE; }
inline HGLOBAL GlobalFree(HGLOBAL g) { free(g); return nullptr; }
inline BOOL OpenClipboard(void*) { return FALSE; }
inline BOOL EmptyClipboard() { return FALSE; }
inline HANDLE SetClipboardData(unsigned, HANDLE) { return nullptr; }
inline BOOL CloseClipboard() { return TRUE; }
