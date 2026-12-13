/* ViceJobsBank: the game's money (BuckMe and cash) for GTA VI Xbox Series 1.0.2.1 under VODKA / larp / VIctory.
 *
 * A port to C of Kerosene's src/wallet.cpp (https://github.com/ACDevkit/Kerosene, MIT, Copyright (c) 2026 ACDevkit
 * and the Kerosene contributors; see LICENSE-Kerosene). Kerosene credits:
 *   KillianG/gta6-mod-sdk, src/game/wallet.cpp (MIT)  - the walk of the player's inventory, the item checks, the HUD call
 *   letilav0/VISE, plugins/vise-menu (MIT)            - the same item and addresses, and the money container hashes
 *   worldsmith (GPL-3.0-or-later)                     - the method of paying through the game's transaction call
 *     (only the method: Kerosene's code, ported here, is MIT), with addresses found by woxa99.
 * Kerosene tested both in game: BuckMe (the first stack of the bank container) went up by exactly the amount added,
 * and the transaction call paid the character's cash, from $0 too.
 *
 * Nothing is called unless the game image has this build's timestamp and size AND the first 12 bytes of every game
 * function used match what was recorded for it. Every read of game memory and every call into the game is guarded by
 * SEH: this file is compiled as C for the MSVC target with asynchronous exceptions (clang -fasync-exceptions), and a
 * fault switches the feature off for the session. A cash item is checked (its definition's type is currency_cash, its
 * quantity is plausible) before its quantity is written, and the game's own balance getters are read back after.
 *
 * No windows.h and no C runtime here: the few declarations needed are below. */
#include <stddef.h>
#include <stdint.h>

#include "bank_game.h"

#define EXCEPTION_EXECUTE_HANDLER 1

typedef struct {
    void* BaseAddress;
    void* AllocationBase;
    uint32_t AllocationProtect;
    uint16_t PartitionId;
    uint16_t pad0;
    size_t RegionSize;
    uint32_t State;
    uint32_t Protect;
    uint32_t Type;
    uint32_t pad1;
} VjbMemoryInfo; /* MEMORY_BASIC_INFORMATION (x64, 48 bytes) */
__declspec(dllimport) size_t __stdcall VirtualQuery(const void* address, VjbMemoryInfo* info, size_t length);
_Static_assert(sizeof(VjbMemoryInfo) == 48, "MEMORY_BASIC_INFORMATION");

#define MEM_COMMIT 0x1000u
#define PAGE_NOACCESS 0x01u
#define PAGE_READWRITE 0x04u
#define PAGE_WRITECOPY 0x08u
#define PAGE_EXECUTE_READWRITE 0x40u
#define PAGE_EXECUTE_WRITECOPY 0x80u
#define PAGE_GUARD 0x100u
#define PAGE_ANY_READ 0xEEu

/* ---- the build and its addresses (RVAs of build 1794606036 = Xbox Series 1.0.2.1) ------------------------------ */
#define GAME_BUILD 1794606036u
#define IMAGE_SIZE 0x0B06D000u
#define MONEY_ITEM 0x7C407083u /* joaat("currency_cash"): the item's type */
static const uint32_t kBucketHash[2] = {0x96F2DE61u, 0x545AA73Au}; /* wallet (pocket cash), bank (BuckMe first) */
#define QTY_OFF 0x18u
#define DEF_OFF 0x38u
#define DEF_HASH_OFF 0x08u
#define INFO_RVA 0x0AB56E38u /* the local player's physical entity; +0x9C is its ped handle */
#define PED_HANDLE_OFF 0x9Cu
#define ENTITY_FROM_HANDLE_RVA 0x050AB0D0u
#define BANK_RVA 0x00B7C910u
#define STASH_RVA 0x00B7C990u
#define CASH_RVA 0x00B7C9E0u
#define TOTAL_RVA 0x00B7CA30u
#define READY_RVA 0x00129270u
#define CURRENCY_DEF_RVA 0x03338D40u
#define FOR_EACH_RVA 0x02EB7360u
#define ITEM_LOOKUP_RVA 0x02EB6CA0u
#define COPY16_RVA 0x008D04C0u
#define NOOP_RVA 0x00004380u
#define HUD_RVA 0x00B7CA60u
/* paying a character through the game's transaction call */
#define PED_ENTITY_RVA 0x0526E340u
#define INVENTORY_CASH_RVA 0x00B7CA10u
#define PAY_RVA 0x011FC930u
#define NO_TRANSACTION_RVA 0x0AB3CD80u
#define QUERY_OFF 0x198u
#define PAY_REASON 0xBC9403C8u
#define MAX_CASH 2000000000LL

typedef struct { uint32_t rva; uint8_t b[12]; } Sig;
static const Sig kSigs[] = {
    {HUD_RVA, {0x48, 0x83, 0xEC, 0x48, 0x48, 0x8D, 0x44, 0x24, 0x40, 0x4C, 0x8D, 0x5C}},
    {BANK_RVA, {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x1D, 0xA5, 0xFD, 0x09, 0x48}},
    {STASH_RVA, {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x9D, 0xA4, 0xFD, 0x09, 0x48}},
    {CASH_RVA, {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x4D, 0xA4, 0xFD, 0x09, 0x48}},
    {TOTAL_RVA, {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0xFD, 0xA3, 0xFD, 0x09, 0x48}},
    {READY_RVA, {0x48, 0x89, 0xD0, 0x48, 0x85, 0xD2, 0x74, 0x0A, 0x89, 0xCA, 0x48, 0x89}},
    {CURRENCY_DEF_RVA, {0x56, 0x48, 0x8B, 0x05, 0x58, 0xE8, 0x87, 0x07, 0x48, 0x85, 0xC0, 0x74}},
    {FOR_EACH_RVA, {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0xF8, 0x00, 0x00, 0x00}},
    {ITEM_LOOKUP_RVA, {0x56, 0x57, 0x66, 0x85, 0xD2, 0x74, 0x6D, 0x0F, 0xB7, 0xD2, 0xC1, 0xE2}},
    {COPY16_RVA, {0x48, 0x85, 0xC9, 0x74, 0x08, 0xC5, 0xF8, 0x10, 0x02, 0xC5, 0xF8, 0x11}},
    {NOOP_RVA, {0xC3, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC}},
    {ENTITY_FROM_HANDLE_RVA, {0x48, 0x83, 0xEC, 0x28, 0xE8, 0x17, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0}},
};
static const Sig kPaySigs[] = {
    {PED_ENTITY_RVA, {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x86, 0x8F, 0x1C, 0xFB, 0x48, 0x85}},
    {INVENTORY_CASH_RVA, {0x48, 0x85, 0xC9, 0x74, 0x10, 0xBA, 0x83, 0x70, 0x40, 0x7C, 0x41, 0xB8}},
    {PAY_RVA, {0x4D, 0x85, 0xC9, 0x0F, 0x8F, 0xA7, 0x7E, 0xCC, 0x01, 0x8B, 0x05, 0x41}},
};

typedef int64_t (*BalanceFn)(void);
typedef uint32_t (*ReadyFn)(uint32_t id, uint64_t storage);
typedef void* (*CurrencyDefFn)(uint32_t hash);
typedef void (*ForEachFn)(uint64_t owner, void* definition, void* callback);
typedef uint64_t (*ItemLookupFn)(uint64_t items, uint16_t count, uint32_t type, uint32_t variant);
typedef void (*HudFn)(int64_t total, int64_t cash, int64_t stash, int64_t bank);
typedef uint64_t (*EntityFn)(uint32_t handle);
typedef uint64_t (*PedEntityFn)(const void* ref16);
typedef int64_t (*InventoryCashFn)(uint64_t inventory);
typedef void (*PayFn)(uint64_t query, uint32_t* transaction, uint32_t item, int64_t amount, uint32_t reason, const uint8_t* flags);

/* The game's in-place callback object: a 0x50-byte buffer whose payload starts at the first 16-byte boundary, then
 * invoke / copy / destroy pointers. invoke(payload, element, variant) returns nonzero to keep going. */
typedef struct __declspec(align(16)) {
    void* payload[10];
    void* invoke;
    void* copy;
    void* destroy;
} Callback;
_Static_assert(offsetof(Callback, invoke) == 0x50, "callback layout");
_Static_assert(offsetof(Callback, destroy) == 0x60, "callback layout");

typedef struct {
    ItemLookupFn lookup;
    uint32_t count;
    uint64_t items[8];
} Scan;

typedef struct { uint64_t inventory, storage, query; uint32_t id; } Purse;

static uint64_t g_base;
static int g_state;    /* 0 not checked, 1 usable, -1 not usable */
static int g_payState; /* the same for the transaction call */
static int g_faulted;
static const char* g_why = "";

static int same_bytes(const uint8_t* a, const uint8_t* b, size_t n) {
    for (size_t i = 0; i < n; ++i)
        if (a[i] != b[i]) return 0;
    return 1;
}

static int region_ok(uint64_t p, size_t n, uint32_t want) {
    if (p < 0x10000u || p + n < p) return 0;
    for (uint64_t q = p & ~0xFFFull; q < p + n; q += 0x1000u) {
        VjbMemoryInfo mi;
        if (!VirtualQuery((const void*)(uintptr_t)q, &mi, sizeof(mi)) || mi.State != MEM_COMMIT ||
            (mi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || !(mi.Protect & want))
            return 0;
    }
    return 1;
}
static int readable(uint64_t p, size_t n) { return region_ok(p, n, PAGE_ANY_READ); }
static int writable(uint64_t p, size_t n) {
    return region_ok(p, n, PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY);
}

/* A copy from game memory, guarded twice: the pages are asked first, and a fault anyway is caught. */
static __declspec(noinline) int peek(uint64_t p, void* out, size_t n) {
    if (!readable(p, n)) return 0;
    __try {
        for (size_t i = 0; i < n; ++i) ((uint8_t*)out)[i] = ((const volatile uint8_t*)(uintptr_t)p)[i];
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static int sigs_match(const Sig* sigs, size_t count) {
    for (size_t i = 0; i < count; ++i) {
        uint8_t now[12];
        if (!peek(g_base + sigs[i].rva, now, 12) || !same_bytes(now, sigs[i].b, 12)) return 0;
    }
    return 1;
}

int vjb_check(uint64_t base, const char** why) {
    if (g_faulted) {
        if (why) *why = "switched off after a fault in the game's code";
        return 0;
    }
    if (g_state) {
        if (why) *why = g_why;
        return g_state > 0;
    }
    g_state = -1;
    g_base = base;
    uint32_t pe = 0, stamp = 0, size = 0;
    if (!g_base || !peek(g_base + 0x3C, &pe, 4) || pe < 0x40 || pe > 0x1000 || !peek(g_base + pe + 8, &stamp, 4) ||
        !peek(g_base + pe + 0x18 + 0x38, &size, 4)) {
        g_why = "the game image can't be read";
    } else if (stamp != GAME_BUILD || size != IMAGE_SIZE) {
        g_why = "needs GTA VI Xbox Series 1.0.2.1 (another game build is running)";
    } else if (!sigs_match(kSigs, sizeof(kSigs) / sizeof(kSigs[0]))) {
        g_why = "the game's money code isn't the expected one";
    } else {
        g_state = 1;
        g_why = "";
    }
    if (why) *why = g_why;
    return g_state > 0;
}

int vjb_credit_supported(void) {
    if (g_faulted || g_state <= 0) return 0;
    if (!g_payState) g_payState = sigs_match(kPaySigs, sizeof(kPaySigs) / sizeof(kPaySigs[0])) ? 1 : -1;
    return g_payState > 0;
}

/* ---- guarded calls into the game -------------------------------------------------------------------------------- */
static __declspec(noinline) int guarded_balance(uint32_t rva, int64_t* out) {
    __try {
        *out = ((BalanceFn)(uintptr_t)(g_base + rva))();
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static __declspec(noinline) int guarded_hud(int64_t total, int64_t cash, int64_t stash, int64_t bank) {
    __try {
        ((HudFn)(uintptr_t)(g_base + HUD_RVA))(total, cash, stash, bank);
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static __declspec(noinline) int guarded_ped(uint64_t* out) {
    *out = 0;
    __try {
        const uint64_t info = *(const volatile uint64_t*)(uintptr_t)(g_base + INFO_RVA);
        if (!info) return 0;
        const uint32_t handle = *(const volatile uint32_t*)(uintptr_t)(info + PED_HANDLE_OFF);
        if (!handle) return 0;
        *out = ((EntityFn)(uintptr_t)(g_base + ENTITY_FROM_HANDLE_RVA))(handle);
        return *out != 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *out = 0;
        return 0;
    }
}

/* Called by the game for each element of the money container: the cash items in it. */
static uint32_t collect_item(void* payload, uint64_t element, uint32_t variant) {
    Scan* scan = *(Scan**)payload;
    const uint64_t list = *(const uint64_t*)(uintptr_t)(element + 0x08);
    const uint16_t count = *(const uint16_t*)(uintptr_t)(element + 0x10);
    const uint64_t item = scan->lookup(list, count, MONEY_ITEM, variant);
    if (item && scan->count < 8) scan->items[scan->count++] = item;
    return 1;
}

/* 0 ok, 1 inventory not ready, 2 container unknown, 3 fault */
static __declspec(noinline) int guarded_collect(uint64_t ped, uint32_t bucketHash, Scan* scan) {
    __try {
        const uint32_t id = *(const volatile uint32_t*)(uintptr_t)(ped + 0x0C);
        const uint64_t storage = *(const volatile uint64_t*)(uintptr_t)(ped + 0x10);
        if (!((ReadyFn)(uintptr_t)(g_base + READY_RVA))(id, storage)) return 1;
        void* def = ((CurrencyDefFn)(uintptr_t)(g_base + CURRENCY_DEF_RVA))(bucketHash);
        if (!def) return 2;
        Callback cb;
        for (int i = 0; i < 10; ++i) cb.payload[i] = 0;
        cb.payload[0] = scan;
        cb.invoke = (void*)&collect_item;
        cb.copy = (void*)(uintptr_t)(g_base + COPY16_RVA);
        cb.destroy = (void*)(uintptr_t)(g_base + NOOP_RVA);
        ((ForEachFn)(uintptr_t)(g_base + FOR_EACH_RVA))(ped, def, &cb);
        return 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 3;
    }
}

static __declspec(noinline) int guarded_write64(uint64_t address, int64_t value) {
    __try {
        *(volatile int64_t*)(uintptr_t)address = value;
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static __declspec(noinline) int guarded_purse(const uint64_t ref[2], Purse* out) {
    __declspec(align(16)) uint64_t r[2];
    r[0] = ref[0];
    r[1] = ref[1];
    out->inventory = out->storage = out->query = 0;
    out->id = 0;
    __try {
        const uint64_t entity = ((PedEntityFn)(uintptr_t)(g_base + PED_ENTITY_RVA))(r);
        if (!entity) return 1;
        const uint32_t handle = *(const volatile uint32_t*)(uintptr_t)(entity + PED_HANDLE_OFF);
        if (!handle) return 1;
        const uint64_t inv = ((EntityFn)(uintptr_t)(g_base + ENTITY_FROM_HANDLE_RVA))(handle);
        if (!inv) return 1;
        out->inventory = inv;
        out->id = *(const volatile uint32_t*)(uintptr_t)(inv + 0x0C);
        out->storage = *(const volatile uint64_t*)(uintptr_t)(inv + 0x10);
        out->query = *(const volatile uint64_t*)(uintptr_t)(inv + QUERY_OFF);
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        out->inventory = out->storage = out->query = 0;
        return 0;
    }
}

static __declspec(noinline) int guarded_inventory_cash(uint64_t inventory, int64_t* out) {
    __try {
        *out = ((InventoryCashFn)(uintptr_t)(g_base + INVENTORY_CASH_RVA))(inventory);
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

/* 0 taken, 1 inventory not ready, 2 refused (no transaction made), 3 fault */
static __declspec(noinline) int guarded_pay(const Purse* p, int64_t amount) {
    __try {
        if (!((ReadyFn)(uintptr_t)(g_base + READY_RVA))(p->id, p->storage)) return 1;
        const uint32_t none = *(const volatile uint32_t*)(uintptr_t)(g_base + NO_TRANSACTION_RVA);
        uint32_t transaction = none;
        const uint8_t flags = 0;
        ((PayFn)(uintptr_t)(g_base + PAY_RVA))(p->query, &transaction, MONEY_ITEM, amount, PAY_REASON, &flags);
        return transaction != none ? 0 : 2;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 3;
    }
}

static int faulted(void) {
    g_faulted = 1;
    return VJB_FAULTED;
}

/* ---- the API ----------------------------------------------------------------------------------------------------- */
int vjb_balances(int64_t out[4]) {
    static const uint32_t rvas[4] = {CASH_RVA, BANK_RVA, STASH_RVA, TOTAL_RVA};
    if (g_faulted) return VJB_FAULTED;
    if (g_state <= 0) return VJB_UNSUPPORTED;
    uint64_t ped = 0;
    if (!guarded_ped(&ped)) return VJB_NOPLAYER;
    for (int i = 0; i < 4; ++i) {
        out[i] = 0;
        if (!guarded_balance(rvas[i], &out[i])) return faulted();
    }
    return VJB_OK;
}

int vjb_add(int bucket, int64_t amount, int64_t* beforeOut, int64_t* afterOut) {
    if (g_faulted) return VJB_FAULTED;
    if (g_state <= 0) return VJB_UNSUPPORTED;
    if (bucket != VJB_WALLET && bucket != VJB_BANK) return VJB_INVALID;
    if (amount < 1) return VJB_INVALID; /* never ask for 0: the game may delete an emptied item */
    const int isWallet = bucket == VJB_WALLET;
    const int64_t limit = isWallet ? VJB_WALLET_CAP : VJB_BANK_CAP;

    uint64_t ped = 0;
    if (!guarded_ped(&ped)) return VJB_NOPLAYER;
    Scan scan;
    scan.lookup = (ItemLookupFn)(uintptr_t)(g_base + ITEM_LOOKUP_RVA);
    scan.count = 0;
    const int walked = guarded_collect(ped, kBucketHash[bucket], &scan);
    if (walked == 3) return faulted();
    if (walked != 0) return VJB_NOTREADY;
    if (scan.count == 0) return VJB_NOCASHITEM;

    /* every stack must be what we think it is before a byte is written */
    int64_t q[8] = {0};
    for (uint32_t k = 0; k < scan.count; ++k) {
        uint64_t def = 0;
        uint32_t type = 0;
        if (!peek(scan.items[k] + DEF_OFF, &def, 8) || !def || !peek(def + DEF_HASH_OFF, &type, 4) || type != MONEY_ITEM ||
            !peek(scan.items[k] + QTY_OFF, &q[k], 8) || q[k] < 0 || q[k] > 1000000000000LL)
            return VJB_INVALID;
    }
    int64_t now = q[0];
    if (isWallet ? !guarded_balance(CASH_RVA, &now) : !guarded_balance(BANK_RVA, &now)) return faulted();
    if (beforeOut) *beforeOut = now;
    if (afterOut) *afterOut = now;
    if (now >= limit) return VJB_ATLIMIT;
    int64_t target = now + amount;
    if (target > limit) target = limit;
    const int64_t newQty = q[0] + (target - now);
    if (newQty < 1) return VJB_INVALID;
    if (!writable(scan.items[0] + QTY_OFF, 8) || !guarded_write64(scan.items[0] + QTY_OFF, newQty)) return faulted();

    int64_t cash = 0, bank = 0, stash = 0, total = 0;
    if (guarded_balance(CASH_RVA, &cash) && guarded_balance(BANK_RVA, &bank) && guarded_balance(STASH_RVA, &stash) &&
        guarded_balance(TOTAL_RVA, &total)) {
        if (afterOut) *afterOut = isWallet ? cash : bank;
        /* Kerosene: the HUD's "wallet updated" message only for pocket cash; after a bank change it made the screens
         * show about double while the game's getters read it right, so the bank is left to the game. */
        if (isWallet) guarded_hud(total, cash, stash, bank);
    }
    return VJB_OK;
}

int vjb_credit(const uint64_t ref[2], int64_t amount, int64_t* paidOut, int64_t* beforeOut, int64_t* afterOut,
               void (*wait)(uint32_t ms)) {
    if (paidOut) *paidOut = 0;
    if (g_faulted) return VJB_FAULTED;
    if (!vjb_credit_supported()) return VJB_UNSUPPORTED;
    if (amount < 1) return VJB_INVALID;
    Purse p;
    if (!guarded_purse(ref, &p)) return faulted();
    if (!p.inventory || !readable(p.query, 8)) return VJB_NOOWNWALLET;
    int64_t before = 0;
    if (!guarded_inventory_cash(p.inventory, &before)) return faulted();
    if (before < 0 || before > MAX_CASH) return VJB_INVALID;
    if (beforeOut) *beforeOut = before;
    if (afterOut) *afterOut = before;
    if (before >= VJB_WALLET_CAP) return VJB_ATLIMIT;
    const int64_t pay = amount < VJB_WALLET_CAP - before ? amount : VJB_WALLET_CAP - before;
    const int paid = guarded_pay(&p, pay);
    if (paid == 3) return faulted();
    if (paid == 1) return VJB_NOTREADY;
    if (paid == 2) return VJB_REFUSED;
    if (paidOut) *paidOut = pay;
    /* the game books it on its own time: wait up to 1.5 s for this inventory's cash to go up */
    for (int i = 0; i < 15; ++i) {
        if (wait) wait(100);
        Purse now;
        int64_t v = 0;
        if (!guarded_purse(ref, &now)) return faulted();
        if (now.inventory != p.inventory) return VJB_UNCONFIRMED;
        if (!guarded_inventory_cash(now.inventory, &v)) return faulted();
        if (v > before && v <= MAX_CASH) {
            if (afterOut) *afterOut = v;
            int64_t cash = 0, bank = 0, stash = 0, total = 0;
            if (guarded_balance(CASH_RVA, &cash) && guarded_balance(BANK_RVA, &bank) &&
                guarded_balance(STASH_RVA, &stash) && guarded_balance(TOTAL_RVA, &total))
                guarded_hud(total, cash, stash, bank);
            return VJB_OK;
        }
    }
    return VJB_UNCONFIRMED;
}
