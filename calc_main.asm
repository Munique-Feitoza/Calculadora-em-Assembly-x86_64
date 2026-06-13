; calc_main.asm — program entry, mode dispatch and result formatting
; ----------------------------------------------------------------------------
; Two modes, chosen at startup:
;   [1] two-operand calculator  -> +  -  *  /  %  with full overflow/zero guards
;   [2] expression evaluator    -> infix expressions via eval_expr
; Operand state lives in callee-saved registers so it survives every I/O call:
;       r12 = num1     r13 = num2     r14 = sum (kept for bit inspection)
;       r15 = remainder
; ----------------------------------------------------------------------------
%include "calc.inc"

default rel

global _start

extern read_line
extern print_cstr
extern print_cstr_nl
extern print_err
extern str2int_signed
extern int2str_signed
extern eval_expr
extern print_inspect

; ============================================================================
section .data
banner:     db "=== Calculadora x86-64 (freestanding / no libc) ===", 10
            db "Modo / Mode:", 10
            db "  [1] Calculadora de dois operandos", 10
            db "  [2] Avaliador de expressoes (3 + 4 * 2 - 1)", 10
            db "Escolha / Choose: ", 0
prompt1:    db "Digite o primeiro numero: ", 0
prompt2:    db "Digite o segundo numero: ", 0
prompt_exp: db "Digite a expressao: ", 0

soma_msg:   db "Soma: ", 0
sub_msg:    db "Subtracao: ", 0
mul_msg:    db "Multiplicacao: ", 0
div_msg:    db "Divisao: ", 0
resto_msg:  db "Resto: ", 0
result_msg: db "Resultado: ", 0
inspect_hd: db "--- Inspecao de bits / Bit inspection ---", 0

msg_input:    db "Erro: entrada invalida", 0
msg_badchar:  db "Erro: caractere invalido na expressao", 0
msg_overflow: db "Erro: overflow aritmetico", 0
msg_divzero:  db "Erro: divisao por zero", 0
msg_syntax:   db "Erro: expressao invalida", 0
msg_paren:    db "Erro: parenteses desbalanceados", 0

; ============================================================================
section .bss
mode_buf:     resb LINE_CAP
input_buf:    resb LINE_CAP
int_out_buf:  resb INT_OUT_CAP

; ============================================================================
section .text

_start:
        lea     rdi, [banner]       ; print the mode menu
        call    print_cstr
        lea     rdi, [mode_buf]     ; read the mode selection line
        mov     rsi, LINE_CAP
        call    read_line
        jc      .err_input          ; empty input / EOF

        ; Find the first non-blank character of the mode line.
        lea     rsi, [mode_buf]
        xor     rcx, rcx
.find_mode:
        mov     al, [rsi + rcx]
        test    al, al
        jz      .err_input          ; blank line
        cmp     al, ' '
        je      .mode_skip
        cmp     al, 9
        jne     .got_mode
.mode_skip:
        inc     rcx
        jmp     .find_mode
.got_mode:
        cmp     al, '1'
        je      .phase1
        cmp     al, '2'
        je      .phase2
        jmp     .err_input          ; neither mode

; ---------------------------------------------------------------------------
; Phase 1: two signed operands, five operations. Any arithmetic fault is fatal
; and maps to exit code 2 with a diagnostic on stderr.
; ---------------------------------------------------------------------------
.phase1:
        lea     rdi, [prompt1]
        call    print_cstr
        lea     rdi, [input_buf]
        mov     rsi, LINE_CAP
        call    read_line
        jc      .err_input
        lea     rdi, [input_buf]
        mov     rsi, rax            ; length from read_line
        call    str2int_signed
        jc      .err_input
        mov     r12, rax            ; r12 = num1

        lea     rdi, [prompt2]
        call    print_cstr
        lea     rdi, [input_buf]
        mov     rsi, LINE_CAP
        call    read_line
        jc      .err_input
        lea     rdi, [input_buf]
        mov     rsi, rax
        call    str2int_signed
        jc      .err_input
        mov     r13, rax            ; r13 = num2

        ; --- Soma --- compute first, then print: an overflow must not leave a
        ; dangling "Soma: " label on the line.
        mov     rax, r12
        add     rax, r13
        jo      .err_overflow
        mov     r14, rax            ; keep the sum for the bit inspection
        lea     rdi, [soma_msg]
        mov     rsi, rax
        call    print_labeled

        ; --- Subtracao ---
        mov     rax, r12
        sub     rax, r13
        jo      .err_overflow
        lea     rdi, [sub_msg]
        mov     rsi, rax
        call    print_labeled

        ; --- Multiplicacao ---
        mov     rax, r12
        imul    rax, r13
        jo      .err_overflow
        lea     rdi, [mul_msg]
        mov     rsi, rax
        call    print_labeled

        ; --- Divisao / Resto ---
        test    r13, r13
        jz      .err_divzero        ; divide-by-zero guard (before any idiv)
        mov     rax, r12
        mov     rcx, INT64_MIN      ; INT64_MIN / -1 would raise #DE -> guard it
        cmp     rax, rcx
        jne     .div_ok
        cmp     r13, -1
        je      .err_overflow
.div_ok:
        cqo                         ; sign-extend rax into rdx:rax
        idiv    r13                 ; rax = quotient, rdx = remainder
        mov     r15, rdx            ; stash remainder before it gets clobbered
        lea     rdi, [div_msg]
        mov     rsi, rax
        call    print_labeled
        lea     rdi, [resto_msg]
        mov     rsi, r15
        call    print_labeled

        ; --- Bit inspection of the sum ---
        lea     rdi, [inspect_hd]
        call    print_cstr_nl
        mov     rdi, r14
        call    print_inspect

        xor     rdi, rdi            ; EXIT_OK
        jmp     .exit

; ---------------------------------------------------------------------------
; Phase 2: read one line, evaluate it, print the result (and its bit view).
; ---------------------------------------------------------------------------
.phase2:
        lea     rdi, [prompt_exp]
        call    print_cstr
        lea     rdi, [input_buf]
        mov     rsi, LINE_CAP
        call    read_line
        jc      .err_input
        lea     rdi, [input_buf]
        mov     rsi, rax            ; length
        call    eval_expr           ; rax = result, dl = status
        test    dl, dl
        jnz     .eval_error

        mov     r14, rax            ; keep the result for the bit inspection
        lea     rdi, [result_msg]
        mov     rsi, rax
        call    print_labeled
        lea     rdi, [inspect_hd]
        call    print_cstr_nl
        mov     rdi, r14
        call    print_inspect
        xor     rdi, rdi
        jmp     .exit

.eval_error:                        ; map the ERR_* status byte to a message
        movzx   eax, dl
        cmp     eax, ERR_OVERFLOW
        je      .err_overflow
        cmp     eax, ERR_DIV_ZERO
        je      .err_divzero
        cmp     eax, ERR_PAREN
        je      .err_paren
        cmp     eax, ERR_INVALID
        je      .err_badchar
        jmp     .err_syntax

; ---------------------------------------------------------------------------
; Error exits. Message -> stderr, code -> process exit status.
; ---------------------------------------------------------------------------
.err_input:
        lea     rdi, [msg_input]
        call    print_err
        mov     rdi, EXIT_INPUT
        jmp     .exit
.err_badchar:
        lea     rdi, [msg_badchar]
        call    print_err
        mov     rdi, EXIT_INPUT
        jmp     .exit
.err_overflow:
        lea     rdi, [msg_overflow]
        call    print_err
        mov     rdi, EXIT_ARITH
        jmp     .exit
.err_divzero:
        lea     rdi, [msg_divzero]
        call    print_err
        mov     rdi, EXIT_ARITH
        jmp     .exit
.err_syntax:
        lea     rdi, [msg_syntax]
        call    print_err
        mov     rdi, EXIT_PARSE
        jmp     .exit
.err_paren:
        lea     rdi, [msg_paren]
        call    print_err
        mov     rdi, EXIT_PARSE
.exit:
        mov     rax, SYS_EXIT       ; rdi already holds the exit code
        syscall

; ----------------------------------------------------------------------------
; print_labeled(rdi = label cstr, rsi = signed value)
; ----------------------------------------------------------------------------
; Print "<label><value>\n". The value is held in rbx (callee-saved) so it
; survives the print_cstr call that emits the label.
print_labeled:
        push    rbx
        mov     rbx, rsi            ; save the value
        call    print_cstr          ; emit the label
        mov     rdi, rbx            ; format the value as decimal
        lea     rsi, [int_out_buf]
        call    int2str_signed      ; rax = length
        lea     rcx, [int_out_buf]
        mov     byte [rcx + rax], 0 ; NUL-terminate for print_cstr_nl
        lea     rdi, [int_out_buf]
        call    print_cstr_nl
        pop     rbx
        ret

section .note.GNU-stack noalloc noexec nowrite progbits
