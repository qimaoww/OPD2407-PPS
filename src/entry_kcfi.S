/*
 * entry_kcfi.S - Exact kCFI pre-words and ARM64 kernel module trampolines
 * matched against stock OPD2407 6.1.157-android14-11-o-ga55e23467c6c modules.
 *
 * Verified from stock mtk_pd_adapter.ko:
 *   init_module    kCFI hash = 0x36b1c5a6
 *   cleanup_module kCFI hash = 0xa540670c
 */

.section .init.text, "ax", @progbits
.balign 4
.long 0x36b1c5a6
.globl init_module
.type init_module, @function
init_module:
    paciasp
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl opd2407_pps_cpa_init
    ldp x29, x30, [sp], #16
    autiasp
    ret
.size init_module, .-init_module

.section .exit.text, "ax", @progbits
.balign 4
.long 0xa540670c
.globl cleanup_module
.type cleanup_module, @function
cleanup_module:
    paciasp
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl opd2407_pps_cpa_exit
    ldp x29, x30, [sp], #16
    autiasp
    ret
.size cleanup_module, .-cleanup_module

/* Required empty/1-byte sections for CONFIG_ARM64_MODULE_PLTS & DYNAMIC_FTRACE */
.section .plt, "ax", @progbits
.balign 16
.byte 0

.section .init.plt, "ax", @progbits
.balign 1
.byte 0

.section .text.ftrace_trampoline, "ax", @progbits
.balign 1
.byte 0
