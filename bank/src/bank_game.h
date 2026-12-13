/* ViceJobsBank: the game's money containers (see bank_game.c). C interface, shared by the MSVC-target C file that
 * touches the game and the MinGW C++ plugin around it. */
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    VJB_OK = 0,
    VJB_UNSUPPORTED = 1,  /* another game build, or the code isn't the expected one */
    VJB_NOPLAYER = 2,     /* no player character right now (loading) */
    VJB_NOTREADY = 3,     /* the inventory isn't ready yet */
    VJB_NOCASHITEM = 4,   /* the container holds no cash item (empty at $0) */
    VJB_INVALID = 5,      /* the amount can't be applied, or an item failed its checks */
    VJB_ATLIMIT = 6,      /* pocket cash is at its $20,000 cap */
    VJB_FAULTED = 7,      /* the game's code faulted: off until the game restarts */
    VJB_NOOWNWALLET = 8,  /* the character you control has no wallet of its own */
    VJB_REFUSED = 9,      /* the game didn't take the payment */
    VJB_UNCONFIRMED = 10  /* the game took the payment; the balance didn't move within 1.5 s (it books later) */
};
enum { VJB_WALLET = 0, VJB_BANK = 1 };
#define VJB_WALLET_CAP 20000LL     /* the game caps pocket cash at $20,000; above it shops refuse purchases */
#define VJB_BANK_CAP 999999999LL   /* BuckMe: the most put in (VISE's and Kerosene's cap) */

/* Checks the build and the code once; 1 when usable. WHY: the reason when not. */
int vjb_check(uint64_t gameBase, const char** why);
/* 1 when the transaction call (paying cash) is usable too. */
int vjb_credit_supported(void);
/* OUT: cash, bank (BuckMe and savings), stash, total, as the game's own getters report them. */
int vjb_balances(int64_t out[4]);
/* Adds AMOUNT to the pocket cash (VJB_WALLET) or to BuckMe (VJB_BANK, the first bank stack). */
int vjb_add(int bucket, int64_t amount, int64_t* before, int64_t* after);
/* Pays AMOUNT of cash to the character REF (a 16-byte ped reference) through the game's transaction call, as the game
 * pays a job; works from $0. PAID: what was paid (the wallet holds at most $20,000). WAIT: yields to the game. */
int vjb_credit(const uint64_t ref[2], int64_t amount, int64_t* paid, int64_t* before, int64_t* after,
               void (*wait)(uint32_t ms));

#ifdef __cplusplus
}
#endif
