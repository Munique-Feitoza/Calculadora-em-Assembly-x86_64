# Calculadora em Assembly x86_64 para Linux

## Descrição

Este projeto implementa uma calculadora simples em Assembly x86_64 para Linux que lê dois números inteiros digitados pelo usuário via terminal e exibe o resultado das quatro operações básicas: soma, subtração, multiplicação e divisão.

O programa trata também a divisão por zero, exibindo uma mensagem de erro adequada.

---

## Funcionalidades

* Leitura de dois números inteiros via terminal
* Conversão de entrada ASCII para inteiro
* Realiza soma, subtração, multiplicação e divisão
* Conversão do resultado para string ASCII para exibição
* Impressão dos resultados com os nomes das operações
* Tratamento de divisão por zero

---

## Requisitos

* Sistema operacional Linux 64 bits
* NASM (Netwide Assembler) instalado
* Linker ld disponível

---

## Como compilar

No terminal, execute os comandos:
```
nasm -f elf64 calc.asm -o calc.o
ld calc.o -o calc
```

### Como executar

1. Execute o programa no terminal:
```
./calc
```

2. Digite os dois números solicitados e veja o resultado das operações:
```
Digite o primeiro numero: 10
Digite o segundo numero: 2
Soma: 12
Subtracao: 8
Multiplicacao: 20
Divisao: 5
```

---

## Estrutura do código

* Entrada e saída: feita via syscalls Linux (read e write)
* Conversão de string para inteiro: função str2int
* Conversão de inteiro para string: função int2str
* Impressão formatada: funções print_msg e print_msg_nl
* Tratamento de erro: divisão por zero exibindo mensagem de erro

---

## Referências

* Documentação do NASM: https://www.nasm.us/doc/
* Syscalls Linux: https://syscalls.kernelgrok.com/
* Guia básico de Assembly x86_64 para Linux

---

## Autor

Munique Alves Pacheco Feitoza