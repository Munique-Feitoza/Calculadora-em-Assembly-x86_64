; calc.inc — shared definitions for the freestanding x86-64 calculator
; ----------------------------------------------------------------------------
; This header is %included by every translation unit. It emits NO code and NO
; data (pure %defines / %macros) so it is safe to include everywhere.
;
; INTERNAL CALLING CONVENTION (a strict subset of the System V AMD64 ABI):
;
;   Argument registers (caller-saved / freely clobbered by any callee):
;       rdi, rsi, rdx, rcx, r8, r9          (args, left to right)
;   Return value:
;       rax            (rdx:rax for 128-bit results; dl carries a status byte)
;   Scratch (caller-saved, never preserved): rax, rcx, rdx, rsi, rdi, r8-r11
;   Callee-saved (a function that uses them MUST push on entry / pop on exit):
;       rbx, rbp, r12, r13, r14, r15, rsp
;
;   Error signalling:
;       * Low-level converters return CF (stc = error, clc = ok) so the caller
;         can branch with `jc` without spending a register.
;       * eval_expr returns the value in rax and a status byte in dl (ERR_*).
;
;   DF (direction flag) is assumed clear: System V guarantees DF=0 at process
;   entry and we never set it, so `rep movsb` / string ops run forward with no
;   per-function `cld`.
;
;   We never call into libc, so the 16-byte stack-alignment rule that libc
;   imposes does not apply here; we only keep push/pop balanced.
; ----------------------------------------------------------------------------

%ifndef CALC_INC
%define CALC_INC

; --- Linux x86-64 syscall numbers ------------------------------------------
%define SYS_READ    0
%define SYS_WRITE   1
%define SYS_EXIT    60

; --- Standard file descriptors ---------------------------------------------
%define STDIN       0
%define STDOUT      1
%define STDERR      2

; --- Buffer / capacity constants -------------------------------------------
%define LINE_CAP    256          ; max bytes for one input line (incl. NUL)
%define INT_OUT_CAP 32           ; scratch for int->string ("-922...808" = 20)
%define MAX_TOKENS  256          ; token array capacity (incl. EOF sentinel)
%define TOKEN_SIZE  16           ; 1 byte type + 7 pad + 8 byte value
%define TOKEN_BUF_SIZE (MAX_TOKENS * TOKEN_SIZE)

; --- Token type tags (stored in byte 0 of each 16-byte token record) -------
%define TOKEN_NUMBER  0
%define TOKEN_PLUS    1
%define TOKEN_MINUS   2
%define TOKEN_MUL     3
%define TOKEN_DIV     4
%define TOKEN_MOD     5
%define TOKEN_LPAREN  6
%define TOKEN_RPAREN  7
%define TOKEN_EOF     8
%define TOKEN_INVALID 255

; --- Status codes returned in dl by eval_expr / the parser -----------------
%define ERR_OK       0
%define ERR_INVALID  1           ; invalid input / illegal lexical character
%define ERR_OVERFLOW 2           ; signed overflow or INT64_MIN / -1
%define ERR_DIV_ZERO 3           ; division or modulo by zero
%define ERR_SYNTAX   4           ; malformed expression / unexpected token
%define ERR_PAREN    5           ; unbalanced parentheses

; --- Process exit codes (the contract a CI harness asserts on) -------------
%define EXIT_OK      0
%define EXIT_INPUT   1           ; bad input / I/O / illegal character
%define EXIT_ARITH   2           ; overflow, divide-by-zero, INT_MIN/-1
%define EXIT_PARSE   3           ; parse / syntax / parenthesis error

; --- 64-bit signed limits (two's complement) -------------------------------
%define INT64_MAX  0x7FFFFFFFFFFFFFFF   ; +9223372036854775807
%define INT64_MIN  0x8000000000000000   ; -9223372036854775808
; INT64_MAX / 10 and INT64_MAX % 10 — used to detect overflow one digit early
; while accumulating a decimal literal (rax*10 + d must stay <= INT64_MAX).
%define DEC_MAXDIV 922337203685477580
%define DEC_MAXREM 7

%endif ; CALC_INC
