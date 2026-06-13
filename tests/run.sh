#!/usr/bin/env bash
# tests/run.sh — build + behavioural test harness.
# Each case pipes a stdin script into ./calc, then asserts on the process exit
# code and on substrings that must appear in the combined stdout+stderr.
# The script exits non-zero if any case fails, so CI goes red on regressions.
set -u
cd "$(dirname "$0")/.." || exit 2

BIN=./calc
PASS=0
FAIL=0

build() {
    echo "==> Building"
    make --no-print-directory clean >/dev/null 2>&1
    if ! make --no-print-directory all; then
        echo "BUILD FAILED"
        exit 2
    fi
    echo
}

# run_case <name> <stdin> <expected_exit> <substr> [<substr> ...]
run_case() {
    local name="$1" input="$2" want_exit="$3"
    shift 3
    local out rc ok=1 s
    out="$(printf '%b' "$input" | "$BIN" 2>&1)"
    rc=$?
    [[ "$rc" -eq "$want_exit" ]] || ok=0
    for s in "$@"; do
        [[ "$out" == *"$s"* ]] || ok=0
    done
    if [[ $ok -eq 1 ]]; then
        printf 'PASS  %-22s (exit %d)\n' "$name" "$rc"
        PASS=$((PASS + 1))
    else
        printf 'FAIL  %-22s (exit %d, wanted %d)\n' "$name" "$rc" "$want_exit"
        printf '  --- output ---\n%s\n  --------------\n' "$out"
        FAIL=$((FAIL + 1))
    fi
}

build

# ---- Phase 1: two-operand calculator -------------------------------------
run_case p1-add-suite      '1\n5\n10\n'   0  "Soma: 15" "Subtracao: -5" "Multiplicacao: 50" "Divisao: 0" "Resto: 5"
run_case p1-zero-print     '1\n0\n7\n'    0  "Soma: 7" "Multiplicacao: 0"
run_case p1-negative       '1\n2\n10\n'   0  "Subtracao: -8"
run_case p1-div-zero       '1\n10\n0\n'   2  "Erro: divisao por zero"
run_case p1-overflow-add   '1\n9223372036854775807\n1\n'  2  "Erro: overflow aritmetico"
run_case p1-intmin-div     '1\n-9223372036854775808\n-1\n' 2  "Erro: overflow aritmetico"
run_case p1-invalid-input  '1\nabc\n5\n'  1  "Erro: entrada invalida"

# ---- Phase 2: expression evaluator ---------------------------------------
run_case p2-precedence     '2\n3 + 4 * 2 - 10\n'  0  "Resultado: 1"
run_case p2-parens         '2\n(3 + 4) * 2\n'     0  "Resultado: 14"
run_case p2-left-assoc     '2\n10 / 2 * 3\n'      0  "Resultado: 15"
run_case p2-unary-neg      '2\n-5 + 3\n'          0  "Resultado: -2"
run_case p2-unary-double   '2\n3 - -4\n'          0  "Resultado: 7"
run_case p2-modulo-sign    '2\n-7 % 3\n'          0  "Resultado: -1"
run_case p2-bare-number    '2\n42\n'              0  "Resultado: 42"
run_case p2-nested         '2\n((10+5)*2-3)/4\n'  0  "Resultado: 6"
run_case p2-int-min-print  '2\n-9223372036854775807 - 1\n' 0  "Resultado: -9223372036854775808"
run_case p2-div-zero       '2\n10 / 0\n'          2  "Erro: divisao por zero"
run_case p2-overflow       '2\n9223372036854775807 + 1\n' 2  "Erro: overflow aritmetico"
run_case p2-intmin-div     '2\n(-9223372036854775807 - 1) / -1\n' 2 "Erro: overflow aritmetico"
run_case p2-bad-char       '2\n3 $ 4\n'           1  "Erro: caractere invalido"
run_case p2-unmatched      '2\n((1+2)\n'          3  "Erro: parenteses desbalanceados"
run_case p2-trailing-paren '2\n1+2)\n'            3  "Erro: parenteses desbalanceados"
run_case p2-empty          '2\n\n'                3  "Erro: expressao invalida"

echo
echo "==> $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
