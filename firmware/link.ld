/* 64 KiB RAM: code/data below 0xE000, results block at 0xE000, stack from 0x10000 down */
MEMORY
{
  RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 0xE000
}

ENTRY(_start)

SECTIONS
{
  .text : {
    *(.text.start)
    *(.text .text.*)
  } > RAM

  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > RAM
  .data   : { *(.data .data.* .sdata .sdata.*) } > RAM

  .bss (NOLOAD) : ALIGN(4) {
    __bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    __bss_end = .;
  } > RAM

  /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}
