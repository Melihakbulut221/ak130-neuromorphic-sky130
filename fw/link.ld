MEMORY { ram (rwx) : ORIGIN = 0x00000000, LENGTH = 0x1000 }
SECTIONS {
    .text : { *(.init) *(.text*) *(.rodata*) *(.srodata*) } > ram
    .data : { *(.data*) *(.sdata*) } > ram
    .bss  : { *(.bss*) *(.sbss*) *(COMMON) } > ram
}
