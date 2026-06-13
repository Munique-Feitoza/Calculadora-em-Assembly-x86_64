; calc_bits.asm — bit-level inspection of a 64-bit result
; ----------------------------------------------------------------------------
; The "escovar bit" showcase: render any int64 as its 64-bit two's-complement
; pattern and count the set bits. POPCNT is used when the CPU advertises it
; (CPUID leaf 1, ECX bit 23) and a branchless Kernighan fallback is used
; otherwise, so the binary never executes an illegal instruction on old cores.
; ----------------------------------------------------------------------------
%include "calc.inc"

default rel

global print_inspect

extern print_cstr
extern print_cstr_nl
extern print_str
extern int2str_signed

%define POPCNT_BIT (1 << 23)        ; CPUID.01H:ECX bit 23 advertises POPCNT

; ============================================================================
section .data
bits_label:     db "  bin = ", 0
pop_label:      db "  bits set (popcount) = ", 0

; ============================================================================
section .bss
bin_buf:        resb 80             ; 64 bit chars + newline + slack
num_tmp:        resb INT_OUT_CAP    ; scratch for the popcount decimal string

; ============================================================================
section .text

; ----------------------------------------------------------------------------
; print_inspect(rdi = value)
; ----------------------------------------------------------------------------
; Prints two extra lines describing the value at the bit level:
;       bin = <64 binary digits, MSB first>
;       bits set (popcount) = <n>
print_inspect:
        push    rbx
        push    r12
        push    r13
        mov     r12, rdi            ; r12 = value (callee-saved, survives calls)

        lea     rdi, [bits_label]   ; print the "  bin = " label
        call    print_cstr

        ; Build the binary string MSB-first by testing bits 63..0.
        mov     rcx, 63             ; rcx = current bit index
        xor     r13, r13            ; r13 = write index into bin_buf
.bit_loop:
        mov     rax, r12
        bt      rax, rcx            ; CF = bit `rcx` of the value
        setc    al                  ; al = 0 or 1 (the bit, materialised)
        add     al, '0'             ; -> ASCII '0' / '1'
        mov     [bin_buf + r13], al
        inc     r13
        dec     rcx
        jns     .bit_loop           ; continue while bit index >= 0
        mov     byte [bin_buf + 64], 10  ; trailing newline
        lea     rdi, [bin_buf]
        mov     rsi, 65             ; 64 digits + newline
        call    print_str

        lea     rdi, [pop_label]    ; print the popcount label
        call    print_cstr
        mov     rdi, r12
        call    popcount64          ; rax = number of set bits
        mov     rdi, rax            ; format the count as decimal
        lea     rsi, [num_tmp]
        call    int2str_signed      ; rax = length written
        lea     rcx, [num_tmp]
        mov     byte [rcx + rax], 0 ; NUL-terminate for print_cstr_nl
        lea     rdi, [num_tmp]
        call    print_cstr_nl

        pop     r13
        pop     r12
        pop     rbx
        ret

; ----------------------------------------------------------------------------
; popcount64(rdi = value) -> rax = number of set bits     [file-local]
; ----------------------------------------------------------------------------
; Prefers the single-cycle POPCNT instruction, but only after confirming the
; CPU supports it; otherwise falls back to Kernighan's `x &= x - 1` loop, which
; iterates exactly once per set bit.
popcount64:
        push    rbx                 ; CPUID clobbers ebx (callee-saved -> save)
        push    rdi                 ; preserve the value across CPUID
        mov     eax, 1
        cpuid                       ; CPUID.01H -> feature flags in ECX/EDX
        test    ecx, POPCNT_BIT
        jz      .fallback
        pop     rdi
        popcnt  rax, rdi            ; hardware path
        pop     rbx
        ret
.fallback:
        pop     rdi                 ; rdi = value
        xor     rax, rax            ; rax = running count
.kloop:
        test    rdi, rdi
        jz      .done
        lea     rcx, [rdi - 1]
        and     rdi, rcx            ; clear the lowest set bit
        inc     rax
        jmp     .kloop
.done:
        pop     rbx
        ret

section .note.GNU-stack noalloc noexec nowrite progbits
