/*
 * module_meta.c - OPD2407 multi-kernel module metadata
 * Exact struct module (0x440 bytes), struct kernel_param (0x28 bytes),
 * __versions (64-byte modversion_info entries), and .modinfo.
 *
 * Verified identical across all 12 OPD2407 ColorOS 15 & 16 kernels
 * (6.1.75 / 6.1.128 / 6.1.134 / 6.1.157); only VERMAGIC_KVER varies per kernel.
 */

typedef unsigned char      u8;
typedef signed char        s8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef unsigned long long u64;

#define _OPD_STR1(x) #x
#define _OPD_STR(x)  _OPD_STR1(x)
#ifndef VERMAGIC_KVER
#define VERMAGIC_KVER 6.1.157-android14-11-o-ga55e23467c6c
#endif

extern int  init_module(void);
extern void cleanup_module(void);
extern const char param_ops_int[];
extern int dry_run;
extern int pps_max_w;
extern int boost;
extern int boost_active;
extern int led_filter_ok;

/* Exact 0x440-byte struct module matching stock mtk_pd_adapter.ko & oplus_chg_v2.ko */
struct raw_module {
    u8   pad0[0x18];
    char name[56];               /* +0x018 */
    u8   pad1[0x170 - 0x50];
    int  (*init)(void);          /* +0x170 */
    u8   pad2[0x3d8 - 0x178];
    void (*exit)(void);          /* +0x3d8 */
    u8   pad3[0x440 - 0x3e0];
};

_Static_assert(sizeof(struct raw_module) == 0x440, "struct module size mismatch");
_Static_assert(__builtin_offsetof(struct raw_module, name) == 0x18, "name offset mismatch");
_Static_assert(__builtin_offsetof(struct raw_module, init) == 0x170, "init offset mismatch");
_Static_assert(__builtin_offsetof(struct raw_module, exit) == 0x3d8, "exit offset mismatch");

__attribute__((section(".gnu.linkonce.this_module"), used, aligned(64)))
struct raw_module __this_module = {
    .name = "opd2407_pps_cpa",
    .init = init_module,
    .exit = cleanup_module,
};

/* Exact 40-byte struct kernel_param matching stock oplus_chg_v2.ko */
struct raw_kernel_param {
    const char *name;            /* +0x00 */
    void       *mod;             /* +0x08 */
    const void *ops;             /* +0x10 */
    u16         perm;            /* +0x18 */
    s8          level;           /* +0x1a */
    u8          flags;           /* +0x1b */
    u32         pad;             /* +0x1c */
    void       *arg;             /* +0x20 */
};

_Static_assert(sizeof(struct raw_kernel_param) == 0x28, "kernel_param size mismatch");

static const char param_name_dry_run[]       = "dry_run";
static const char param_name_pps_max_w[]     = "pps_max_w";
static const char param_name_boost[]         = "boost";
static const char param_name_boost_active[]  = "boost_active";
static const char param_name_led_filter_ok[] = "led_filter_ok";

__attribute__((section("__param"), used, aligned(8)))
static const struct raw_kernel_param __param_dry_run = {
    .name  = param_name_dry_run,
    .mod   = &__this_module,
    .ops   = param_ops_int,
    .perm  = 0444,
    .level = -1,
    .flags = 0,
    .arg   = &dry_run,
};

__attribute__((section("__param"), used, aligned(8)))
static const struct raw_kernel_param __param_pps_max_w = {
    .name  = param_name_pps_max_w,
    .mod   = &__this_module,
    .ops   = param_ops_int,
    .perm  = 0444,
    .level = -1,
    .flags = 0,
    .arg   = &pps_max_w,
};

__attribute__((section("__param"), used, aligned(8)))
static const struct raw_kernel_param __param_boost = {
    .name  = param_name_boost,
    .mod   = &__this_module,
    .ops   = param_ops_int,
    .perm  = 0644,
    .level = -1,
    .flags = 0,
    .arg   = &boost,
};

__attribute__((section("__param"), used, aligned(8)))
static const struct raw_kernel_param __param_boost_active = {
    .name  = param_name_boost_active,
    .mod   = &__this_module,
    .ops   = param_ops_int,
    .perm  = 0444,
    .level = -1,
    .flags = 0,
    .arg   = &boost_active,
};

__attribute__((section("__param"), used, aligned(8)))
static const struct raw_kernel_param __param_led_filter_ok = {
    .name  = param_name_led_filter_ok,
    .mod   = &__this_module,
    .ops   = param_ops_int,
    .perm  = 0444,
    .level = -1,
    .flags = 0,
    .arg   = &led_filter_ok,
};

/* Exact 64-byte modversion_info matching stock __versions across all 12 kernels */
struct modversion_info {
    u64  crc;
    char name[56];
};

_Static_assert(sizeof(struct modversion_info) == 64, "modversion_info size mismatch");

__attribute__((section("__versions"), used, aligned(8)))
static const struct modversion_info ____versions[] = {
    { 0xea759d7fULL, "module_layout" },
    { 0x748c8ec0ULL, "of_find_node_opts_by_path" },
    { 0x00c0a572ULL, "of_find_device_by_node" },
    { 0xc0052169ULL, "put_device" },
    { 0xd5977bfbULL, "mutex_lock" },
    { 0xed55cabdULL, "mutex_unlock" },
    { 0x92997ed8ULL, "_printk" },
    { 0xa3b1eb1dULL, "param_ops_int" },
    { 0x037a0cbaULL, "kfree" },
    { 0x7751c480ULL, "oplus_is_vooc_project" },
};

/* .modinfo strings */
#define MODINFO_ENTRY(id, str) \
    __attribute__((section(".modinfo"), used, aligned(1))) \
    static const char __modinfo_##id[] = str

MODINFO_ENTRY(vermagic,    "vermagic=" _OPD_STR(VERMAGIC_KVER) " SMP preempt mod_unload modversions aarch64");
MODINFO_ENTRY(name,        "name=opd2407_pps_cpa");
MODINFO_ENTRY(license,     "license=GPL");
MODINFO_ENTRY(desc,        "description=OPD2407 runtime CPA PPS enabler & safe charging boost");
MODINFO_ENTRY(depends,     "depends=oplus_chg_v2");
MODINFO_ENTRY(pt_dry,      "parmtype=dry_run:int");
MODINFO_ENTRY(p_dry,       "parm=dry_run:1=read-only audit (default), 0=enable PPS in CPA table");
MODINFO_ENTRY(pt_mw,       "parmtype=pps_max_w:int");
MODINFO_ENTRY(p_mw,        "parm=pps_max_w:PPS max power in Watts (18..55, default 33)");
MODINFO_ENTRY(pt_boost,    "parmtype=boost:int");
MODINFO_ENTRY(p_boost,     "parm=boost:1=enable COOL_DOWN=0 and LED_ON_VOTER filter, 0=stock (default)");
MODINFO_ENTRY(pt_bact,     "parmtype=boost_active:int");
MODINFO_ENTRY(p_bact,      "parm=boost_active:read-only COOL_DOWN=0 vote status");
MODINFO_ENTRY(pt_lflt,     "parmtype=led_filter_ok:int");
MODINFO_ENTRY(p_lflt,      "parm=led_filter_ok:read-only LED_ON_VOTER filter status");
