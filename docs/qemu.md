# Symbian OS QEMU EKA2 (Syborg)

---

## 1. Status

| Subsystem / Metric | Status | Details |
| :--- | :--- | :--- |
| **Toolchain & Build System** | 🟢 **Healthy** | Dockerized SBSv2 / GCCE 4.6.3 cross-compilation active; `rombuild` generating bootable ROM images. |
| **Emulator Environment** | 🟢 **Healthy** | Custom QEMU 0.9.1 (`syborg.dtb`, Cortex-A8, dual-UART, NVMemory) running stably. |
| **Early Kernel Boot** | 🟢 **Healthy** | Bootstrap, nanokernel timer (`百万 ticks`), memory mapping, and hardware IRQs functioning properly. |
| **Kernel Extensions** | 🟢 **Healthy** | `exstart.dll`, `pipelib.ldd`, and `SVPSnapDriverFactory` successfully loaded and executed live. |
| **Process Model & MMU** | 🟢 **Healthy** | Secondary user process (`efile.exe`) created; TTBR0/MMU translation and user mode entry (`CPSR=0x00000010`) validated. |
| **User Mode Execution** | 🟢 **Healthy** | `efile.exe` user-space runtime verified: active scheduler, filesystem initialization, heap allocations, and thread creation execute without stack corruption or descriptor panics. |

---

## 2. Key Milestones & Resolved Blockers

1. **GCCE ABI Bug in Naked Methods Returning Structs (Resolved):**
   - **Patch:** [0001-gcce-naked-struct-return-in-cdes8-cdes16.patch](file:///home/bradley/symbian-build/qemu/patches/oss.FCL.sf.os.kernelhwsrv/0001-gcce-naked-struct-return-in-cdes8-cdes16.patch)
   - **Cause:** GCC 4.6.3 struct-return prologue bug in naked assembly functions corrupting register `r3`.
   - **Resolution:** Replaced signatures with `extern "C" EXPORT_C __NAKED__ void` symbol definitions in [cdes8.cia](file:///home/bradley/symbian-build/repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/common/arm/cdes8.cia) and [cdes16.cia](file:///home/bradley/symbian-build/repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/common/arm/cdes16.cia). Completely eliminated `Des8PanicBadDesType` (`FAULT: KERN 4`).

2. **C++ Static Initializers in Kernel Extensions (Resolved):**
   - **Fix:** Rebuilt `evar.lib`, `eext.lib`, and `edev.lib` entry libraries with `__call_init_array()`.
   - **Resolution:** `exstart.dll` C++ static objects construct cleanly, enabling `StartSecondaryDfc` to launch the secondary process (`efile.exe`).

3. **Integer Division Infinite Recursion (Resolved):**
   - **Source:** [qemu/stubs/aeabi_div.s](file:///home/bradley/symbian-build/qemu/stubs/aeabi_div.s)
   - **Cause:** ARMv5 lacks hardware divide (`sdiv`). The C `/` operator in `drtaeabi.c` generated recursive calls to `__aeabi_idiv`, blowing the 24 KB user stack at `0x8010eeb0` (`DFAR=0x00404ff8`).
   - **Resolution:** Provided standard ARM non-recursive assembly implementations of `__aeabi_idiv`, `__aeabi_uidiv`, `__aeabi_idivmod`, and `__aeabi_uidivmod` with default ELF visibility.

4. **Sound SC Driver Missing Ordinal Panic (Resolved):**
   - **Cause:** `esoundsc.ldd` imported ordinal 664 (`__aeabi_idiv0`) marked `ABSENT` in `ekern.exe`, triggering a panic during driver initialization.
   - **Resolution:** Commented out non-essential audio drivers (`esoundsc.ldd` and `_syborg_soundsc.pdd`) in [qemu/rom/syborg.oby](file:///home/bradley/symbian-build/qemu/rom/syborg.oby).

5. **C++ Static Initializers in User-Space Executables (Resolved):**
   - **Fix:** Rebuilt userland entry libraries [eexe.lib](file:///home/bradley/symbian-build/qemu/scripts/build-rom.sh) and `edll.lib` with `__call_init_array()` enabled, and fixed a missing closing brace in [uc_exe.cia](file:///home/bradley/symbian-build/repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_exe.cia).
   - **Resolution:** Relinked `efile.exe` against the new `eexe.lib`. Global objects like `TheDefaultPath` (`TFileName`) now have their constructors run at startup, eliminating the descriptor overflow panic `ETDes16Overflow` (`USER 11`).

6. **EABI Virtual Table Offsets for Active Scheduler (Resolved):**
   - **Patch:** [0002-euser-gcce-fixes.patch](file:///home/bradley/symbian-build/qemu/patches/oss.FCL.sf.os.kernelhwsrv/0002-euser-gcce-fixes.patch)
   - **Cause:** In [uc_std.h](file:///home/bradley/symbian-build/repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_std.h), `#ifdef __GCC32__` preceded `#elif defined(__EABI__)`. For GCCE, which defines both macros, it selected legacy GCC 2.95 vtable offsets (`_CACTIVE_RUNL_OFFSET_ = 20` instead of 16), causing `CActiveScheduler::DoRunL` to call `CActive::RunError` instead of `RunL()`, resulting in `FSRV-ERR 1`.
   - **Resolution:** Guarded legacy definitions with `#if defined(__GCC32__) && !defined(__EABI__)`, ensuring correct ARM EABI vtable offsets (`RunL = 16`, `DoCancel = 12`).

---

## 3. Reproducible Build Pipeline

All emulator and ROM artifacts are orchestrated via [qemu/Makefile](file:///home/bradley/symbian-build/qemu/Makefile). Build and runtime outputs are strictly contained in `out/`:

```
symbian-build/
├── out/                        # Git-ignored build artifacts
│   ├── host/                   # Custom QEMU 0.9.1 binary and host prefix
│   ├── rom/                    # Rebuilt entry libs, logs, and syborg.img
│   └── run/                    # Runtime working dir (serial.log, nvmemory)
├── qemu/
│   ├── Makefile                # Unified entry point
│   ├── patches/                # Submodule patch series (apply-patches.sh)
│   ├── rom/                    # ROM building assets (syborg.oby, chk_hook.c)
│   ├── scripts/                # Modular build scripts (qemu, rom, stubs, test)
│   ├── stubs/                  # EABI runtime stubs (drtaeabi, dfpaeabi, aeabi_div)
│   └── tools/                  # RSP debugging tools (gdbstub.py, probe.py)
```

### Quick Commands

- **Build everything & run test:**
  ```bash
  make -C qemu all
  ```
- **Apply patches:**
  ```bash
  make -C qemu patches
  ```
- **Build emulator only:**
  ```bash
  make -C qemu qemu
  ```
- **Build ROM image only:**
  ```bash
  make -C qemu rom
  ```
- **Run headless smoke test:**
  ```bash
  make -C qemu test TIMEOUT=10
  ```
- **Run interactively:**
  ```bash
  make -C qemu run
  ```
