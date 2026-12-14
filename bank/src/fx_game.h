// ViceJobs effects in the game (fx_game.cpp): overlay messages, sounds, spoken lines and the horn input.
#pragma once
#include <cstdint>
#include <string>

void fxStart(const std::wstring& dir);  // ViceJobs' folder (scripts\vicejobs\)
void fxStop();
void fxFrame(uint64_t now, bool inGame);  // every frame, from the plugin's script fiber
