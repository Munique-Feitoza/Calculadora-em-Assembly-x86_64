; calc_eval.asm — infix expression engine (tokenizer + recursive-descent parser)
; ----------------------------------------------------------------------------
; Public entry: eval_expr. Everything else is file-local.
;
; Grammar (precedence encoded structurally by which function calls which):
;       expr   := term  ( ('+' | '-') term  )*          left-associative
;       term   := factor( ('*' | '/' | '%') factor)*    left-associative
;       factor := NUMBER | '(' expr ')' | ('-' | '+') factor
;
; Why recursive descent instead of shunting-yard: the machine's own call stack
; IS the parse stack. call/ret maps one-to-one onto the grammar tiers, so there
; is no separate operator stack, no RPN buffer, and no precedence table — and a
; running left operand survives each recursive call for free, precisely because
; it lives in a callee-saved register (rbx) that every callee preserves.
;
; Shared parser state, held in callee-saved registers across the recursion:
;       r12 = cursor: a POINTER to the current 16-byte token (advances by 16)
;       rbx = the running left operand inside parse_expr / parse_term
; ----------------------------------------------------------------------------
%include "calc.inc"

default rel

global eval_expr

extern str2int_signed               ; (declared for symmetry; tokenizer parses inline)

; Emit a token: type %1, value %2, at token_array[r10]; then r10++.
; Clobbers rax and r11. %1 may be an imm or the dl register; %2 an imm or reg.
%macro EMIT_TOKEN 2
        mov     r11, r10
        shl     r11, 4              ; index * TOKEN_SIZE(16)
        lea     rax, [token_array]
        add     r11, rax            ; r11 = &token_array[r10]
        mov     byte [r11], %1      ; byte 0 = type tag
        mov     qword [r11 + 8], %2 ; bytes 8..15 = value
        inc     r10
%endmacro

; ============================================================================
section .bss
token_array:    resb TOKEN_BUF_SIZE ; flat array of 16-byte token records

; ============================================================================
section .text

; ----------------------------------------------------------------------------
; eval_expr(rdi = expr buffer, rsi = length) -> rax = result, dl = ERR_* status
; ----------------------------------------------------------------------------
eval_expr:
        push    r12                 ; cursor lives in r12 -> preserve caller's
        call    tokenize            ; rdi/rsi -> token_array(+EOF); CF + dl on error
        jc      .ret                ; lexical error: dl already set
        lea     r12, [token_array]  ; cursor = first token
        call    parse_expr          ; -> rax = value, dl = status; advances r12
        test    dl, dl
        jnz     .ret                ; parse error -> propagate
        ; A well-formed expression must be fully consumed. A leftover ')' is an
        ; unbalanced-parenthesis error; anything else is a generic syntax error.
        cmp     byte [r12], TOKEN_EOF
        je      .ok
        cmp     byte [r12], TOKEN_RPAREN
        je      .trailing_paren
        mov     dl, ERR_SYNTAX
        jmp     .ret
.trailing_paren:
        mov     dl, ERR_PAREN
        jmp     .ret
.ok:
        xor     dl, dl              ; ERR_OK
.ret:
        pop     r12
        ret

; ----------------------------------------------------------------------------
; tokenize(rdi = buffer, rsi = length) -> rax = token count, CF on error
; ----------------------------------------------------------------------------
; Single-pass deterministic lexer. Whitespace is skipped, multi-digit numbers
; are accumulated with the same overflow guard used for input parsing, every
; operator/paren becomes a one-byte token, and any other byte is rejected.
; A TOKEN_EOF sentinel is always appended so the parser never needs a bounds
; check. The scan index is compared against `length` every iteration — this is
; the fix for the original str2int out-of-bounds read.
tokenize:
        push    rbx                 ; rbx = number accumulator (callee-saved)
        xor     r10, r10            ; r10 = token write index / count
        xor     rcx, rcx            ; rcx = scan index
.scan:
        cmp     rcx, rsi
        jae     .emit_eof
        movzx   eax, byte [rdi + rcx]
        cmp     al, ' '             ; skip spaces / tabs / CR
        je      .skip
        cmp     al, 9
        je      .skip
        cmp     al, 13
        je      .skip
        cmp     al, 10              ; '\n' terminates the line
        je      .emit_eof
        cmp     al, '0'             ; digit -> number
        jb      .punct
        cmp     al, '9'
        ja      .punct
        ; --- accumulate a decimal literal -------------------------------
        cmp     r10, MAX_TOKENS - 1 ; leave one slot for the EOF sentinel
        jae     .too_many
        xor     rbx, rbx            ; magnitude accumulator
.num_loop:
        cmp     rcx, rsi
        jae     .num_done
        movzx   eax, byte [rdi + rcx]
        cmp     al, '0'
        jb      .num_done
        cmp     al, '9'
        ja      .num_done
        sub     al, '0'
        movzx   r9, al
        mov     rax, DEC_MAXDIV     ; overflow guard (literal must fit INT64_MAX)
        cmp     rbx, rax
        ja      .overflow
        jb      .num_acc
        cmp     r9, DEC_MAXREM
        ja      .overflow
.num_acc:
        lea     rbx, [rbx + rbx*4]  ; rbx *= 10 via LEA + add
        add     rbx, rbx
        add     rbx, r9
        inc     rcx
        jmp     .num_loop
.num_done:
        EMIT_TOKEN TOKEN_NUMBER, rbx
        jmp     .scan
        ; --- single-character operators / parentheses -------------------
.punct:
        cmp     r10, MAX_TOKENS - 1
        jae     .too_many
        mov     dl, TOKEN_PLUS
        cmp     al, '+'
        je      .store_op
        mov     dl, TOKEN_MINUS
        cmp     al, '-'
        je      .store_op
        mov     dl, TOKEN_MUL
        cmp     al, '*'
        je      .store_op
        mov     dl, TOKEN_DIV
        cmp     al, '/'
        je      .store_op
        mov     dl, TOKEN_MOD
        cmp     al, '%'
        je      .store_op
        mov     dl, TOKEN_LPAREN
        cmp     al, '('
        je      .store_op
        mov     dl, TOKEN_RPAREN
        cmp     al, ')'
        je      .store_op
        mov     dl, ERR_INVALID     ; illegal character
        stc
        jmp     .ret
.store_op:
        EMIT_TOKEN dl, 0
        inc     rcx
        jmp     .scan
.skip:
        inc     rcx
        jmp     .scan
.emit_eof:
        EMIT_TOKEN TOKEN_EOF, 0
        mov     rax, r10            ; token count (incl. EOF)
        clc
        jmp     .ret
.too_many:
        mov     dl, ERR_SYNTAX      ; expression exceeds MAX_TOKENS
        stc
        jmp     .ret
.overflow:
        mov     dl, ERR_OVERFLOW    ; numeric literal exceeds INT64_MAX
        stc
.ret:
        pop     rbx
        ret

; ----------------------------------------------------------------------------
; parse_expr -> rax = value, dl = status         expr := term (('+'|'-') term)*
; ----------------------------------------------------------------------------
parse_expr:
        push    rbx                 ; rbx = running left operand
        call    parse_term
        test    dl, dl
        jnz     .done               ; propagate sub-error
        mov     rbx, rax            ; left = first term
.loop:
        movzx   eax, byte [r12]     ; peek operator token type
        cmp     al, TOKEN_PLUS
        je      .add
        cmp     al, TOKEN_MINUS
        je      .sub
        jmp     .finish             ; not +/- -> tier done
.add:
        add     r12, TOKEN_SIZE     ; consume '+'
        call    parse_term          ; rax = right operand (rbx preserved by callee)
        test    dl, dl
        jnz     .done
        add     rbx, rax            ; signed add...
        jo      .overflow           ; ...trapped on OF (NOT CF: this is signed)
        jmp     .loop
.sub:
        add     r12, TOKEN_SIZE     ; consume '-'
        call    parse_term
        test    dl, dl
        jnz     .done
        sub     rbx, rax
        jo      .overflow
        jmp     .loop
.finish:
        mov     rax, rbx
        xor     dl, dl              ; ERR_OK
.done:
        pop     rbx
        ret
.overflow:
        mov     dl, ERR_OVERFLOW
        pop     rbx
        ret

; ----------------------------------------------------------------------------
; parse_term -> rax = value, dl = status    term := factor (('*'|'/'|'%') factor)*
; ----------------------------------------------------------------------------
parse_term:
        push    rbx                 ; rbx = running left operand
        call    parse_factor
        test    dl, dl
        jnz     .done
        mov     rbx, rax
.loop:
        movzx   eax, byte [r12]
        cmp     al, TOKEN_MUL
        je      .mul
        cmp     al, TOKEN_DIV
        je      .div
        cmp     al, TOKEN_MOD
        je      .mod
        jmp     .finish
.mul:
        add     r12, TOKEN_SIZE
        call    parse_factor
        test    dl, dl
        jnz     .done
        mov     rcx, rax
        mov     rax, rbx
        imul    rax, rcx            ; signed multiply...
        jo      .overflow           ; ...OF set if the product doesn't fit 64 bits
        mov     rbx, rax
        jmp     .loop
.div:
        add     r12, TOKEN_SIZE
        call    parse_factor
        test    dl, dl
        jnz     .done
        mov     rcx, rax            ; rcx = divisor
        test    rcx, rcx
        jz      .divzero
        ; INT64_MIN / -1 is the one idiv input that raises #DE (the true quotient
        ; 2^63 is out of range). Guard it BEFORE cqo/idiv so we never trap.
        mov     rax, rbx
        mov     rdx, INT64_MIN
        cmp     rax, rdx
        jne     .div_ok
        cmp     rcx, -1
        je      .overflow
.div_ok:
        cqo                         ; sign-extend rax into rdx:rax for SIGNED div
        idiv    rcx                 ; rax = quotient, rdx = remainder
        mov     rbx, rax
        jmp     .loop
.mod:
        add     r12, TOKEN_SIZE
        call    parse_factor
        test    dl, dl
        jnz     .done
        mov     rcx, rax
        test    rcx, rcx
        jz      .divzero
        mov     rax, rbx
        mov     rdx, INT64_MIN
        cmp     rax, rdx
        jne     .mod_ok
        cmp     rcx, -1
        je      .mod_intmin         ; INT_MIN % -1 == 0; compute it without idiv
.mod_ok:
        cqo
        idiv    rcx                 ; remainder (sign of dividend) in rdx
        mov     rbx, rdx
        jmp     .loop
.mod_intmin:
        xor     rbx, rbx
        jmp     .loop
.finish:
        mov     rax, rbx
        xor     dl, dl
.done:
        pop     rbx
        ret
.overflow:
        mov     dl, ERR_OVERFLOW
        pop     rbx
        ret
.divzero:
        mov     dl, ERR_DIV_ZERO
        pop     rbx
        ret

; ----------------------------------------------------------------------------
; parse_factor -> rax = value, dl = status
;       factor := NUMBER | '(' expr ')' | ('-'|'+') factor
; ----------------------------------------------------------------------------
; Does not use rbx, so it needs no prologue; the caller's left operand is
; therefore untouched across this call. Unary minus/plus binds here (tighter
; than any binary operator), which is what lets "3 - -4" parse as 3 - (-4).
parse_factor:
        movzx   eax, byte [r12]
        cmp     al, TOKEN_NUMBER
        je      .number
        cmp     al, TOKEN_MINUS
        je      .unary_minus
        cmp     al, TOKEN_PLUS
        je      .unary_plus
        cmp     al, TOKEN_LPAREN
        je      .lparen
        mov     dl, ERR_SYNTAX      ; operator/RPAREN/EOF where a value was due
        ret
.number:
        mov     rax, [r12 + 8]      ; the literal value carried by the token
        add     r12, TOKEN_SIZE
        xor     dl, dl
        ret
.unary_minus:
        add     r12, TOKEN_SIZE
        call    parse_factor        ; right-associative: recurse on the operand
        test    dl, dl
        jnz     .pf_ret             ; propagate
        mov     rcx, INT64_MIN      ; -(INT64_MIN) would overflow back to itself
        cmp     rax, rcx
        je      .neg_overflow
        neg     rax
        xor     dl, dl
.pf_ret:
        ret
.unary_plus:
        add     r12, TOKEN_SIZE
        call    parse_factor        ; identity: value and status pass through
        ret
.lparen:
        add     r12, TOKEN_SIZE     ; consume '('
        call    parse_expr          ; a parenthesised group restarts the grammar
        test    dl, dl
        jnz     .lp_ret
        cmp     byte [r12], TOKEN_RPAREN
        jne     .paren_err
        add     r12, TOKEN_SIZE     ; consume ')'
        xor     dl, dl
.lp_ret:
        ret
.neg_overflow:
        mov     dl, ERR_OVERFLOW
        ret
.paren_err:
        mov     dl, ERR_PAREN
        ret

section .note.GNU-stack noalloc noexec nowrite progbits
