# Makefile — freestanding x86-64 NASM calculator
# `make`        build ./calc
# `make test`   build, then run the behavioural test harness
# `make clean`  remove objects and binary
# `make debug`  build with symbols and drop into gdb
# `make inspect`build, then show the ELF type and exported global symbols

AS       := nasm
# -Wall keeps every useful diagnostic on. The two suppressed classes are NASM
# noting that a RIP-relative/absolute reference crosses from .text into
# .data/.bss; in a small statically-linked non-PIE executable every section is
# well within the 32-bit displacement window, so they are benign by construction.
ASFLAGS  := -f elf64 -g -F dwarf -Wall -w-reloc-rel-dword -w-reloc-abs-dword
LD       := ld
LDFLAGS  :=

BIN      := calc
OBJS     := calc_main.o calc_io.o calc_bits.o calc_eval.o

.PHONY: all test clean debug inspect

all: $(BIN)

$(BIN): $(OBJS)
	$(LD) $(LDFLAGS) $(OBJS) -o $@

# Every object depends on the shared header: editing calc.inc rebuilds all.
%.o: %.asm calc.inc
	$(AS) $(ASFLAGS) $< -o $@

test: all
	@bash tests/run.sh

inspect: all
	@file $(BIN)
	@echo "--- global symbols ---"
	@objdump -t $(BIN) | grep -E ' g  *F| g  *O| g ' | grep -v UND || true

debug: ASFLAGS += -O0
debug: all
	gdb ./$(BIN)

clean:
	rm -f $(OBJS) $(BIN)
