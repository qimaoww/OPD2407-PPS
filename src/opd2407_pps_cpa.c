/*
 * opd2407_pps_cpa.c - Non-persistent, zero-flash runtime CPA PPS enabler
 * for OPD2407 (MT6897, ColorOS 15 & ColorOS 16 multi-kernel support).
 *
 * Offsets are verified per-kernel by disassembling stock oplus_chg_v2.ko and
 * injected at compile time via -DCPA_* macros (defaults match C.22 6.1.157).
 *
 * Safety design:
 *  - Default dry_run=1: strictly read-only audit of struct oplus_cpa in memory.
 *  - Default pps_max_w=33 (hard-clamped to [18, 55]).
 *  - Verifies exact pointer cross-check, region_id=0x97, stock bitmasks,
 *    stock 5-entry protocol table, empty slot [5], and idle/BC1.2 state
 *    before writing a single byte.
 *  - Cleanly restores original bytes on rmmod; reboot always returns to stock.
 */

typedef unsigned char      u8;
typedef signed char        s8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef signed int         s32;
typedef unsigned long long u64;

#define NULL ((void *)0)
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

/* Kernel APIs (CRCs verified identical across all 12 OPD2407 kernels) */
extern void *of_find_node_opts_by_path(const char *path, const char **opts);
extern void *of_find_device_by_node(void *np);
extern void  put_device(void *dev);
extern void  mutex_lock(void *lock);
extern void  mutex_unlock(void *lock);
extern int   _printk(const char *fmt, ...);

/* Module parameters (exposed via __param in module_meta.c) */
int dry_run   = 1;
int pps_max_w = 33;

/* Saved state for clean rmmod restore */
static int                   g_patched = 0;
static u8                   *g_cpa = NULL;
static u32                   g_orig_supported = 0;
static u32                   g_orig_default = 0;
static struct cpa_prio_entry g_orig_table[CHG_PROTOCOL_MAX];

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

    _printk(KERN_INFO "opd2407_pps_cpa: init (dry_run=%d pps_max_w=%d stride=0x%x)\n",
            dry_run, pps_max_w, (unsigned int)CPA_PRIO_STRIDE);

    cpa = locate_cpa(&dev_ptr);
    if (!cpa)
        return -ENODEV;

    mutex_lock(cpa + CPA_REQUEST_LOCK_OFF);

    dump_cpa_state("before", cpa);

    if (dry_run != 0) {
        _printk(KERN_INFO "opd2407_pps_cpa: dry_run=1, read-only check done; no memory modified\n");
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
    if (region != 0x97 ||
        sup != 0x3b ||
        def != 0x1b ||
        (rdy & (1ULL << CHG_PROTOCOL_PPS)) == 0 ||
        tbl[0].type != CHG_PROTOCOL_UFCS ||
        tbl[1].type != CHG_PROTOCOL_PD ||
        tbl[2].type != CHG_PROTOCOL_VOOC ||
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

    /*
     * Priority order: PPS -> UFCS -> VOOC -> PD -> QC -> BC1.2
     * Placing PPS before UFCS and PD avoids both the 10s UFCS timeout/hard-reset
     * and PD (power_mw=18000) preempting PPS (initial power_mw=0).
     */
    tbl[0].type             = CHG_PROTOCOL_PPS;
    tbl[0].power_mw         = 0;
    tbl[0].max_power_mw     = mw;
#if CPA_PRIO_STRIDE == 0x10
    tbl[0].dyn_max_power_mw = mw;
#endif

    tbl[1] = g_orig_table[0]; /* UFCS 33W */
    tbl[2] = g_orig_table[2]; /* VOOC 67W */
    tbl[3] = g_orig_table[1]; /* PD   18W */
    tbl[4] = g_orig_table[3]; /* QC   18W */
    tbl[5] = g_orig_table[4]; /* BC12 10W */

    *(u32 *)(cpa + CPA_SUPPORTED_PROTO_OFF) = sup | (1U << CHG_PROTOCOL_PPS);
    *(u32 *)(cpa + CPA_DEFAULT_PROTO_OFF)   = def | (1U << CHG_PROTOCOL_PPS);

    g_cpa     = cpa;
    g_patched = 1;

    dump_cpa_state("after", cpa);
    _printk(KERN_INFO "opd2407_pps_cpa: PPS enabled in CPA runtime table (max=%d mW)\n", mw);

    mutex_unlock(cpa + CPA_REQUEST_LOCK_OFF);
    put_device(dev_ptr);
    return 0;
}

void opd2407_pps_cpa_exit(void)
{
    void *dev_ptr = NULL;
    u8 *cpa;
    struct cpa_prio_entry *tbl;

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
