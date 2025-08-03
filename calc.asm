section .bss
    num1 resb 20          ; Buffer para entrada do 1º número
    num2 resb 20          ; Buffer para entrada do 2º número
    res_buf resb 20       ; Buffer para saída dos resultados (string)

section .data
    prompt1 db "Digite o primeiro numero: ", 0
    prompt1_len equ $ - prompt1

    prompt2 db "Digite o segundo numero: ", 0
    prompt2_len equ $ - prompt2

    soma_msg db "Soma: ", 0
    soma_msg_len equ $ - soma_msg

    sub_msg db "Subtracao: ", 0
    sub_msg_len equ $ - sub_msg

    mul_msg db "Multiplicacao: ", 0
    mul_msg_len equ $ - mul_msg

    div_msg db "Divisao: ", 0
    div_msg_len equ $ - div_msg

    div_zero_msg db "Erro: divisao por zero", 0
    div_zero_msg_len equ $ - div_zero_msg

    newline db 10         ; caractere de nova linha

section .text
    global _start

_start:
    ; --- Imprime prompt e lê o primeiro número ---
    mov rax, 1                  ; syscall write
    mov rdi, 1                  ; stdout
    mov rsi, prompt1
    mov rdx, prompt1_len
    syscall

    mov rax, 0                  ; syscall read
    mov rdi, 0                  ; stdin
    mov rsi, num1               ; buffer para armazenar número
    mov rdx, 20                 ; lê até 20 bytes
    syscall

    ; Converte string para número (inteiro)
    mov rsi, num1
    call str2int
    mov r12, rax                ; guarda num1 em r12

    ; --- Imprime prompt e lê o segundo número ---
    mov rax, 1
    mov rdi, 1
    mov rsi, prompt2
    mov rdx, prompt2_len
    syscall

    mov rax, 0
    mov rdi, 0
    mov rsi, num2
    mov rdx, 20
    syscall

    mov rsi, num2
    call str2int
    mov r13, rax                ; guarda num2 em r13

    ; --- Soma ---
    mov rax, r12
    add rax, r13
    mov rbx, rax                ; salva resultado da soma em rbx

    mov rsi, soma_msg
    mov rdx, soma_msg_len
    call print_msg              ; imprime "Soma: "

    mov rax, rbx
    call int2str                ; converte resultado para string em res_buf
    mov rsi, res_buf
    call print_msg_nl           ; imprime resultado + newline

    ; --- Subtracao ---
    mov rax, r12
    sub rax, r13
    mov rbx, rax

    mov rsi, sub_msg
    mov rdx, sub_msg_len
    call print_msg

    mov rax, rbx
    call int2str
    mov rsi, res_buf
    call print_msg_nl

    ; --- Multiplicacao ---
    mov rax, r12
    imul rax, r13
    mov rbx, rax

    mov rsi, mul_msg
    mov rdx, mul_msg_len
    call print_msg

    mov rax, rbx
    call int2str
    mov rsi, res_buf
    call print_msg_nl

    ; --- Divisao ---
    mov rsi, div_msg
    mov rdx, div_msg_len
    call print_msg

    cmp r13, 0                 ; verifica divisão por zero
    je div_zero

    mov rax, r12
    cqo                        ; estende rax para rdx:rax para divisão
    idiv r13                   ; divide rdx:rax por r13, quociente em rax
    mov rbx, rax

    mov rax, rbx
    call int2str
    mov rsi, res_buf
    call print_msg_nl
    jmp fim

div_zero:
    mov rsi, div_zero_msg
    mov rdx, div_zero_msg_len
    call print_msg_nl

fim:
    ; Sai do programa
    mov rax, 60
    xor rdi, rdi
    syscall

; -------------------------------
; Sub-rotinas auxiliares
; -------------------------------

; Converte string ASCII (em rsi) para inteiro (resultado em rax)
str2int:
    xor rax, rax               ; limpa rax (acumulador)
    xor rcx, rcx               ; índice = 0
.loop:
    mov bl, byte [rsi + rcx]   ; pega caractere atual
    cmp bl, 10                 ; verifica se é newline (enter)
    je .end
    cmp bl, 0                  ; ou final da string
    je .end
    sub bl, '0'                ; converte ASCII para número
    cmp bl, 9
    ja .end                   ; se não for dígito, termina conversão
    imul rax, rax, 10         ; multiplica acumulador por 10
    movzx rbx, bl             ; expande bl para 64 bits
    add rax, rbx              ; adiciona dígito atual ao acumulador
    inc rcx
    jmp .loop
.end:
    ret

; Converte inteiro em rax para string ASCII, salva em res_buf e deixa rsi apontando para string
int2str:
    mov rcx, 0
    mov rbx, 10
    mov rdi, res_buf          ; buffer de saída
    mov rsi, rdi              ; salvar início da string em rsi
    cmp rax, 0
    jne .conv_loop
    mov byte [rdi], '0'      ; se zero, escreve '0'
    mov rcx, 1
    jmp .done

.conv_loop:
    xor rdx, rdx
    div rbx                  ; divide rax por 10; quociente em rax, resto em rdx
    add rdx, '0'             ; converte resto para ASCII
    push rdx                 ; empilha caractere (inverte ordem)
    inc rcx
    test rax, rax
    jnz .conv_loop

    mov rdi, rsi             ; rdi aponta para início do buffer
.pop_loop:
    pop rdx
    mov [rdi], dl            ; escreve caractere
    inc rdi
    loop .pop_loop

.done:
    mov byte [rdi], 0        ; termina string com zero
    mov rsi, rsi             ; rsi aponta para início da string
    ret

; Imprime string de tamanho fixo (rsi=ponteiro, rdx=tamanho)
print_msg:
    mov rax, 1               ; syscall write
    mov rdi, 1               ; stdout
    syscall
    ret

; Imprime string terminada em zero (rsi=ponteiro) + newline
print_msg_nl:
    mov rdx, 0
.find_len:
    cmp byte [rsi + rdx], 0  ; acha tamanho da string
    je .len_found
    inc rdx
    jmp .find_len
.len_found:
    mov rax, 1               ; syscall write
    mov rdi, 1               ; stdout
    syscall

    mov rax, 1
    mov rdi, 1
    mov rsi, newline
    mov rdx, 1
    syscall
    ret
