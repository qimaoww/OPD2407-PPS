/*
 * opd2407_pps_cpa.c - Non-persistent, zero-flash runtime CPA PPS enabler
 * & safe charging boost (COOL_DOWN=0 + LED_ON_VOTER filter) for OPD2407.
 *
 * Offsets are verified per-kernel by disassembling stock oplus_chg_v2.ko and
 * injected at compile time via -DCPA_* and -DOPLUS_* macros (defaults = C.22).
 *
 * Safety design:
 *  - Default dry_run=1: strictly read-only audit of struct oplus_cpa & votable kCFI.
 *  - Default pps_max_w=33 (hard-clamped to [18, 55]), boost=0 (stock thermal/screen).
 *  - Verifies exact pointer cross-check, region_id=0x97, stock bitmasks,
 *    stock 5-entry protocol table, empty slot [5], and idle/BC1.2 state
 *    before writing a single byte.
 *  - Boost mode dynamically verifies kCFI pre-words of find_votable/vote/
 *    votable_add_check_func before invoking them; ONLY overrides COOL_DOWN=0
 *    and blocks LED_ON_VOTER on PPS_CURR. All hardware battery protections
 *    (BATT_TEMP_VOTER, BTB_TEMP_OVER_VOTER, IBAT_OVER_VOTER, LIMIT_FCL_VOTER,
 *    STEP_VOTER) remain 100% untouched.
 *  - Cleanly restores original CPA bytes, revokes COOL_DOWN vote, and safely
 *    unlinks & frees the check_func node under check_lock on rmmod.
 */

typedef unsigned char      u8;
typedef signed char        s8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef signed int         s32;
typedef unsigned long long u64;

#define NULL ((void *)0)
#define EPERM  1
#define EINVAL 22
#define ENODEV 19
#define EBUSY  16

#define CHG_PROTOCOL_INVALID (-1)
#define CHG_PROTOCOL_BC12    0
#define CHG_PROTOCOL_PD      1
#define CHG_PROTOCOL_PPS     2
#define CHG_PROTOCOL_VOOC    3
#define CHG_PROTOCOL_UFCS    4
#define CHG_PROTOCOL_QC      5
#define CHG_PROTOCOL_MAX     6

/* Verified platform_device offsets (identical across all 12 OPD2407 kernels) */
#define PDEV_DEV_OFF             0x010
#define PDEV_DRVDATA_OFF         0x0a8
#define CPA_DEV_OFF              0x000

/* Verified struct votable check_list / check_lock offsets (0x330/0x340 on COS15/16, 0x550/0x560 on COS17) & kCFI */
#ifndef VOTABLE_CHECK_LIST_OFF
#define VOTABLE_CHECK_LIST_OFF   0x330
#endif
#ifndef VOTABLE_CHECK_LOCK_OFF
#define VOTABLE_CHECK_LOCK_OFF   0x340
#endif
#define KCFI_FIND_VOTABLE        0x5f24bcacU
#define KCFI_VOTE                0xef4879dbU
#define KCFI_ADD_CHECK_FUNC      0x23b37acbU

/* Per-kernel verified struct oplus_cpa offsets (defaults = C.22 6.1.157) */
#ifndef CPA_CURR_PROTO_OFF
#define CPA_CURR_PROTO_OFF       0x308
#endif
#ifndef CPA_DISABLE_MASK_OFF
#define CPA_DISABLE_MASK_OFF     0x310
#endif
#ifndef CPA_DEFAULT_PROTO_OFF
#define CPA_DEFAULT_PROTO_OFF    0x318
#endif
#ifndef CPA_READY_PROTO_OFF
#define CPA_READY_PROTO_OFF      0x320
#endif
#ifndef CPA_SUPPORTED_PROTO_OFF
#define CPA_SUPPORTED_PROTO_OFF  0x328
#endif
#ifndef CPA_PRIO_TABLE_OFF
#define CPA_PRIO_TABLE_OFF       0x32c
#endif
#ifndef CPA_PRIO_STRIDE
#define CPA_PRIO_STRIDE          0x010
#endif
#ifndef CPA_REQUEST_LOCK_OFF
#define CPA_REQUEST_LOCK_OFF     0x3c0
#endif
#ifndef CPA_REGION_ID_OFF
#define CPA_REGION_ID_OFF        0x420
#endif

/* Per-kernel verified .text offsets inside oplus_chg_v2.ko (defaults = C.22 6.1.157) */
#ifndef OPLUS_ANCHOR_OFF
#define OPLUS_ANCHOR_OFF         0x1cefa4
#endif
#ifndef OPLUS_FIND_VOTABLE_OFF
#define OPLUS_FIND_VOTABLE_OFF   0x68b4
#endif
#ifndef OPLUS_VOTE_OFF
#define OPLUS_VOTE_OFF           0x6094
#endif
#ifndef OPLUS_ADD_CHECK_OFF
#define OPLUS_ADD_CHECK_OFF      0x6e24
#endif

#define KERN_INFO "\001" "6"
#define KERN_ERR  "\001" "3"

#if CPA_PRIO_STRIDE == 0x0c
struct cpa_prio_entry {
    s32 type;
    s32 power_mw;
    s32 max_power_mw;
};
#elif CPA_PRIO_STRIDE == 0x10
struct cpa_prio_entry {
    s32 type;
    s32 power_mw;
    s32 max_power_mw;
    s32 dyn_max_power_mw;
};
#else
#error "Unsupported CPA_PRIO_STRIDE (expected 0x0c or 0x10)"
#endif

_Static_assert(sizeof(struct cpa_prio_entry) == CPA_PRIO_STRIDE, "cpa_prio_entry size mismatch");

struct raw_list_head {
    struct raw_list_head *next;
    struct raw_list_head *prev;
};

struct votable_check_node {
    struct raw_list_head list;
    void *func;
};

/* Kernel & oplus_chg_v2 exported APIs (CRCs verified identical across all 12 kernels) */
extern void *of_find_node_opts_by_path(const char *path, const char **opts);
extern void *of_find_device_by_node(void *np);
extern void  put_device(void *dev);
extern void  mutex_lock(void *lock);
extern void  mutex_unlock(void *lock);
extern int   _printk(const char *fmt, ...);
extern void  kfree(const void *objp);
extern int   oplus_is_vooc_project(void);

/* kCFI-prefixed check_func trampoline defined in entry_kcfi.S */
extern int pps_boost_check_trampoline(void *votable, void *data,
                                      const char *client_str, int state,
                                      int val, int step);

typedef void *(*find_votable_t)(const char *name);
typedef int   (*vote_t)(void *votable, const char *client_str, int state, int val, int step);
typedef int   (*add_check_func_t)(void *votable, void *func);

/* Module parameters (exposed via __param in module_meta.c) */
int dry_run       = 1;
int pps_max_w     = 33;
int boost         = 0;
int boost_active  = 0;
int led_filter_ok = 0;

/* Saved state for clean rmmod restore */
static int                   g_patched = 0;
static u8                   *g_cpa = NULL;
static u32                   g_orig_supported = 0;
static u32                   g_orig_default = 0;
static struct cpa_prio_entry g_orig_table[CHG_PROTOCOL_MAX];

/* Saved votable state for clean boost teardown */
static find_votable_t        g_find_votable = NULL;
static vote_t                g_vote = NULL;
static add_check_func_t      g_add_check_func = NULL;
static u8                   *g_cool_down_v = NULL;
static u8                   *g_pps_curr_v = NULL;

static int my_streq(const char *a, const char *b)
{
    if (!a || !b)
        return 0;
    while (*a && *b) {
        if (*a != *b)
            return 0;
        a++;
        b++;
    }
    return *a == *b;
}

/*
 * Official oplus_votable check callback invoked via pps_boost_check_trampoline
 * (kCFI 0xffebab9e). Runs under votable->check_lock; must NOT call vote().
 */
int pps_boost_curr_filter(void *votable, void *data, const char *client_str,
                          int state, int val, int step)
{
    (void)votable;
    (void)data;
    (void)val;
    (void)step;

    if (!boost)
        return 0;

    if (state && my_streq(client_str, "LED_ON_VOTER"))
        return -EPERM;

    return 0;
}

static int resolve_votable_apis(void)
{
    u8 *anchor = (u8 *)(void *)oplus_is_vooc_project;
    u8 *text_base;
    u8 *p_find, *p_vote, *p_add;
    u32 h_find, h_vote, h_add;

    if (!anchor)
        return -ENODEV;

    text_base = anchor - OPLUS_ANCHOR_OFF;
    p_find = text_base + OPLUS_FIND_VOTABLE_OFF;
    p_vote = text_base + OPLUS_VOTE_OFF;
    p_add  = text_base + OPLUS_ADD_CHECK_OFF;

    h_find = *(u32 *)(p_find - 4);
    h_vote = *(u32 *)(p_vote - 4);
    h_add  = *(u32 *)(p_add  - 4);

    if (h_find != KCFI_FIND_VOTABLE ||
        h_vote != KCFI_VOTE ||
        h_add  != KCFI_ADD_CHECK_FUNC) {
        _printk(KERN_ERR "opd2407_pps_cpa: votable kCFI mismatch (0x%x/0x%x/0x%x), boost skipped\n",
                h_find, h_vote, h_add);
        return -EINVAL;
    }

    g_find_votable   = (find_votable_t)(void *)p_find;
    g_vote           = (vote_t)(void *)p_vote;
    g_add_check_func = (add_check_func_t)(void *)p_add;
    return 0;
}

static void boost_setup(void)
{
    int rc;

    if (resolve_votable_apis() != 0)
        return;

    /* Always register the LED_ON_VOTER filter hook (inactive when boost==0) so live param flips work */
    g_pps_curr_v = (u8 *)g_find_votable("PPS_CURR");
    if (g_pps_curr_v) {
        rc = g_add_check_func(g_pps_curr_v, (void *)pps_boost_check_trampoline);
        if (rc == 0) {
            led_filter_ok = 1;
            if (boost)
                g_vote(g_pps_curr_v, "LED_ON_VOTER", 0, 0, 0);
        } else {
            _printk(KERN_ERR "opd2407_pps_cpa: votable_add_check_func failed (%d)\n", rc);
        }
    }

    if (boost) {
        g_cool_down_v = (u8 *)g_find_votable("COOL_DOWN");
        if (g_cool_down_v) {
            rc = g_vote(g_cool_down_v, "PPS_BOOST_VOTER", 1, 0, 0);
            if (rc == 0) {
                boost_active = 1;
            } else {
                _printk(KERN_ERR "opd2407_pps_cpa: COOL_DOWN vote failed (%d)\n", rc);
            }
        }
        _printk(KERN_INFO "opd2407_pps_cpa: boost enabled (cool_down=%d led_filter=%d)\n",
                boost_active, led_filter_ok);
    }
}

static void boost_teardown(void)
{
    if (led_filter_ok && g_pps_curr_v) {
        struct raw_list_head *head =
            (struct raw_list_head *)(g_pps_curr_v + VOTABLE_CHECK_LIST_OFF);
        struct raw_list_head *cur;
        int guard = 0;

        mutex_lock(g_pps_curr_v + VOTABLE_CHECK_LOCK_OFF);
        cur = head->next;
        while (cur && cur != head && guard++ < 64) {
            struct votable_check_node *node = (struct votable_check_node *)cur;
            struct raw_list_head *next = cur->next;
            if (node->func == (void *)pps_boost_check_trampoline) {
                cur->prev->next = next;
                next->prev = cur->prev;
                node->func = NULL;
                kfree(node);
                break;
            }
            cur = next;
        }
        mutex_unlock(g_pps_curr_v + VOTABLE_CHECK_LOCK_OFF);
        led_filter_ok = 0;
    }

    if (boost_active && g_cool_down_v && g_vote) {
        g_vote(g_cool_down_v, "PPS_BOOST_VOTER", 0, 0, 0);
        boost_active = 0;
    }

    g_cool_down_v = NULL;
    g_pps_curr_v  = NULL;
}

static u8 *locate_cpa(void **out_dev)
{
    void *np;
    u8 *pdev;
    u8 *dev_ptr;
    u8 *cpa;

    np = of_find_node_opts_by_path("/soc/oplus,cpa", NULL);
    if (!np) {
        _printk(KERN_ERR "opd2407_pps_cpa: /soc/oplus,cpa node not found\n");
        return NULL;
    }

    pdev = (u8 *)of_find_device_by_node(np);
    if (!pdev) {
        _printk(KERN_ERR "opd2407_pps_cpa: platform_device not found\n");
        return NULL;
    }

    dev_ptr = pdev + PDEV_DEV_OFF;
    cpa = *(u8 **)(pdev + PDEV_DRVDATA_OFF);
    if (!cpa) {
        _printk(KERN_ERR "opd2407_pps_cpa: drvdata is NULL\n");
        put_device(dev_ptr);
        return NULL;
    }

    if (*(void **)(cpa + CPA_DEV_OFF) != (void *)dev_ptr) {
        _printk(KERN_ERR "opd2407_pps_cpa: cpa->dev mismatch (%px != %px), aborting\n",
                *(void **)(cpa + CPA_DEV_OFF), (void *)dev_ptr);
        put_device(dev_ptr);
        return NULL;
    }

    *out_dev = dev_ptr;
    return cpa;
}

static void dump_cpa_state(const char *tag, u8 *cpa)
{
    int i;
    s32 curr    = *(s32 *)(cpa + CPA_CURR_PROTO_OFF);
    u64 dis     = *(u64 *)(cpa + CPA_DISABLE_MASK_OFF);
    u32 def     = *(u32 *)(cpa + CPA_DEFAULT_PROTO_OFF);
    u64 rdy     = *(u64 *)(cpa + CPA_READY_PROTO_OFF);
    u32 sup     = *(u32 *)(cpa + CPA_SUPPORTED_PROTO_OFF);
    u8  region  = *(u8  *)(cpa + CPA_REGION_ID_OFF);

    _printk(KERN_INFO "opd2407_pps_cpa: [%s] cpa=%px region=0x%02x curr=%d sup=0x%x def=0x%x rdy=0x%llx dis=0x%llx\n",
            tag, cpa, (unsigned int)region, curr, sup, def, rdy, dis);

    for (i = 0; i < CHG_PROTOCOL_MAX; i++) {
        struct cpa_prio_entry *e =
            (struct cpa_prio_entry *)(cpa + CPA_PRIO_TABLE_OFF + i * CPA_PRIO_STRIDE);
#if CPA_PRIO_STRIDE == 0x10
        _printk(KERN_INFO "opd2407_pps_cpa: [%s] slot[%d]: type=%d power_mw=%d max_mw=%d dyn_max_mw=%d\n",
                tag, i, e->type, e->power_mw, e->max_power_mw, e->dyn_max_power_mw);
#else
        _printk(KERN_INFO "opd2407_pps_cpa: [%s] slot[%d]: type=%d power_mw=%d max_mw=%d\n",
                tag, i, e->type, e->power_mw, e->max_power_mw);
#endif
    }
}

int opd2407_pps_cpa_init(void)
{
    void *dev_ptr = NULL;
    u8 *cpa;
    s32 curr;
    u32 sup, def;
    u64 rdy;
    u8 region;
    struct cpa_prio_entry *tbl;
    int mw;

    _printk(KERN_INFO "opd2407_pps_cpa: init (dry_run=%d pps_max_w=%d boost=%d stride=0x%x)\n",
            dry_run, pps_max_w, boost, (unsigned int)CPA_PRIO_STRIDE);

    cpa = locate_cpa(&dev_ptr);
    if (!cpa)
        return -ENODEV;

    mutex_lock(cpa + CPA_REQUEST_LOCK_OFF);

    dump_cpa_state("before", cpa);

    if (dry_run != 0) {
        int vrc = resolve_votable_apis();
        _printk(KERN_INFO "opd2407_pps_cpa: dry_run=1, read-only check done (votable_kcfi=%s)\n",
                vrc == 0 ? "OK" : "ERR");
        mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
        put_device(dev_ptr);
        return 0;
    }

    if (pps_max_w < 18 || pps_max_w > 55) {
        _printk(KERN_ERR "opd2407_pps_cpa: pps_max_w=%d out of safe range [18..55]\n",
                pps_max_w);
        mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
        put_device(dev_ptr);
        return -EINVAL;
    }

    curr   = *(s32 *)(cpa + CPA_CURR_PROTO_OFF);
    def    = *(u32 *)(cpa + CPA_DEFAULT_PROTO_OFF);
    rdy    = *(u64 *)(cpa + CPA_READY_PROTO_OFF);
    sup    = *(u32 *)(cpa + CPA_SUPPORTED_PROTO_OFF);
    region = *(u8  *)(cpa + CPA_REGION_ID_OFF);
    tbl    = (struct cpa_prio_entry *)(cpa + CPA_PRIO_TABLE_OFF);

    /* Strict fingerprint verification before touching a single byte */
    /* COS15/16 stock order: UFCS, PD, VOOC, QC, BC12; COS17 stock order: UFCS, VOOC, PD, QC, BC12 */
    int order_cos15_16 = (tbl[1].type == CHG_PROTOCOL_PD && tbl[2].type == CHG_PROTOCOL_VOOC);
    int order_cos17    = (tbl[1].type == CHG_PROTOCOL_VOOC && tbl[2].type == CHG_PROTOCOL_PD);
    if (region != 0x97 ||
        sup != 0x3b ||
        def != 0x1b ||
        (rdy & (1ULL << CHG_PROTOCOL_PPS)) == 0 ||
        tbl[0].type != CHG_PROTOCOL_UFCS ||
        !(order_cos15_16 || order_cos17) ||
        tbl[3].type != CHG_PROTOCOL_QC ||
        tbl[4].type != CHG_PROTOCOL_BC12 ||
        tbl[5].type != CHG_PROTOCOL_INVALID) {
        _printk(KERN_ERR "opd2407_pps_cpa: fingerprint mismatch, refusing to patch!\n");
        mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
        put_device(dev_ptr);
        return -EINVAL;
    }

    if (curr != CHG_PROTOCOL_INVALID && curr != CHG_PROTOCOL_BC12) {
        _printk(KERN_ERR "opd2407_pps_cpa: active fast charge protocol (%d), unplug fast charger first\n",
                curr);
        mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
        put_device(dev_ptr);
        return -EBUSY;
    }

    mw = pps_max_w * 1000;

    g_orig_supported = sup;
    g_orig_default   = def;
    for (int i = 0; i < CHG_PROTOCOL_MAX; i++)
        g_orig_table[i] = tbl[i];

    /* Priority order: PPS -> UFCS -> VOOC -> PD -> QC -> BC1.2 */
    tbl[0].type             = CHG_PROTOCOL_PPS;
    tbl[0].power_mw         = 0;
    tbl[0].max_power_mw     = mw;
#if CPA_PRIO_STRIDE == 0x10
    tbl[0].dyn_max_power_mw = mw;
#endif

    tbl[1] = g_orig_table[0];                                  /* UFCS 33W */
    tbl[2] = order_cos17 ? g_orig_table[1] : g_orig_table[2];  /* VOOC 67W */
    tbl[3] = order_cos17 ? g_orig_table[2] : g_orig_table[1];  /* PD   18W */
    tbl[4] = g_orig_table[3];                                  /* QC   18W */
    tbl[5] = g_orig_table[4];                                  /* BC12 10W */

    *(u32 *)(cpa + CPA_SUPPORTED_PROTO_OFF) = sup | (1U << CHG_PROTOCOL_PPS);
    *(u32 *)(cpa + CPA_DEFAULT_PROTO_OFF)   = def | (1U << CHG_PROTOCOL_PPS);

    g_cpa     = cpa;
    g_patched = 1;

    dump_cpa_state("after", cpa);
    _printk(KERN_INFO "opd2407_pps_cpa: PPS enabled in CPA runtime table (max=%d mW)\n", mw);

    mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
    put_device(dev_ptr);

    /* Apply optional safe charging boost (COOL_DOWN=0 + LED_ON_VOTER filter) */
    boost_setup();
    return 0;
}

void opd2407_pps_cpa_exit(void)
{
    void *dev_ptr = NULL;
    u8 *cpa;
    struct cpa_prio_entry *tbl;

    /* Always teardown boost filter & COOL_DOWN vote before unloading code */
    boost_teardown();

    if (!g_patched) {
        _printk(KERN_INFO "opd2407_pps_cpa: exit (no runtime changes to restore)\n");
        return;
    }

    cpa = locate_cpa(&dev_ptr);
    if (!cpa || cpa != g_cpa) {
        _printk(KERN_ERR "opd2407_pps_cpa: exit could not re-verify cpa ptr\n");
        if (dev_ptr)
            put_device(dev_ptr);
        return;
    }

    mutex_lock(cpa + CPA_REQUEST_LOCK_OFF);

    tbl = (struct cpa_prio_entry *)(cpa + CPA_PRIO_TABLE_OFF);
    *(u32 *)(cpa + CPA_SUPPORTED_PROTO_OFF) = g_orig_supported;
    *(u32 *)(cpa + CPA_DEFAULT_PROTO_OFF)   = g_orig_default;
    for (int i = 0; i < CHG_PROTOCOL_MAX; i++)
        tbl[i] = g_orig_table[i];
    g_patched = 0;

    dump_cpa_state("restored", cpa);
    _printk(KERN_INFO "opd2407_pps_cpa: stock CPA runtime table restored\n");

    mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
    put_device(dev_ptr);
}
