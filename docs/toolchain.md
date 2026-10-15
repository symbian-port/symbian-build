# Symbian Toolchains & Build Tools Reference

This document provides technical documentation on the compilers, host build tools, and target runtime libraries used to build the Symbian OS Foundation Code Line on Linux.

---

## 1. Overview & Architecture

Building Symbian OS on Linux without commercial toolchain dependencies (such as ARM RVCT) requires a dual-compiler strategy:
1. **Host Compiler (TOOLS2)**: Native 32-bit Linux GCC (`gcc`/`g++ -m32`) used to compile Symbian host build tools (`elf2e32`, `rcomp`, `checklib`).
2. **Target Cross-Compiler (GCCE)**: GNU EABI/BPABI cross-toolchain (`arm-none-symbianelf-*`) used to compile ARM target binaries (`.dll`, `.exe`, `.ldd`, `.dso`).

```mermaid
graph TD
    subgraph Host Tools [Linux Host x86 - TOOLS2]
        SRC_TOOLS[Tools Source /sftools] --> GCC_HOST[Linux GCC 4.8 -m32]
        GCC_HOST --> ELF2E32[elf2e32]
        GCC_HOST --> RCOMP[rcomp]
        GCC_HOST --> CHECKLIB[checklib]
    end

    subgraph Target Build [ARM Target - GCCE]
        SRC_EKA2[EKA2 Kernel & euser Source] --> GCCE[arm-none-symbianelf-g++]
        GCCE --> ELF_SYM[ELF Object Files .sym]
        ELF_SYM --> ELF2E32
        ELF2E32 --> TARGET_BIN[Symbian Target Binaries .dll / .exe / .dso]
    end
```

---

## 2. GCCE Target Toolchain (`arm-none-symbianelf`)

Symbian's open-source ARM compiler configuration is referred to as **GCCE**. It uses Mentor Graphics CodeSourcery Lite targeting `arm-none-symbianelf` (GCC 4.6.3, binutils 2.21, EABI/BPABI).

### Key Toolchain Binaries
- `arm-none-symbianelf-gcc` / `arm-none-symbianelf-g++`: Cross-compiler
- `arm-none-symbianelf-as`: Target assembler
- `arm-none-symbianelf-ld`: Target linker (configured with Symbian BPABI script `armsymbian.x`)
- `arm-none-symbianelf-ar`: Target archive manager
- `arm-none-symbianelf-readelf` / `arm-none-symbianelf-nm`: Binary symbol inspectors

### Toolchain Location & Caching
- **Docker Archive**: `/workspace/docker/gcce-toolchain.tar.bz2` (downloaded on demand via `docker/download_toolchain.sh`, cached on host, extracted on first run)
- **Container Path**: `/opt/symbian/toolchains/gcce/bin` (automatically exported to `PATH`)

---

## 3. Host Build Tools (TOOLS2)

Symbian host build tools run on the Linux build host to prepare assets and process compiler output into Symbian file formats:

| Tool | Source Directory | Description |
| :--- | :--- | :--- |
| `elf2e32` | `/sftools/dev/build/e32tools/elf2e32` | Converts ELF executables and shared objects into Symbian E32 format (`.exe`, `.dll`). Exports `.dso` stubs and `.lib` import libraries based on `.def` export definitions. |
| `rcomp` | `/sftools/dev/build/bintools/rcomp` | Resource compiler converting `.rss` definitions into binary Symbian `.rsc` files. |
| `checklib` | `/sftools/dev/build/bintools/checklib` | Validates DLL export tables against frozen `.def` specifications. |

### Caching Host Tools
Built host tools are automatically cached in `/workspace/.epoc32_tools/` on the host filesystem. Subsequent container starts immediately restore these tools into `/epoc32/tools/`, eliminating rebuild overhead.

---

## 4. Key Engineering Fixes for Linux GCCE Compilation

### A. Missing `_Unwind_*` Exception Symbols
**Problem:** In Raptor's default `gcce.xml`, target link commands omitted GCC exception handling libraries, producing undefined references to `_Unwind_GetDataRelBase`, `_Unwind_GetRegionStart`, and related runtime unwinding symbols.
**Fix:** Updated `LINKER_DEFAULT_LIBS` in `gcce.xml` to:
```xml
-Wl,--start-group -lsupc++ -lgcc_eh -lgcc -Wl,--end-group
```

### B. Dynamic Offset in Constant Expressions (`_FOFF_DYNAMIC`)
**Problem:** GCC 4.6 rejects non-constant expressions in `_FOFF(HBufC8, iBuf[aMaxLength])` inside `des8.cpp` and `des16.cpp`.
**Fix:** Replaced with `_FOFF_DYNAMIC` macro introduced specifically for dynamic-length descriptors per Symbian release note `ou1cimx1#516845`.

### C. CIA Assembly Name Mangling & EABI Substitutions
**Problem:** Symbian Compiler-Independent Assembler (`e32cia.h`) historically used obsolete GCC 2.95 ATPCS mangling when `defined(__GCC32__)`. Additionally, Itanium ABI substitution indices for `Mem::Compare` used `S0_i` instead of `S1_i`.
**Fix:** Guarded legacy mangling branches with `!defined(__EABI__)` and corrected substitution indices in `e32cia.h`.

### D. Uninitialized Writable Data in DLLs (`__CTOR_LIST__`)
**Problem:** `elf2e32` returned `Error E1028: DLL contains uninitialized writable data` due to 16 bytes in `.bss`. These symbols were `__CTOR_LIST__` and `__DTOR_LIST__` declared `extern` in `uc_dll.cpp` and pulled from `libgcc.a(_ctors.o)`.
**Fix:** Under `__EABI__`, defined empty constructor and destructor lists as `static const` in `.rodata`, ensuring `.bss` remains zero bytes.

### E. EABI Compiler Support Stubs
**Problem:** Missing ARM EABI compiler runtime stub libraries (`dfpaeabi.dso`, `drtaeabi.dso`, `scppnwdl.dso`).
**Fix:** Automated generation of `.dso` stubs from frozen `.def` definitions in `entrypoint.sh` using `prepdef.pl` and `elf2e32`.

---

## 5. Build Commands Reference

```bash
# Build host tools (TOOLS2)
symbian-build tools

# Build User Library (euser)
symbian-build userlib armv5_udeb
symbian-build userlib armv5_urel

# Build EKA2 Kernel & System Base
symbian-build kernel armv5_udeb
symbian-build kernel armv5_urel
```
