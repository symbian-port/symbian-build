# Symbian OS on QEMU EKA2 (Syborg)

---

## 1. Status

| Subsystem / Metric | Status | Details |
| :--- | :--- | :--- |
| **Toolchain & Build System** | Working | Dockerized SBSv2 / GCCE 4.6.3 cross-compilation active; `rombuild` generating bootable ROM images. |
| **Emulator Environment** | Working | Custom QEMU 0.9.1 (`syborg.dtb`, Cortex-A8, dual-UART, NVMemory) running stably with 64-bit host memory registration fixes. |
| **Early Kernel Boot** | Working | Bootstrap, nanokernel timer (`百万 ticks`), memory mapping, and hardware IRQs functioning properly. |
| **Kernel Extensions** | Working | `exstart.dll`, `pipelib.ldd`, and `SVPSnapDriverFactory` successfully loaded and executed live. |
| **Process Model & MMU** | Working | User processes (`efile.exe`, `eshell.exe`) created; TTBR0/MMU translation and user mode entry (`CPSR=0x00000010`) validated. |
| **Filesystem & Storage** | Working | Storage driver (`syborg_mednvmemory.pdd`) and FAT32 file system (`efat32.fsy`) mount virtual drives cleanly without descriptor faults. |
| **ARM EABI Exception Handling** | Working | Zero-WSD runtime stubs (`drtaeabi.dll`, `dfpaeabi.dll`) support table-based C++ unwinding (`__gnu_Unwind_Find_exidx`) and soft-float operations. |
| **Headless User Shell** | Working | System startup (`TSyborgFSStartup` in `estart.exe`) launches `eshell.exe` directly on serial console without requiring Window Server. |
| **Framebuffer GUI Shell** | Working | The GUI ROM starts Window Server and ESHELL at 768x640; QEMU exposes a crisp 2x-scaled framebuffer plus keyboard and pointer through loopback-only VNC. |

---

## 2. Architecture & Boot Flow

The Syborg emulator executes a customized Symbian OS EKA2 ROM built for ARMv5T / Cortex-A8:

```mermaid
flowchart TD
    subgraph Host["Host Environment (QEMU 0.9.1)"]
        QEMU["qemu-system-arm -M syborg"]
        PYDEV["Python Device Plugins\n(syborg_serial.py, syborg_nvmemorydevice.py)"]
        DTB["Device Tree (syborg.dtb)"]
        VNC["VNC Client\n(2x display zoom + input)"]
        QEMU --- PYDEV
        QEMU --- DTB
        VNC --- QEMU
    end

    subgraph KernelSpace["Kernel Space (Privileged)"]
        BOOT["syborg.s\n(Bootstrap Entry)"]
        EKERN["ekern.exe\n(Nanokernel & Memory Manager)"]
        EXSTART["exstart.dll\n(Extensions Initializer)"]
        DRV["Drivers & Extensions\n(pipelib.ldd, SVPSnapDriverFactory, syborg_mednvmemory.pdd)"]
        
        BOOT --> EKERN
        EKERN --> EXSTART
        EXSTART --> DRV
    end

    subgraph UserSpace["User Space (Unprivileged)"]
        EFILE["efile.exe\n(File Server)"]
        EFAT32["efat32.fsy\n(FAT32 Filesystem Plugin)"]
        ESTART["estart.exe\n(TSyborgFSStartup)"]
        ESHELL["eshell.exe\n(Interactive Console Shell)"]
        EWSRV["ewsrv.exe\n(Window Server, GUI ROM)"]
        ECONS["econs.dll / EKTRAN.DLL / EDISP.DLL\n(Framebuffer Console Stack)"]
        
        DRV -->|StartSecondaryDfc| EFILE
        EFILE --> EFAT32
        EFILE --> ESTART
        ESTART -->|Headless ROM| ESHELL
        ESTART -->|GUI ROM| EWSRV
        ESTART -->|After Window Server| ESHELL
        ESHELL -.-> ECONS
        ECONS --> EWSRV
    end

    subgraph RuntimeSupport["ARM EABI Runtime Support (Zero WSD)"]
        DRTAEABI["drtaeabi.dll\n(C++ Exception Handling & Unwinding)"]
        DFPAEABI["dfpaeabi.dll\n(Soft-Float Assembly Thunks)"]
        
        EFILE -.-> DRTAEABI
        ESTART -.-> DRTAEABI
        ESHELL -.-> DRTAEABI
        ESHELL -.-> DFPAEABI
    end

    QEMU --> BOOT
```

---

## 3. Key Milestones & Resolved Blockers

### 1. GCCE ABI Bug in Naked Methods Returning Structs
- **Patch:** [0001-gcce-naked-struct-return-in-cdes8-cdes16.patch](../qemu/patches/oss.FCL.sf.os.kernelhwsrv/0001-gcce-naked-struct-return-in-cdes8-cdes16.patch)
- **Cause:** GCC 4.6.3 struct-return prologue bug in naked assembly functions corrupting register `r3`.
- **Resolution:** Replaced signatures with `extern "C" EXPORT_C __NAKED__ void` symbol definitions in [cdes8.cia](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/common/arm/cdes8.cia) and [cdes16.cia](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/common/arm/cdes16.cia). Completely eliminated `Des8PanicBadDesType` (`FAULT: KERN 4`).

### 2. C++ Static Initializers in Kernel Extensions
- **Fix:** Rebuilt `evar.lib`, `eext.lib`, and `edev.lib` entry libraries with `__call_init_array()`.
- **Resolution:** `exstart.dll` C++ static objects construct cleanly, enabling `StartSecondaryDfc` to launch the secondary process (`efile.exe`).

### 3. Integer Division Infinite Recursion
- **Source:** [qemu/stubs/aeabi_div.s](../qemu/stubs/aeabi_div.s)
- **Cause:** ARMv5 lacks hardware divide (`sdiv`). The C `/` operator in `drtaeabi.c` generated recursive calls to `__aeabi_idiv`, blowing the 24 KB user stack at `0x8010eeb0` (`DFAR=0x00404ff8`).
- **Resolution:** Provided standard ARM non-recursive assembly implementations of `__aeabi_idiv`, `__aeabi_uidiv`, `__aeabi_idivmod`, and `__aeabi_uidivmod` with default ELF visibility.

### 4. Sound SC Driver Missing Ordinal Panic
- **Cause:** `esoundsc.ldd` imported ordinal 664 (`__aeabi_idiv0`) marked `ABSENT` in `ekern.exe`, triggering a panic during driver initialization.
- **Resolution:** Commented out non-essential audio drivers (`esoundsc.ldd` and `_syborg_soundsc.pdd`) in [qemu/rom/syborg.oby](../qemu/rom/syborg.oby).

### 5. C++ Static Initializers in User-Space Executables
- **Fix:** Rebuilt userland entry libraries [eexe.lib](../qemu/scripts/build-rom.sh) and `edll.lib` with `__call_init_array()` enabled, and fixed a missing closing brace in [uc_exe.cia](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_exe.cia).
- **Resolution:** Relinked `efile.exe` against the new `eexe.lib`. Global objects like `TheDefaultPath` (`TFileName`) now have their constructors run at startup, eliminating the descriptor overflow panic `ETDes16Overflow` (`USER 11`).

### 6. EABI Virtual Table Offsets for Active Scheduler
- **Patch:** [0002-euser-gcce-fixes.patch](../qemu/patches/oss.FCL.sf.os.kernelhwsrv/0002-euser-gcce-fixes.patch)
- **Cause:** In [uc_std.h](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_std.h), `#ifdef __GCC32__` preceded `#elif defined(__EABI__)`. For GCCE, which defines both macros, it selected legacy GCC 2.95 vtable offsets (`_CACTIVE_RUNL_OFFSET_ = 20` instead of 16), causing `CActiveScheduler::DoRunL` to call `CActive::RunError` instead of `RunL()`, resulting in `FSRV-ERR 1`.
- **Resolution:** Guarded legacy definitions with `#if defined(__GCC32__) && !defined(__EABI__)`, ensuring correct ARM EABI vtable offsets (`RunL = 16`, `DoCancel = 12`).

### 7. Zero Writable Static Data in Runtime Libraries (`dfpaeabi.dll` & `drtaeabi.dll`)
- **Requirement:** Symbian EKA2 ARMv5 ROMs require non-special shared DLLs to have zero writable static data (`Data size = 0, Bss size = 0`). ROM code executes in place (XIP), and per-process data segments for runtime stubs are strictly disallowed by `rombuild`.
- **Resolution (`dfpaeabi.dll`):** Implemented pure assembly thunks in [dfpaeabi.s](../qemu/stubs/dfpaeabi.s) where soft-float operations (`__aeabi_dadd`, `__aeabi_fadd`, `__aeabi_d2f`, etc.) jump to `__real_*` symbols extracted from GCC's `libgcc.a` via `objcopy --prefix-symbols=__real_`.
- **Resolution (`drtaeabi.dll`):** Eliminated all static globals and emergency buffers. Unwinding state uses Symbian Thread Local Storage (`UserSvr::DllTls` / `UserSvr::SetDllTls`), and dynamic allocations utilize `User::Alloc` / `User::Free`. Both DLLs achieve `Data size = 0, Bss size = 0`.

### 8. ARM EABI C++ Exception Handling & Unwinding Runtime (`drtaeabi.dll`)
- **Cause:** GCC 4.6.3 ARM EABI emits `.ARM.exidx` index tables and `.ARM.extab` unwinding bytecodes. When `User::Leave` or standard C++ `throw` occurred, runtime unwinding failed because the exception tables could not be discovered dynamically, causing `KERN-EXEC 3` faults.
- **Resolution:** In [drtaeabi.c](../qemu/stubs/drtaeabi.c), implemented `__gnu_Unwind_Find_exidx`:
  1. Queries `UserSvr::RomHeaderAddress()` to traverse the ROM exception search table.
  2. Parses the `Symbian$$CPP$$Exception$$Descriptor` embedded in E32 image headers for each loaded DLL and executable.
  3. Returns the `.ARM.exidx` base address and entry count for the offending PC.
  4. Implemented `__aeabi_unwind_cpp_pr0`, `pr1`, `__cxa_type_match`, and `__cxa_begin_cleanup` with default visibility to interface cleanly with `libsupc++` and `libgcc_eh`.

### 9. 64-bit Host Stack Smashing in QEMU `python-plugin.c`
- **Patch:** [0002-qemu-0.9.1-modern-host-and-headless-fixes.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0002-qemu-0.9.1-modern-host-and-headless-fixes.patch)
- **Cause:** In `symbian-qemu-0.9.1-12/qemu-symbian-svp/python-plugin.c`, `qemu_py_memregion_init` invoked `PyArg_ParseTupleAndKeywords` with format `"ll"` targeting two 32-bit `uint32_t` stack variables (`&base, &size`). On 64-bit Linux hosts, `"l"` writes 8-byte `long` values, corrupting the stack canary and triggering `*** stack smashing detected ***` upon initializing `syborg_nvmemorydevice`.
- **Diagnosis:** Trapped by hooking `__stack_chk_fail` with backtrace symbols in [chk_hook.c](../qemu/rom/chk_hook.c).
- **Resolution:** Redefined variables as `unsigned long base = 0, size = 0` and parsed with format `"kk"`.

### 10. Headless Shell Startup Architecture (`TSyborgFSStartup`)
- **Patch:** [0001-syborg-baseport-gcce-build-fixes.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0001-syborg-baseport-gcce-build-fixes.patch)
- **Cause:** Generic `TFSStartup::StartSystem()` in `estart.cpp` panics with `ELitNoWS` (`ESTART 17`) when `EWSRV.EXE` (Window Server) is absent in headless builds.
- **Resolution:** Overrode `StartSystem()` in `TSyborgFSStartup` in [estartmain.cpp](../repos/oss.FCL.sf.adapt.Qemu/baseport/syborg/estart/estartmain.cpp) to launch `eshell.exe` directly:
  ```cpp
  TInt TSyborgFSStartup::StartSystem()
      {
      TDriveList list;
      iFs.DriveList(list);
      _LIT(KEShell, "eshell.exe");
      if (CreateServer(list, KEShell))
          return KErrNone;
      return TFSStartup::StartSystem();
      }
  ```
- **Result:** ROM boots cleanly into an interactive Symbian console shell on the primary serial port.

### 11. Header Synchronization & `efat32.fsy` / `eshell.exe` Linking
- **Cause:** `efat32.fsy` suffered from undefined symbol `Mem::Compare` due to header divergence in `/epoc32/include/e32std.h` (which contained stale `#ifndef __GCC32__` from `Public_API`).
- **Resolution:** In [build-rom.sh](../qemu/scripts/build-rom.sh), added canonical synchronization from `/sf/os/kernelhwsrv/kernel/eka/include/*` to `/epoc32/include/`. Built both `efat32.fsy` and `eshell.exe` against the updated `edll.lib` / `eexe.lib` to ensure valid exception descriptors.

### 12. Headless Serial Console (`econs.dll`)
- **Cause:** `Console::NewL()` requires `econs.dll`, but the stock implementation depends on the absent Window Server. With no `econs.dll` in the ROM, ESHELL caught `KErrNotFound`, exited, and left QEMU idle.
- **Resolution:** Added a small [serial console implementation](../qemu/stubs/econs.cpp) that exports `NewConsole()` at ordinal 1, writes through the debug UART, and reads from Syborg UART 0 via `RBusDevComm`. The ROM now includes it and gives ESHELL the required `CommDD` capability.
- **Validation:** The smoke test requires the UART-open success message and the `ESHELL ... CFG=UREL` banner. A piped `echo` command was also executed successfully through QEMU stdin.

### 13. VNC Framebuffer Console

- **Patch:** [0003-qemu-vnc-framebuffer-console.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0003-qemu-vnc-framebuffer-console.patch)
- **Host display:** Re-enabled QEMU's VNC display selection and bridged it into the Syborg GUI host callbacks. Framebuffer resize/update events now reach VNC, while VNC keyboard and pointer events are routed to the Syborg input devices. Integer nearest-neighbor zoom makes the fixed 8x10 console font readable without blurring it.
- **Guest startup:** The GUI ROM includes `EWSRV.EXE`, the stock `econs.dll`, `EKTRAN.DLL`, and `EDISP.DLL`. `TSyborgFSStartup` starts Window Server before ESHELL so the shell opens in the framebuffer console.
- **Compatibility:** The existing `syborg.img`, `make run`, and serial smoke test remain headless. GUI mode uses the separate `syborg-gui.img` artifact.
- **Scope:** This is a graphical ESHELL console, not a full S60/Hb application environment.

---

## 4. Reproducible Build Pipeline

All emulator and ROM artifacts are orchestrated via [qemu/Makefile](../qemu/Makefile). Build and runtime outputs are strictly contained in `out/`:

```
symbian-build/
├── out/                        # Git-ignored build artifacts
│   ├── host/                   # Custom QEMU 0.9.1 binary and host prefix
│   ├── rom/                    # Entry libs, logs, syborg.img, and syborg-gui.img
│   ├── run/                    # Runtime working dir (serial.log, nvmemory)
│   └── stubs/                  # Compiled EABI stub objects and ELF DLLs
├── qemu/
│   ├── Makefile                # Unified entry point
│   ├── patches/                # Submodule patch series (apply-patches.sh)
│   ├── rom/                    # Headless and GUI ROM definitions
│   ├── scripts/                # Build, run, and smoke-test scripts
│   ├── stubs/                  # EABI runtime stubs (drtaeabi.c, dfpaeabi.s, aeabi_div.s, xleave.cpp)
│   └── tools/                  # RSP debugging tools (gdbstub.py, probe.py)
```

### Quick Commands

- **Build everything & run smoke test:**
  ```bash
  make -C qemu all
  ```
- **Apply and verify patches:**
  ```bash
  make -C qemu patches
  make -C qemu patches-check
  ```
- **Build emulator only:**
  ```bash
  make -C qemu qemu
  ```
- **Build ROM image only:**
  ```bash
  make -C qemu rom
  ```
- **Build the GUI ROM image:**
  ```bash
  make -C qemu rom-gui
  ```
- **Run headless smoke test:**
  ```bash
  make -C qemu test TIMEOUT=10
  ```
- **Boot interactively (console on current terminal):**
  ```bash
  make -C qemu run
  ```
- **Boot the framebuffer console over VNC:**
  ```bash
  make -C qemu run-gui
  vncviewer 127.0.0.1:5900
  ```
- **Run the automated GUI smoke test:**
  ```bash
  make -C qemu test-gui TIMEOUT=30
  ```

---

## 5. GUI Mode (VNC)

`make -C qemu run-gui` publishes the container's VNC server only on the host loopback interface. Use `VNC_PORT` if port 5900 is occupied:

```bash
make -C qemu run-gui VNC_PORT=5905
vncviewer 127.0.0.1:5905
```

The default `VNC_SCALE=2` turns the 768x640 guest framebuffer into a 1536x1280 VNC desktop. Select another integer zoom from 1 through 4 when starting QEMU:

```bash
make -C qemu run-gui VNC_SCALE=3
```

The legacy QEMU VNC server has no password or transport encryption. Do not expose it on a public interface. To use it from another machine, keep the loopback binding and create an SSH tunnel from the client:

```bash
ssh -L 5900:127.0.0.1:5900 user@qemu-host
vncviewer 127.0.0.1:5900
```

The GUI smoke test uses a dependency-free RFB client to verify the scaled framebuffer, rendered content, and a framebuffer change after keyboard/pointer input. Serial diagnostics remain available in `out/run/gui-serial.log`.

---

## 6. Smoke Test & Validation Milestones

The headless smoke test ([qemu/scripts/smoke-test.sh](../qemu/scripts/smoke-test.sh)) evaluates the booted system against six critical milestones:

1. **Virtual Hardware Initialized:** Dual Syborg UARTs and NVMemory device recognized.
2. **Kernel Extensions Loaded:** `SVPSNAPDRIVER` factory registered.
3. **User Mode Exception Unwinding Active:** `drtaeabi.dll` unwinds C++ exceptions with `[DRT] Find_exidx`.
4. **Storage Driver & Filesystem Initialized:** `syborg_mednvmemory.pdd` and `efat32.fsy` mount virtual storage.
5. **Serial Console Ready:** `econs.dll` opened Syborg UART 0 successfully.
6. **User Shell Initialized:** ESHELL printed its release banner and entered the command loop.

### Debugger & Serial Notes
- **Crash Debugger Line Discipline:** `CrashDebugger::Input` in `smondebug.cpp` ignores line feeds (`\n` / `0x0a`) and only terminates commands on carriage returns (`\r` / `0x0d`).
- **Default Password:** `"replacement"`.
