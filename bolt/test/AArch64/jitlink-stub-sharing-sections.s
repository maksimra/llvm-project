## Once final addresses are known, hot and cold fragments can share a stub.
## Calls through an alias must reach the same destination too.

# REQUIRES: system-linux

# RUN: llvm-mc -filetype=obj -triple=aarch64-unknown-linux %s -o %t.o
# RUN: ld.lld --emit-relocs -e caller %t.o -o %t.exe
# RUN: link_fdata --no-lbr %s %t.exe %t.fdata
# RUN: llvm-strip --strip-unneeded %t.exe
# RUN: llvm-bolt %t.exe -o %t.bolt --data=%t.fdata --split-functions \
# RUN:   --funcs=caller --turn-off-stubs --lite=0 --align-functions=16 \
# RUN:   --custom-allocation-vma=0x40000000 --use-gnu-stack \
# RUN:   --print-stub-stats \
# RUN:   | FileCheck %s --check-prefix=STATS

## Each section reserves a slot for callee. Only one is materialized. The
## third reservation is for the direct hot-to-cold branch and remains unused.
# STATS: BOLT-INFO: JITLink stubs: slots=3 unused=2 short-adrp=1 long-mov=0 shared=2
# RUN: llvm-objdump -d --no-show-raw-insn \
# RUN:   --disassemble-symbols=caller,caller.cold.0 %t.bolt | FileCheck %s
# CHECK: Disassembly of section .text:
# CHECK-LABEL: <caller>:
# CHECK-NEXT: bl 0x[[#%x,STUB:]]
# CHECK: Disassembly of section .text.cold:
# CHECK-LABEL: <caller.cold.0>:
# CHECK-NEXT: bl 0x[[#STUB]]
# CHECK-NEXT: bl 0x[[#STUB]]

## Disabling sharing also prevents reuse once the section addresses are known.
# RUN: llvm-bolt %t.exe -o %t.unshared --data=%t.fdata --split-functions \
# RUN:   --funcs=caller --turn-off-stubs --lite=0 --align-functions=16 \
# RUN:   --custom-allocation-vma=0x40000000 --use-gnu-stack \
# RUN:   --no-stub-sharing --print-stub-stats \
# RUN:   | FileCheck %s --check-prefix=UNSHARED
# UNSHARED: BOLT-INFO: JITLink stubs: slots=4 unused=1 short-adrp=3 long-mov=0 shared=0
# RUN: llvm-objdump -d --no-show-raw-insn \
# RUN:   --disassemble-symbols=caller,caller.cold.0 %t.unshared \
# RUN:   | FileCheck %s --check-prefix=UNSHARED-CODE
# UNSHARED-CODE-LABEL: <caller.cold.0>:
# UNSHARED-CODE-NEXT: bl 0x[[#%x,COLD_STUB:]]
# UNSHARED-CODE-NEXT: bl 0x[[#COLD_STUB + 12]]

.text
.globl caller
.type caller, %function
caller:
.hot:
# FDATA: 1 caller #.hot# 100
  bl callee
  cbz x0, .cold
.hotret:
# FDATA: 1 caller #.hotret# 100
  ret
.cold:
  bl callee_alias
  bl callee_alias
  .rept 8
  add x1, x1, #1
  .endr
  ret
.size caller, .-caller

.globl callee
.globl callee_alias
.type callee, %function
callee:
callee_alias:
  mov w0, #1
  ret
.size callee, .-callee
