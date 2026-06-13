# Calculadora x86-64 em Assembly · *freestanding*, sem libc

> **PT** · Uma calculadora **e** um avaliador de expressões infixas escritos em Assembly x86-64 puro para Linux — *freestanding* (zero libc), falando direto com o kernel por *syscalls* e ligado estaticamente com `ld`. O foco não é "fazer contas": é demonstrar, linha a linha, **como a máquina realmente age** — convenção de chamada, gestão de pilha, *flags* da CPU, complemento de dois e o tratamento dos casos de borda que normalmente quebram um programa em Assembly.
>
> **EN** · A calculator **and** an infix expression evaluator written in pure x86-64 assembly for Linux — *freestanding* (no libc), talking to the kernel directly through raw syscalls and statically linked with `ld`. The point isn't "doing math": it's showing, instruction by instruction, **how the machine actually behaves** — calling convention, stack discipline, CPU flags, two's-complement, and the edge cases that usually crash a hand-written assembly program.

---

## Visão geral / Overview

São dois modos, escolhidos na inicialização / Two modes, chosen at startup:

| Modo / Mode | O que faz / What it does |
|---|---|
| **1 — Calculadora** | Lê dois inteiros `int64` com sinal e imprime soma, subtração, multiplicação, divisão **e resto**, cada operação com guarda de *overflow* / divisão por zero. |
| **2 — Avaliador** | Lê uma expressão infixa como `3 + 4 * 2 - 10`, com precedência, parênteses e menos unário, e avalia com um *parser* recursivo descendente. |

Ambos os modos terminam imprimindo uma **inspeção de bits** do resultado: a representação binária de 64 bits (complemento de dois) e o `popcount` (número de bits ligados). / Both modes finish by printing a **bit inspection** of the result: its 64-bit two's-complement binary pattern and its `popcount`.

```text
=== Calculadora x86-64 (freestanding / no libc) ===
Modo / Mode:
  [1] Calculadora de dois operandos
  [2] Avaliador de expressoes (3 + 4 * 2 - 1)
Escolha / Choose: 2
Digite a expressao: (3 + 4) * 2 - 10
Resultado: 4
--- Inspecao de bits / Bit inspection ---
  bin = 0000000000000000000000000000000000000000000000000000000000000100
  bits set (popcount) = 1
```

---

## Por que este projeto impressiona / Why this matters

Este repositório começou como uma calculadora ingênua de arquivo único. A reescrita corrige **bugs reais e comprováveis** do código original e os transforma em demonstrações de domínio de baixo nível:

| Antes (bug real) / Original bug | Depois / Fixed & demonstrated |
|---|---|
| `int2str` imprimia **string vazia** para o valor `0`. | Caso `0` tratado explicitamente — emite exatamente `"0"`. |
| `int2str` usava `div` **sem sinal**: `-8` virava `18446744073709551608`. | `int2str_signed` trata sinal, negativos e o literal `INT64_MIN`. |
| Segundo número se perdia quando a entrada chegava "colada" no buffer. | `read_line` lê **byte a byte** e consome exatamente uma linha. |
| `str2int` lia **fora do buffer** (sem *bounds check*). | Índice comparado ao tamanho a cada iteração. |
| `+`, `-`, `*` faziam *wrap* silencioso no estouro. | Detecção de *overflow* com sinal via *flag* `OF` (`jo`). |
| `INT64_MIN / -1` derrubava o processo com `SIGFPE` (`#DE`). | Guarda explícita **antes** do `idiv`. |
| Letra no lugar de número → lixo. | Validação estrita de cada caractere; erro com código de saída. |

---

## Compilação e execução / Build & run

**Pré-requisitos / Prerequisites:** `nasm` (≥ 2.15), GNU `ld` (binutils). Nenhuma outra dependência. / no other dependencies.

```bash
make            # monta os 4 módulos e linka ./calc / assemble the 4 units and link ./calc
make test       # build + suíte de testes comportamentais / build + behavioural test suite
make inspect    # mostra o tipo do ELF e os símbolos globais / show ELF type and exported globals
make debug      # build com símbolos e abre o gdb / build with symbols and launch gdb
make clean
./calc
```

Manualmente / By hand:

```bash
nasm -f elf64 calc_main.asm -o calc_main.o
nasm -f elf64 calc_io.asm   -o calc_io.o
nasm -f elf64 calc_bits.asm -o calc_bits.o
nasm -f elf64 calc_eval.asm -o calc_eval.o
ld calc_main.o calc_io.o calc_bits.o calc_eval.o -o calc
```

O resultado é um ELF **estático**, sem *interpreter* dinâmico, que usa **apenas** os *syscalls* `read`, `write` e `exit`. / The result is a **static** ELF, no dynamic interpreter, using **only** the `read`, `write` and `exit` syscalls.

---

## Arquitetura / Architecture

Quatro unidades de tradução + um *header* compartilhado, ligadas pelo `ld`. A divisão em módulos não é estética: ela **força** uma interface `global`/`extern` explícita, exercita o *linker* ELF e mantém cada unidade testável isoladamente. / Four translation units plus a shared header, linked by `ld`. The split is not cosmetic: it **forces** an explicit `global`/`extern` interface, exercises the ELF linker, and keeps each unit independently testable.

```mermaid
flowchart TD
    INC["calc.inc<br/><i>ABI · syscalls · enums · macros</i><br/>(pure %defines, emits nothing)"]
    MAIN["calc_main.asm<br/><b>_start</b> · mode dispatch<br/>Phase 1 / Phase 2 · error→exit code"]
    IO["calc_io.asm<br/>read_line · print_* · str2int_signed · int2str_signed"]
    EVAL["calc_eval.asm<br/>tokenize · parse_expr/term/factor"]
    BITS["calc_bits.asm<br/>print_inspect · popcount64"]

    INC -. included by .-> MAIN
    INC -. included by .-> IO
    INC -. included by .-> EVAL
    INC -. included by .-> BITS

    MAIN -->|extern| IO
    MAIN -->|extern| EVAL
    MAIN -->|extern| BITS
    EVAL -->|tokenizes inline| EVAL
    BITS -->|extern| IO
```

| Arquivo / File | Responsabilidade / Responsibility |
|---|---|
| `calc.inc` | *Header* compartilhado: números de *syscall*, descritores, *enums* de *token*, códigos `ERR_*`/saída, limites de `int64`, o bloco de ABI documentado e a macro `EMIT_TOKEN`. Emite **zero** código/dados. |
| `calc_main.asm` | Ponto de entrada `_start`, menu de modo, Fase 1 (5 operações) e Fase 2 (avaliador), mapeamento de erro → mensagem (stderr) → código de saída. |
| `calc_io.asm` | Todo o I/O via *syscalls* e a conversão número ↔ string com sinal e *bounds-checked*. |
| `calc_eval.asm` | Lexer (máquina de estados) e *parser* recursivo descendente, com a aritmética segura embutida. |
| `calc_bits.asm` | Inspeção de bits: binário de 64 bits + `popcount` (`POPCNT` guardado por `CPUID`, com *fallback* de Kernighan). |

---

## A convenção de chamada / The calling convention (System V AMD64 ABI)

O Linux x86-64 usa a **System V AMD64 ABI**. Como não chamamos a libc, adotamos um **subconjunto estrito e documentado** dela, idêntico em todos os módulos (o contrato vive no topo de [`calc.inc`](calc.inc)). É isso que torna a ligação entre os arquivos segura. / Linux x86-64 uses the **System V AMD64 ABI**. Since we never call libc, we adopt a **strict, documented subset** of it, identical across every module (the contract lives at the top of [`calc.inc`](calc.inc)). That is what makes cross-file linking safe.

| Papel / Role | Registradores / Registers | Regra / Rule |
|---|---|---|
| **Argumentos / Arguments** | `rdi, rsi, rdx, rcx, r8, r9` | Da esquerda para a direita. *Caller-saved.* |
| **Retorno / Return value** | `rax` (e `rdx:rax` em 128 bits) | `dl` carrega o byte de status (`ERR_*`). |
| **Rascunho / Scratch** | `rax, rcx, rdx, rsi, rdi, r8–r11` | Livres para qualquer função; **nunca** preservados. |
| **Preservados / Callee-saved** | `rbx, rbp, r12, r13, r14, r15` | Quem usa **empilha na entrada e desempilha na saída**. |
| **Erro / Error flag** | `CF` (`stc`/`clc`) | Conversores de baixo nível sinalizam erro sem gastar registrador. |

> **DF (*direction flag*)** é assumido **zero**: a ABI garante `DF=0` na entrada do processo e nós nunca o alteramos, então `rep movsb` corre para frente sem precisar de `cld`. / `DF` is assumed clear: the ABI guarantees `DF=0` at process entry and we never touch it, so `rep movsb` runs forward with no `cld`.

### Quem guarda o quê / Who holds what

A escolha de registrador não é arbitrária — cada um tem um papel fixo, e os operandos vivem em registradores **preservados** justamente para **sobreviverem às chamadas de I/O**. / Register choice is deliberate — each has a fixed role, and operands live in **callee-saved** registers precisely so they **survive the I/O calls** between computing and printing.

| Registrador | Papel na calculadora / Role |
|---|---|
| `r12` | Operando 1 (Fase 1) · **ponteiro do *token* atual** no *parser* (avança de 16 em 16). |
| `r13` | Operando 2 (Fase 1). |
| `r14` | Soma / resultado salvo para a inspeção de bits. |
| `r15` | Resto da divisão. |
| `rbx` | Operando esquerdo corrente do *parser* · acumulador de magnitude na conversão. |
| `rax` | Acumulador / valor de retorno / caractere lido. |
| `rdx` (`dl`) | Resto do `idiv` · byte de status `ERR_*`. |
| `r10` | Índice de escrita de *tokens* (lexer). |
| `r9` | Dígito corrente (0–9). |

---

## Gestão de pilha e de I/O / Stack & I/O management

### A pilha *é* a pilha do *parser* / The machine stack **is** the parse stack

O avaliador não mantém pilha de operadores nem buffer de RPN. A **pilha de chamadas da CPU** faz esse papel: cada nível da gramática é uma função, e o operando esquerdo corrente sobrevive à recursão **de graça**, porque mora em `rbx` — um registrador *callee-saved* que toda função chamada preserva. / The evaluator keeps no operator stack and no RPN buffer. The **CPU call stack** plays that role: each grammar tier is a function, and the running left operand survives recursion **for free** because it lives in `rbx`, a callee-saved register every callee preserves.

```mermaid
sequenceDiagram
    autonumber
    participant K as Kernel
    participant M as _start (calc_main)
    participant IO as calc_io
    participant E as calc_eval
    participant B as calc_bits
    M->>IO: read_line(buf, cap)
    IO->>K: read(STDIN, &c, 1)  ⟲ byte a byte / byte by byte
    K-->>IO: 1 byte
    IO-->>M: length (newline consumido / consumed)
    M->>E: eval_expr(buf, len)
    E->>E: tokenize → recursive descent (call/ret = precedência)
    E-->>M: rax = result, dl = status
    M->>IO: print_labeled("Resultado: ", result)
    M->>B: print_inspect(result)
    B->>K: write(STDOUT, ...)
    M->>K: exit(code)
```

### I/O cru, sem stdio / Raw I/O, no stdio

* **`read_line` lê um byte por *syscall***. Parece ineficiente, mas é o que **garante** consumir exatamente uma linha (até o `\n` inclusive) e deixar o resto no *stream* — exatamente o bug que existia quando dois números chegavam juntos no buffer. Há *bounds check* a cada byte e terminação em `NUL`. / Reading one byte per syscall is what **guarantees** consuming exactly one line and leaving the rest in the stream — the precise bug that existed when two numbers arrived in one buffered read.
* **Diagnósticos vão para o `stderr` (fd 2)**, nunca para o `stdout`, para não contaminar o resultado. / Diagnostics go to `stderr`, never `stdout`.

---

## Algoritmo do avaliador / Evaluator algorithm

Gramática (a precedência é codificada **estruturalmente** por qual função chama qual) / Grammar (precedence is encoded **structurally** by which function calls which):

```ebnf
expr   := term   ( ('+' | '-') term   )*      ; associatividade à esquerda
term   := factor ( ('*' | '/' | '%') factor)* ; associatividade à esquerda
factor := NUMBER | '(' expr ')' | ('-' | '+') factor
```

```mermaid
flowchart LR
    EXPR["parse_expr<br/>+  -"] --> TERM["parse_term<br/>*  /  %"]
    TERM --> FACTOR["parse_factor<br/>número · unário · ( )"]
    FACTOR -- "'(' expr ')'" --> EXPR
    FACTOR -- "unário - / +" --> FACTOR
```

**Por que recursivo descendente e não *shunting-yard*?** Em Assembly, `call`/`ret` mapeia um-para-um nos níveis de precedência: nenhuma pilha de operadores, nenhum buffer de RPN, nenhuma tabela de precedência. A própria recursão *bare-metal* é a demonstração de controle de fluxo. / **Why recursive descent over shunting-yard?** `call`/`ret` maps one-to-one onto precedence tiers: no operator stack, no RPN buffer, no precedence table. Bare-metal recursion is itself the control-flow showcase.

| Operador | Precedência | Associatividade | Tratado em |
|---|---|---|---|
| `+`  `-` (binário) | 1 (menor) | esquerda | `parse_expr` |
| `*`  `/`  `%` | 2 | esquerda | `parse_term` |
| `-`  `+` (unário) | 3 | direita | `parse_factor` |
| `( )` | — | agrupamento | `parse_factor` → `parse_expr` |

O menos unário é desambiguado **estruturalmente**: só `parse_factor` consome um `-`/`+` antes de um operando, então `3 - -4` vira `3 - (-4) = 7`. / Unary minus is disambiguated **structurally**: only `parse_factor` consumes a leading sign, so `3 - -4` parses as `3 - (-4) = 7`.

### O lexer como máquina de estados / The tokenizer as a state machine

```mermaid
stateDiagram-v2
    [*] --> Scan
    Scan --> Scan: espaço/tab/CR (skip)
    Scan --> Number: dígito 0-9
    Number --> Number: dígito (acumula, guarda overflow)
    Number --> Scan: fim do número (emite TOKEN_NUMBER)
    Scan --> Op: operador + - * / % ( )
    Op --> Scan: emite token de 1 byte
    Scan --> EOF: fim de linha / NUL / fim do buffer
    Scan --> Error: caractere ilegal (CF=1)
    EOF --> [*]: emite sentinela TOKEN_EOF
    Error --> [*]
```

A sentinela `TOKEN_EOF` é sempre anexada, então o *parser* nunca precisa de *bounds check* — ele para no `EOF`. O índice de varredura é comparado ao tamanho a cada iteração (a correção da leitura fora do buffer). / The `TOKEN_EOF` sentinel is always appended, so the parser never needs a bounds check — it stops at `EOF`. The scan index is checked against the length every iteration (the out-of-bounds fix).

---

## Domínio de bits / Bit-mastery notes ("escovar bit")

Cada item abaixo está comentado no ponto exato do código. / Each item below is commented at its exact spot in the code.

* **Detecção de *overflow* com sinal** — `add`/`sub`/`imul` seguidos **imediatamente** de `jo`. Usamos a *flag* `OF` (overflow com sinal), **não** `CF` (carry sem sinal); a ordem importa, pois qualquer instrução que mexa nas *flags* entre a conta e o `jo` invalidaria o teste. / Signed overflow via `OF` and `jo`, placed immediately after the op.
* **A armadilha `INT64_MIN / -1`** — o quociente verdadeiro `2^63` não cabe em 64 bits e `idiv` lança `#DE` (`SIGFPE`). Guardamos com `cmp` **antes** de `cqo`/`idiv`. / The one `idiv` input that raises `#DE`, guarded before the divide.
* **Extensão de sinal** — `cqo` preenche `rdx:rax` a partir do bit de sinal de `rax` antes de cada `idiv` (o bug original fazia `div` sem sinal). / `cqo` sign-extends into `rdx:rax` before signed `idiv`.
* **O perigo do complemento de dois** — `neg` de `0x8000000000000000` resulta nele mesmo; por isso `int2str_signed` imprime o literal `-9223372036854775808` em vez de negar. / `neg` of `INT64_MIN` is itself; handled with a literal.
* **`×10` por `LEA`** — `lea rax,[rax+rax*4]` (×5) seguido de `add rax,rax` (×2) faz a multiplicação por 10 via aritmética de endereço, sem `imul`. / `×10` via `LEA` address arithmetic.
* **Teste de sinal pela *flag*** — `test rax,rax; js …` lê o bit mais significativo sem máscara. / Sign test via `SF`.
* **`POPCNT` com checagem de recurso** — `CPUID` (folha 1, `ECX` bit 23) decide entre o `POPCNT` em hardware e o *fallback* de Kernighan (`x &= x-1`), evitando `#UD` em CPUs antigas. / `POPCNT` gated by `CPUID`, with a Kernighan fallback.

---

## Conversão ASCII ↔ inteiro / ASCII ↔ integer conversion

**`str2int_signed` (string → `int64`):** aceita `[espaço] [+|-] dígitos [espaço]`, exige pelo menos um dígito e **rejeita** qualquer outro caractere. O acumulador é checado contra o estouro **um dígito antes**: comparamos com `INT64_MAX/10` e, no limite, com o último dígito permitido (`7` para positivos, `8` para o magnitude de `INT64_MIN`). Assim a faixa inteira de `int64` — inclusive `INT64_MIN` — é representável, e nunca há *wrap* silencioso. / Accepts an optional sign and digits, requires at least one digit, rejects anything else, and overflow-checks the accumulator one digit early so the full `int64` range (including `INT64_MIN`) is representable with no silent wrap.

**`int2str_signed` (`int64` → string):** trata três armadilhas explicitamente — o `0` (emite um único `'0'`), os negativos (prefixo `-` + magnitude) e `INT64_MIN` (copia o literal, pois negá-lo estoura). Os dígitos saem do menos significativo para o mais significativo, então são **empilhados** e desempilhados em ordem inversa. / Handles zero, negatives and the `INT64_MIN` literal; digits are pushed LSB-first and popped in reverse.

---

## Tratamento de erros e casos de borda / Error handling & edge cases

Toda falha é reportada no `stderr` com uma mensagem e um **código de saída** estável — nunca um *crash*. / Every failure is reported on `stderr` with a message and a stable **exit code** — never a crash.

```mermaid
flowchart TD
    IN[entrada / input] --> V{válido? / valid?}
    V -- não / no --> E1["stderr + exit 1<br/>entrada / caractere inválido"]
    V -- sim / yes --> C{computa / compute}
    C -- overflow · /0 · INT_MIN/-1 --> E2["stderr + exit 2<br/>erro aritmético"]
    C -- parênteses · token solto --> E3["stderr + exit 3<br/>erro de sintaxe"]
    C -- ok --> OK["stdout: resultado + bits<br/>exit 0"]
```

| Código / Code | Significado / Meaning | Exemplos / Examples |
|:---:|---|---|
| `0` | Sucesso / Success | qualquer cálculo válido |
| `1` | Entrada inválida / Bad input / I/O | `abc`, caractere ilegal (`3 $ 4`), entrada vazia (EOF) |
| `2` | Erro aritmético / Arithmetic | *overflow* (`INT64_MAX + 1`), `10 / 0`, `INT64_MIN / -1` |
| `3` | Erro de sintaxe / Parse | `((1+2)`, `1+2)`, expressão vazia |

**Divisão por zero** é interceptada com um `test`/`cmp` **antes** do `idiv`, e a armadilha `INT64_MIN / -1` é bloqueada **antes** do `cqo` — em nenhum caso a CPU chega a levantar `#DE`. **Validação de caracteres** acontece na leitura: cada byte fora de `[0-9]`, do sinal ou dos operadores conhecidos é rejeitado, e o índice de varredura nunca passa do fim do buffer. / Division by zero is caught **before** `idiv`, and `INT64_MIN / -1` **before** `cqo`; the CPU never raises `#DE`. Character validation happens at read time, and the scan index never runs past the buffer.

---

## Testes / Testing

`tests/run.sh` monta o binário e roda 23 casos de comportamento, cada um conduzindo o `stdin` via `printf`, conferindo *substrings* na saída combinada (`stdout`+`stderr`) e **afirmando o código de saída**. Qualquer falha faz o *script* sair com código não-zero (e o CI fica vermelho). / Builds the binary and runs 23 behavioural cases; each drives `stdin`, checks output substrings and **asserts the exit code**. Any failure makes the script exit non-zero (CI goes red).

```bash
make test
```

Cobertura inclui: impressão com sinal (inclusive `INT64_MIN` e `0`), negativos, *overflow* em `+`/`-`/`*`, divisão por zero, `INT64_MIN/-1`, precedência, associatividade à esquerda, parênteses, menos unário, sinal do módulo, caractere inválido, parênteses desbalanceados e expressão vazia. / Coverage: signed print (incl. `INT64_MIN`/`0`), negatives, overflow on `+`/`-`/`*`, divide-by-zero, `INT64_MIN/-1`, precedence, left-associativity, parentheses, unary minus, modulo sign, illegal character, unbalanced parentheses and empty expression.

---

## Integração contínua / CI

`.github/workflows/build-test.yml` roda em cada *push*/PR no `ubuntu-latest`: instala `nasm`+`binutils`, executa `make` e `make test`, faz uma checagem de sanidade do ELF (`file`, `objdump -t`) e publica o binário como artefato. / Runs on every push/PR on `ubuntu-latest`: installs the toolchain, runs `make` and `make test`, does an ELF/symbol sanity check and uploads the binary as an artifact.

---

## Depuração / Debugging

```bash
make debug                     # gdb com símbolos / gdb with symbols
gdb ./calc                     # b parse_term · run · info registers · stepi
objdump -d calc                # desmontagem / disassembly
objdump -t calc | grep ' g '   # símbolos globais exportados / exported globals
strace -e trace=read,write,exit ./calc   # confirma o conjunto mínimo de syscalls
```

---

## Limitações e trabalho futuro / Limitations & future work

* Aritmética é **`int64` com sinal**; não há ponto flutuante nem *big integers*. / Signed `int64` only; no floats or big integers.
* O avaliador é puramente aritmético (`+ - * / %`, parênteses, menos unário) — operadores *bitwise* foram **deixados de fora da gramática de propósito**, para manter o escopo enxuto; o domínio de bits é demonstrado na inspeção do resultado. / The grammar is arithmetic by design; bitwise ops are intentionally out of scope.
* Um literal no modo expressão é limitado a `INT64_MAX` de magnitude (o `INT64_MIN` literal é alcançável por aritmética, p.ex. `-9223372036854775807 - 1`). / Expression literals are bounded by `INT64_MAX`.
* Extensões naturais: REPL multi-linha, exponenciação, *big-int*. / Natural extensions: a multi-line REPL, exponentiation, big-int.

---

## Autor / Author

**Munique Alves Pacheco Feitoza**

## Licença / License

**GNU General Public License v2.0** — texto completo em [LICENSE](LICENSE). / **GNU GPL v2.0** — full text in [LICENSE](LICENSE).
