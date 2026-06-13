; calc_io.asm — input/output primitives and number <-> string conversion
; ----------------------------------------------------------------------------
; All terminal I/O goes through raw read/write syscalls (no libc, no buffered
; stdio). Number parsing/formatting is signed and bounds-checked. Every routine
; here honours the ABI documented in calc.inc.
; ----------------------------------------------------------------------------
%include "calc.inc"

default rel                         ; RIP-relative addressing for all symbols

global read_line
global print_str
global print_cstr
global print_cstr_nl
global print_err
global str2int_signed
global int2str_signed

; ============================================================================
section .data
newline_char:   db 10               ; a single '\n' for line-terminated output
; The INT64_MIN magnitude (2^63) cannot be produced by `neg` without overflow,
; so int2str_signed emits this literal directly for that one value.
int_min_str:    db "-9223372036854775808"
INT_MIN_LEN     equ $ - int_min_str

; ============================================================================
section .bss
read_char:      resb 1              ; 1-byte landing pad for byte-at-a-time read

; ============================================================================
section .text

; ----------------------------------------------------------------------------
; read_line(rdi = buffer, rsi = capacity) -> rax = length (newline excluded)
; ----------------------------------------------------------------------------
; Reads exactly one logical line from stdin, ONE BYTE PER SYSCALL. Reading byte
; by byte is what guarantees we consume up to and including the '\n' and leave
; everything after it in the stream — this is the fix for the original bug where
; two numbers arriving in one buffered read merged and the second was lost.
; The trailing '\n' is consumed but not stored; the buffer is NUL-terminated.
; CF is set only when EOF arrives before a single byte (empty input / closed fd).
read_line:
        push    r12
        push    r13
        push    r14
        mov     r12, rdi            ; r12 = buffer base   (callee-saved across syscalls)
        mov     r13, rsi            ; r13 = capacity
        xor     r14, r14            ; r14 = byte count so far
.next:
        mov     rax, SYS_READ
        mov     rdi, STDIN
        lea     rsi, [read_char]
        mov     rdx, 1              ; read a single byte
        syscall
        test    rax, rax
        jle     .eof_or_err         ; rax == 0 (EOF) or rax < 0 (errno)
        mov     al, [read_char]
        cmp     al, 10              ; '\n' ends the line (not stored)
        je      .done
        lea     rcx, [r13 - 1]      ; last writable index = capacity - 1 (room for NUL)
        cmp     r14, rcx
        jae     .next               ; buffer full: drain remaining bytes, do not store
        mov     [r12 + r14], al     ; store the byte
        inc     r14
        jmp     .next
.eof_or_err:
        test    r14, r14
        jnz     .done               ; we already captured a line; EOF just ends it
        stc                         ; nothing read at all -> signal empty/EOF
        jmp     .ret
.done:
        mov     byte [r12 + r14], 0 ; NUL-terminate
        mov     rax, r14            ; return length
        clc
.ret:
        pop     r14
        pop     r13
        pop     r12
        ret

; ----------------------------------------------------------------------------
; print_str(rdi = buffer, rsi = length)
; ----------------------------------------------------------------------------
; Write `length` raw bytes to stdout. No conversion, no terminator.
print_str:
        mov     rdx, rsi            ; rdx = byte count
        mov     rsi, rdi            ; rsi = buffer
        mov     rax, SYS_WRITE
        mov     rdi, STDOUT
        syscall
        ret

; ----------------------------------------------------------------------------
; strlen(rdi = ptr) -> rax = length         [file-local helper]
; ----------------------------------------------------------------------------
strlen:
        xor     rax, rax
.scan:
        cmp     byte [rdi + rax], 0
        je      .end
        inc     rax
        jmp     .scan
.end:
        ret

; ----------------------------------------------------------------------------
; print_cstr(rdi = NUL-terminated string)  -> writes it to stdout
; ----------------------------------------------------------------------------
print_cstr:
        push    rdi                 ; preserve pointer across strlen
        call    strlen              ; rax = length (strlen does not touch rdi)
        mov     rdx, rax
        pop     rsi                 ; rsi = string pointer
        mov     rax, SYS_WRITE
        mov     rdi, STDOUT
        syscall
        ret

; ----------------------------------------------------------------------------
; print_cstr_nl(rdi = NUL-terminated string) -> stdout, then a newline
; ----------------------------------------------------------------------------
print_cstr_nl:
        call    print_cstr
        mov     rax, SYS_WRITE
        mov     rdi, STDOUT
        lea     rsi, [newline_char]
        mov     rdx, 1
        syscall
        ret

; ----------------------------------------------------------------------------
; print_err(rdi = NUL-terminated string) -> stderr (fd 2), then a newline
; ----------------------------------------------------------------------------
; Diagnostics go to stderr so they never contaminate the computed result on
; stdout — a small but real separation-of-concerns detail.
print_err:
        push    rdi
        call    strlen
        mov     rdx, rax
        pop     rsi
        mov     rax, SYS_WRITE
        mov     rdi, STDERR
        syscall
        mov     rax, SYS_WRITE
        mov     rdi, STDERR
        lea     rsi, [newline_char]
        mov     rdx, 1
        syscall
        ret

; ----------------------------------------------------------------------------
; str2int_signed(rdi = buffer, rsi = length) -> rax = int64, CF set on error
; ----------------------------------------------------------------------------
; Parse a signed decimal integer. Grammar accepted:
;       [ws] [ '+' | '-' ] digit+ [ws]
; Strict: at least one digit is required and any non-digit (after the optional
; sign, outside surrounding whitespace) is rejected with CF=1. The accumulator
; is overflow-checked one digit early so we never wrap silently, and the full
; int64 range — including INT64_MIN — is representable.
str2int_signed:
        push    rbx
        push    r12
        push    r13
        push    r14
        xor     rax, rax            ; rax = magnitude accumulator
        xor     r12, r12            ; r12 = scan index
        xor     r13, r13            ; r13 = sign flag (1 => negative)
        xor     r14, r14            ; r14 = digit count

.skip_lead:                         ; trim leading whitespace
        cmp     r12, rsi
        jae     .err                ; empty / all whitespace -> invalid
        mov     bl, [rdi + r12]
        cmp     bl, ' '
        je      .lead_adv
        cmp     bl, 9               ; tab
        jne     .sign
.lead_adv:
        inc     r12
        jmp     .skip_lead

.sign:                              ; optional single leading sign
        cmp     bl, '-'
        jne     .check_plus
        mov     r13, 1              ; negative
        inc     r12
        jmp     .set_limit
.check_plus:
        cmp     bl, '+'
        jne     .set_limit
        inc     r12

.set_limit:
        ; The largest representable magnitude is 2^63 for negatives (INT64_MIN)
        ; and 2^63-1 for positives. Both share floor(.../10) = DEC_MAXDIV; only
        ; the last-digit remainder differs (8 vs 7).
        mov     r11, DEC_MAXREM     ; positive limit remainder = 7
        test    r13, r13
        jz      .digits
        mov     r11, 8              ; negative limit remainder = 8

.digits:
        cmp     r12, rsi
        jae     .finish
        mov     bl, [rdi + r12]
        cmp     bl, ' '             ; whitespace ends the number...
        je      .trailing
        cmp     bl, 9
        je      .trailing
        cmp     bl, '0'             ; ...anything not a digit is an error
        jb      .err
        cmp     bl, '9'
        ja      .err
        sub     bl, '0'             ; ASCII digit -> numeric value 0..9
        movzx   r9, bl
        ; Overflow guard: would rax*10 + digit exceed the limit?
        mov     r10, DEC_MAXDIV
        cmp     rax, r10
        ja      .err                ; rax already too big
        jb      .accumulate
        cmp     r9, r11             ; rax == DEC_MAXDIV: check the final digit
        ja      .err
.accumulate:
        lea     rax, [rax + rax*4]  ; rax *= 5   (LEA address-arithmetic trick...)
        add     rax, rax            ; rax *= 2   (...so far rax = old*10)
        add     rax, r9             ; rax += digit
        inc     r14
        inc     r12
        jmp     .digits

.trailing:                          ; only whitespace may follow the digits
        inc     r12
.trail_loop:
        cmp     r12, rsi
        jae     .finish
        mov     bl, [rdi + r12]
        cmp     bl, ' '
        je      .trail_adv
        cmp     bl, 9
        je      .trail_adv
        jmp     .err                ; e.g. "12x" -> invalid
.trail_adv:
        inc     r12
        jmp     .trail_loop

.finish:
        test    r14, r14
        jz      .err                ; no digits seen -> invalid
        test    r13, r13
        jz      .ok                 ; positive: magnitude already fits
        neg     rax                 ; negate. neg(2^63) == INT64_MIN by design.
.ok:
        clc
        jmp     .ret
.err:
        stc
.ret:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

; ----------------------------------------------------------------------------
; int2str_signed(rdi = value, rsi = out buffer) -> rax = bytes written
; ----------------------------------------------------------------------------
; Format a signed int64 as decimal. Three correctness traps handled explicitly:
;   * value == 0           -> emit a single '0' (the original code printed "").
;   * value  < 0           -> emit '-' then the magnitude (original used unsigned
;                             `div`, so negatives printed as huge numbers).
;   * value == INT64_MIN   -> `neg` of 2^63 overflows back to itself, so we copy
;                             the literal string instead of negating.
; Digits come out least-significant first, so we push them and pop in reverse.
int2str_signed:
        push    rbx
        push    r12
        push    r13
        mov     r12, rsi            ; r12 = output buffer
        mov     rax, rdi            ; rax = value

        mov     rbx, INT64_MIN      ; INT64_MIN special case
        cmp     rax, rbx
        jne     .not_min
        lea     rsi, [int_min_str]  ; copy "-9223372036854775808" verbatim
        mov     rdi, r12
        mov     rcx, INT_MIN_LEN
        rep     movsb               ; forward copy (DF=0); clobbers rsi/rdi/rcx
        mov     rax, INT_MIN_LEN
        jmp     .ret

.not_min:
        xor     r13, r13            ; r13 = sign flag (1 => negative)
        test    rax, rax
        jnz     .nonzero
        mov     byte [r12], '0'     ; the zero case: exactly one character
        mov     rax, 1
        jmp     .ret
.nonzero:
        jns     .extract            ; SF from `test`: skip negation if positive
        mov     r13, 1
        neg     rax                 ; magnitude (safe: value != INT64_MIN here)
.extract:
        mov     rbx, 10
        xor     rcx, rcx            ; rcx = digit count pushed
.div_loop:
        xor     rdx, rdx            ; clear high half for unsigned div
        div     rbx                 ; rax = quotient, rdx = remainder (0..9)
        add     dl, '0'             ; remainder -> ASCII digit
        push    rdx                 ; stash digit (reverses the order)
        inc     rcx
        test    rax, rax
        jnz     .div_loop
        xor     r8, r8              ; r8 = write index into output buffer
        test    r13, r13
        jz      .emit
        mov     byte [r12], '-'     ; leading sign for negatives
        mov     r8, 1
.emit:
        pop     rdx                 ; digits come back most-significant first
        mov     [r12 + r8], dl
        inc     r8
        dec     rcx
        jnz     .emit
        mov     rax, r8             ; total bytes written
.ret:
        pop     r13
        pop     r12
        pop     rbx
        ret

; Mark the stack as non-executable (avoids the linker's executable-stack warning
; and is simply correct: we never run code from the stack).
section .note.GNU-stack noalloc noexec nowrite progbits
