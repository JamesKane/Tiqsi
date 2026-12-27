/* SPDX-License-Identifier: BSD-2-Clause */
/* Where Apple's runtime jumps with a message that has no method, its arguments in their registers
   (docs/lld/forwarding.md §3). They are kept, TqForwardTo says where to go on and with which receiver, and the
   message goes there as it came. On ELF the runtime does this itself. */
#ifdef __APPLE__

.text

#if defined(__arm64__)

.private_extern _TqForwardEntry
.globl _TqForwardEntry
.p2align 2
_TqForwardEntry:
    .cfi_startproc
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    .cfi_def_cfa w29, 16
    .cfi_offset w30, -8
    .cfi_offset w29, -16
    sub sp, sp, #208
    stp q0, q1, [sp, #0]
    stp q2, q3, [sp, #32]
    stp q4, q5, [sp, #64]
    stp q6, q7, [sp, #96]
    stp x0, x1, [sp, #128]
    stp x2, x3, [sp, #144]
    stp x4, x5, [sp, #160]
    stp x6, x7, [sp, #176]
    str x8, [sp, #192]              /* where a structure is returned */
    add x2, sp, #200                /* the receiver to go on with */
    mov w3, #0
    bl _TqForwardTo
    mov x16, x0
    ldp q0, q1, [sp, #0]
    ldp q2, q3, [sp, #32]
    ldp q4, q5, [sp, #64]
    ldp q6, q7, [sp, #96]
    ldp x0, x1, [sp, #128]
    ldp x2, x3, [sp, #144]
    ldp x4, x5, [sp, #160]
    ldp x6, x7, [sp, #176]
    ldp x8, x0, [sp, #192]
    mov sp, x29
    ldp x29, x30, [sp], #16
    br x16
    .cfi_endproc

#elif defined(__x86_64__)

/* RECEIVER and SELECTOR are where those two are, and STRUCTURE whether a place for the result comes first. */
.macro FORWARD NAME, RECEIVER, SELECTOR, STRUCTURE
.private_extern \NAME
.globl \NAME
.p2align 4
\NAME:
    .cfi_startproc
    pushq %rbp
    .cfi_def_cfa_offset 16
    .cfi_offset %rbp, -16
    movq %rsp, %rbp
    .cfi_def_cfa_register %rbp
    subq $192, %rsp
    movaps %xmm0, 0(%rsp)
    movaps %xmm1, 16(%rsp)
    movaps %xmm2, 32(%rsp)
    movaps %xmm3, 48(%rsp)
    movaps %xmm4, 64(%rsp)
    movaps %xmm5, 80(%rsp)
    movaps %xmm6, 96(%rsp)
    movaps %xmm7, 112(%rsp)
    movq %rdi, 128(%rsp)
    movq %rsi, 136(%rsp)
    movq %rdx, 144(%rsp)
    movq %rcx, 152(%rsp)
    movq %r8, 160(%rsp)
    movq %r9, 168(%rsp)
    movq %rax, 176(%rsp)            /* how many vector registers a variable list uses */
    movq \RECEIVER, %rdi
    movq \SELECTOR, %rsi
    leaq 184(%rsp), %rdx            /* the receiver to go on with */
    movl $\STRUCTURE, %ecx
    callq _TqForwardTo
    movq %rax, %r11
    movaps 0(%rsp), %xmm0
    movaps 16(%rsp), %xmm1
    movaps 32(%rsp), %xmm2
    movaps 48(%rsp), %xmm3
    movaps 64(%rsp), %xmm4
    movaps 80(%rsp), %xmm5
    movaps 96(%rsp), %xmm6
    movaps 112(%rsp), %xmm7
    movq 128(%rsp), %rdi
    movq 136(%rsp), %rsi
    movq 144(%rsp), %rdx
    movq 152(%rsp), %rcx
    movq 160(%rsp), %r8
    movq 168(%rsp), %r9
    movq 176(%rsp), %rax
    movq 184(%rsp), \RECEIVER
    leave
    jmpq *%r11
    .cfi_endproc
.endm

FORWARD _TqForwardEntry, %rdi, %rsi, 0
FORWARD _TqForwardStructureEntry, %rsi, %rdx, 1

#endif

.subsections_via_symbols
#endif

#ifdef __ELF__
.section .note.GNU-stack,"",%progbits
#endif
