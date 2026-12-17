/*
 * entry_kcfi.S - Exact kCFI pre-words and ARM64 kernel module trampolines
 * verified across all 12 OPD2407 ColorOS 15 & 16 kernels.
 *
 * Verified kCFI hashes:
 *   init_module                = 0x36b1c5a6
 *   cleanup_module             = 0xa540670c
 *   pps_boost_check_trampoline = 0xffebab9e (oplus_votable check_func)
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

.section .text, "ax", @progbits
.balign 4
.long 0xffebab9e
.globl pps_boost_check_trampoline
.type pps_boost_check_trampoline, @function
pps_boost_check_trampoline:
    paciasp
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    bl pps_boost_curr_filter
    ldp x29, x30, [sp], #16
    autiasp
    ret
.size pps_boost_check_trampoline, .-pps_boost_check_trampoline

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
