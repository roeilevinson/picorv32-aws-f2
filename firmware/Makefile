CROSS   ?= riscv64-unknown-elf-
CC      := $(CROSS)gcc
OBJCOPY := $(CROSS)objcopy
OBJDUMP := $(CROSS)objdump

CFLAGS  := -march=rv32im -mabi=ilp32 -O2 -ffreestanding -fno-builtin -nostdlib -Wall -Werror
LDFLAGS := -march=rv32im -mabi=ilp32 -nostdlib -T link.ld -Wl,--gc-sections

all: fw.bin fw.hex fw.lst

fw.elf: start.S main.c link.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ start.S main.c

fw.bin: fw.elf
	$(OBJCOPY) -O binary $< $@

# One 32-bit little-endian word per line, for $readmemh in simulation
fw.hex: fw.bin
	python3 -c "import sys,struct; d=open('$<','rb').read(); d+=b'\0'*(-len(d)%4); print('\n'.join('%08x'%w for w in struct.unpack('<%dI'%(len(d)//4),d)))" > $@

fw.lst: fw.elf
	$(OBJDUMP) -d $< > $@

clean:
	rm -f fw.elf fw.bin fw.hex fw.lst

.PHONY: all clean
