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
| **Classic Full-System GUI** | Working | The isolated `syborg-system.img` target boots SSM, FBSERV/WServ, AppArc, AknCapServer and HWRM into an Avkon application launcher with nine Qt 4.7 demos and two Avkon SDK examples. `test-system` launches, checks and exits every one of them over VNC. It is intentionally not part of `all`. |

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
        ESTART -->|System ROM: SysStateMgr present| SSM["SSM → FBSERV/WServ → AppArc/AknCapServer"]
        SSM --> SHELL["syborgshell.exe\nAvkon application grid"]
        SHELL --> QT["Qt 4.7 raster demos\nDeform, WeatherInfo + 7 more"]
        SHELL --> AVKONAPPS["Avkon SDK examples\nNoughts and Crosses, HelloWorld"]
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

### 14. Reduced Classic System Image

- **Isolation:** `ROM_MODE=system` produces `out/rom/syborg-system.img`; the headless and framebuffer-console OBYs and targets are unchanged. `TSyborgFSStartup` delegates to generic full-system startup only when `z:\sys\bin\sysstatemgr.exe` exists.
- **Curated closure:** [syborg-system.oby](../qemu/rom/syborg-system.oby) is the reviewed QEMU overlay and [system-components.conf](../qemu/rom/system-components.conf) is the ordered build manifest. The assembler derives only available files from the proven StemKit closure, removes unavailable/MatrixMenu entries, enforces a 128 MiB ROM reservation, and rejects missing sources, duplicate destinations, and unresolved E32 imports before `rombuild`.
- **Startup:** StemKit starts WServ with `-NoShell`, waits for AppArc and AknCapServer, and launches `syborgshell.exe` as the critical UI. The launcher emits stable `SYBORGBOOT`/`SYBORGSHELL` diagnostics, enumerates visible AppArc applications, and supports pointer, arrow-key, and Enter activation.
- **Qt:** The build creates native `qmake`, `moc`, `rcc`, and `uic`, then the ARM QtCore, QtGui, QtNetwork, QtSvg, S60 and image plug-ins with raster rendering and no OpenGL. Only Qt Mobility bearer/location are requested.
- **Scope:** This milestone is a classic Avkon application environment. Telephony, audio/multimedia, Hb, and live guest networking are not started or supported.

### 15. Avkon Status Pane Prerequisites

- **Cause:** `CAknAppUi::BaseConstructL` in the launcher left with `KErrNotFound` while building the status pane. The `[DRT] Find_exidx` PCs after each throw form an unwind stack that maps to ROM modules through `ROMBUILD.LOG` and the `.map` files. That stack showed two blockers in turn: the battery pane could not open `z:\resource\apps\avkon2.mif`, and the idle-pane clock could not connect to the HW Resource Manager server. The system ROM now logs only the throw line ([milestone 30](#30-ui-latency)); build it with `DRT_TRACE=2` to get these stacks.
- **Icons:** The S60 icon sources were not released, and the build has no `bmconv`, `mifconv` or SVG rasterizer. [generate-placeholder-icons.py](../qemu/tools/generate-placeholder-icons.py) reads the public `.mbg` header and writes a version 2 MIF whose entries all redirect to blank, fully masked MBM bitmaps (the layout mifconv uses for BMP sources). [build-avkon-icons.sh](../qemu/scripts/build-avkon-icons.sh) generates `avkon2` and `callstatus` this way, so icons load but draw nothing. The StemKit closure already listed both `.mif` files. The overlay adds the `.mbm` files because rombuild ignores `auto-bitmap` lines.
- **HWRM:** The manifest now builds `HWRMServer.exe` (after exporting `commsdebugutility.h` and generating `hwrmcommon.dso`), the default light target modifier, and the adaptation `HWRMStubPlugins` ([patch](../qemu/patches/oss.FCL.sf.adapt.stubs/0001-hwrmstubplugins-build-for-armv5.patch): the stub `bld.inf` was WINSCW-only). A light-settings repository (`10200C8C`) supplies the keys that `CHWRMLightCommonData::ResetCenrepL` requires.
- **Launcher:** `CSyborgAppItem` called `CApaMaskedBitmap::NewL(NULL)`, which is the copy overload and dereferences its argument (`KERN-EXEC 3`). It now uses `NewLC()`.

### 16. GCCE `setjmp`/`longjmp` in Open C `libc.dll`

- **Patch:** [0002-libc-gcce-setjmp-longjmp-arm-path.patch](../qemu/patches/oss.FCL.sf.os.ossrv/0002-libc-gcce-setjmp-longjmp-arm-path.patch)
- **Cause:** As in milestone 6, [jmp_marm.cia](../repos/oss.FCL.sf.os.ossrv/genericopenlibs/openenvcore/libc/src/jmp_marm.cia) selected its GCC 2.95 THUMB variant because GCCE defines both `__MARM_THUMB__` and `__GCC32__`. In that variant the naked `longjmp` has no return instruction, so execution falls through into the next function (Thumb `abs`) in ARM state. `setjmp` also overwrites the callee-saved `r4`–`r7`. Qt's FreeType rasterizer uses `setjmp`/`longjmp`, so launching Deform killed the process with an undefined-instruction exception (`Exc 2`).
- **Resolution:** Both functions exclude `__EABI__` from the legacy path and use the ARM implementation, which ends in `bx lr`. The manifest now builds `libc.mmp` itself; previously only its import library was built and the DLL came from a cached, unreproducible build.
- **STDLIB:** [0003-estlib-gcce-setjmp-longjmp-arm-path.patch](../qemu/patches/oss.FCL.sf.os.ossrv/0003-estlib-gcce-setjmp-longjmp-arm-path.patch) makes the same change to the old `estlib.dll`, which the manifest now also builds. FreeType links estlib, and the THUMB `setjmp` corrupted `r4` across the cmap validator, which crashed FBSERV in `sfnt_load_face`.

### 17. Fonts and Qt Text Layout

- **Rasterizer:** The StemKit closure ships the DejaVu TrueType fonts but no rasterizer. It presumably relied on a non-public one, so FBSERV logged `LoadFontsL failed with error -5` for every font. Qt's in-process font store asks ECom for the FreeType rasterizer (`0x101F7F5E`), got `KErrNotFound`, and Deform left `main()` from its first `QGroupBox::setTitle()`. The manifest and overlay now build and install the open source `freetype.dll` plug-in.
- **HarfBuzz:** [0003-harfbuzz-no-packed-structs-on-symbian.patch](../qemu/patches/oss.FCL.sf.mw.qt/0003-harfbuzz-no-packed-structs-on-symbian.patch). HarfBuzz packs its structs for any `__GNUC__` compiler, but the RVCT builds never did. Under GCCE, `HB_NewFace` passed `&face->gdef` (offset 1) to `HB_Load_GDEF_Table`, and the word store faulted because the kernel enables alignment checking (`MMUCR_A`). Packing is now disabled on `__SYMBIAN32__`, so QtCore and QtGui must be rebuilt together.
- **Path clipping:** [0004-qpathclipper-clip-empty-subpath.patch](../qemu/patches/oss.FCL.sf.mw.qt/0004-qpathclipper-clip-empty-subpath.patch). When one edge clip removes a whole subpath, `intersectPath` clips the empty result again, and `clip<>()` called `elementAt()` on a path with no data. GCC used that undefined behaviour to hoist the load, which faulted at `NULL+4` while Deform animated. `clip<>()` now returns an empty result for paths with fewer than two elements.

### 18. Launcher Input and Smoke-Test Harness

- **Pointer scale:** [0005-syborg-pointer-absolute-x-scale.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0005-syborg-pointer-absolute-x-scale.patch). QEMU reports absolute pointer positions in 0–0x7fff on both axes, but an upstream change divided X by 0x6000. Every horizontal position was therefore stretched by 4/3: a click on the second launcher tile landed on the empty third slot, while the first tile happened to work. The driver also used an 8-bit fixed-point scale; at 480 pixels its vertical factor rounded from 3.75/256 to 3/256, mapping the screen onto only 384 rows. It now scales each absolute coordinate directly with integer arithmetic, so taps and the 640×480 framebuffer agree exactly.
- **Full-screen launcher:** Once `BaseConstructL` succeeded, `ClientRect()` excluded the status pane and softkeys. The launcher draws its own header and has no softkeys, so it now hides both and uses `ApplicationRect()`. `[SYBORGSHELL] rect=` records the geometry the VNC test assumes.
- **Harness:** `system-smoke-test.sh` waits for the whole QEMU process group to exit before starting the next boot, because the second case raced the first for VNC port 5900. `TIMEOUT` bounds both the VNC checker and QEMU, since `run-qemu.sh` honours the same variable.

---

## 4. Reproducible Build Pipeline

All emulator and ROM artifacts are orchestrated via [qemu/Makefile](../qemu/Makefile). Build and runtime outputs are strictly contained in `out/`:

```
symbian-build/
├── out/                        # Git-ignored build artifacts
│   ├── host/                   # Custom QEMU 0.9.1 binary and host prefix
│   ├── build/system/           # Qt and Qt Mobility shadow build trees
│   ├── rom/                    # Three ROMs plus preflight/build logs
│   ├── run/                    # Headless/console runtime state
│   │   ├── system/             # Persistent interactive system C: drive and log
│   │   └── system-test/        # Fresh isolated automated-test drives
│   └── stubs/                  # Compiled EABI stub objects and ELF DLLs
├── qemu/
│   ├── Makefile                # Unified entry point
│   ├── patches/                # Submodule patch series (apply-patches.sh)
│   ├── guest/syborgshell/      # Repository-owned Avkon launcher
│   ├── rom/                    # Headless, console-GUI, and system definitions
│   ├── scripts/                # Build, run, and smoke-test scripts
│   ├── stubs/                  # EABI runtime stubs (drtaeabi.c, dfpaeabi.s, aeabi_div.s, xleave.cpp)
│   └── tools/                  # RSP debugging (gdbstub.py, probe.py), VNC tests, latency and profiling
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
- **Build the full-system ROM (expensive and opt-in):**
  ```bash
  make -C qemu rom-system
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
- **Boot or test the classic system:**
  ```bash
  make -C qemu run-system
  vncviewer 127.0.0.1:5900
  make -C qemu test-system TIMEOUT=180
  ```
- **Measure UI latency on the classic system (optionally with a guest PC profile):**
  ```bash
  make -C qemu latency-system LABEL=mychange PROFILE=1
  python3 qemu/tools/system-latency.py --compare out/run/latency/baseline.json out/run/latency/mychange.json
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

### Full-system mode

The system build needs the same Docker/GCCE/SBSv2 prerequisites as the other ROMs, plus substantial free disk space and native build tools (`make`, GCC/G++, Perl and Python) for historical Qt. It is deliberately excluded from `make all`, `rom`, `run`, and `test`; invoke `rom-system` explicitly. Incremental release binaries and ROM resources are cached in `.epoc32_release/` and `.epoc32_data/`.

`run-system` reuses `VNC_PORT`, `VNC_SCALE`, and `QEMU_ARGS`. The full system uses the native 640×480 VGA Avkon layout, producing a 1280×960 VNC desktop at the default 2× zoom; the separate framebuffer-console ROM remains 768×640. The system's NVMemory-backed C: volume persists under `out/run/system/`; `test-system` instead creates and removes only mode-specific drives under `out/run/system-test/`. Serial output for an interactive run is `out/run/system/serial.log`. The system ROM carries a deterministic software-version fingerprint of its OBY and inputs, so AppArc discards only its cached application list when a rebuilt ROM is first booted on an existing C: drive.

Expected serial barriers are:

```text
[SYBORGBOOT] SSM READY
[SYBORGBOOT] FBSERV READY
[SYBORGBOOT] WSERV READY
[SYBORGBOOT] APPARC READY
[SYBORGBOOT] AKNCAPSERVER READY
[SYBORGSHELL] READY apps=...
```

Each following `SYBORGSHELL APP` line contains a stable tile index, UID and caption. Launches report their result, and the launcher logs `[SYBORGSHELL] FOREGROUND` each time it is back in front. Every application then reports its own marker:

| Caption | Source | Marker |
| :--- | :--- | :--- |
| deform | Qt `demos/deform` | `[DEFORM] READY` |
| weatherinfo | Qt Mobility `examples/weatherinfo` | `[WEATHERINFO] READY offline=1` |
| pathstroke | Qt `demos/pathstroke` | `[PATHSTROKE] READY` |
| gradients | Qt `demos/gradients` | `[GRADIENTS] READY` |
| raycasting | Qt `demos/embedded/raycasting` | `[RAYCASTING] READY` |
| animatedtiles | Qt `examples/animation/animatedtiles` | `[ANIMATEDTILES] READY` |
| padnavigator | Qt `examples/graphicsview/padnavigator` | `[PADNAVIGATOR] READY` |
| blurpicker | Qt `examples/effects/blurpicker` | `[BLURPICKER] READY` |
| tetrix | Qt `examples/widgets/tetrix` | `[TETRIX] READY` |
| Noughts and Crosses | S60 SDK `TouchEx/NoughtsAndCrosses` | `[NOUGHTSANDCROSSES] READY` |
| HelloWorld | S60 SDK `helloworldbasic` | `[HELLOWORLDBASIC] READY` |

WeatherInfo never discovers an IAP in this build. It renders bundled deterministic weather XML, uses its packaged `nmealog.txt` for the location action, and maps that sample position back to bundled weather data. QtNetwork and Mobility remain linked to preserve the historical UI/code path, but no guest network is required.

The same VNC warning applies: QEMU 0.9.1 provides neither authentication nor encryption. The Make target publishes only `127.0.0.1`; keep that binding and use an SSH tunnel for remote viewing.

If `rom-system` stops, use the last completed milestone and its log:

- `out/rom/logs/system/<component>.log`: native ECom/CenRep/graphics/SSM/AppArc/Avkon failure.
- `qt-configure.log` or `qt-host-*.log`: host Qt generator setup.
- `qt-arm-*.log`: one of the selected ARM Qt libraries or plug-ins.
- `qtmobility-*.log`, or `<app>-qmake.log` / `<app>-build.log` (including `demo_shared`): Mobility or Qt demo failure.
- `helloworldbasic.log` or `noughtsandcrosses.log`: Avkon example failure; these come from the component manifest.
- Preflight `MISSING`: a selected component did not export the historical ROM input.
- Preflight duplicate/import error: fix the OBY selection or build dependency; do not bypass it.
- Boot before `SYBORGBOOT`: inspect SSM/WServ serial output. Boot after those markers but without a demo marker usually means AppArc registration or a Qt plug-in/resource is absent.

---

## 6. Smoke Test & Validation Milestones

The headless smoke test ([qemu/scripts/smoke-test.sh](../qemu/scripts/smoke-test.sh)) evaluates the booted system against six critical milestones:

1. **Virtual Hardware Initialized:** Dual Syborg UARTs and NVMemory device recognized.
2. **Kernel Extensions Loaded:** `SVPSNAPDRIVER` factory registered.
3. **User Mode Exception Unwinding Active:** `drtaeabi.dll` unwinds C++ exceptions with `[DRT] Find_exidx`.
4. **Storage Driver & Filesystem Initialized:** `syborg_mednvmemory.pdd` and `efat32.fsy` mount virtual storage.
5. **Serial Console Ready:** `econs.dll` opened Syborg UART 0 successfully.
6. **User Shell Initialized:** ESHELL printed its release banner and entered the command loop.

The system smoke test runs separately. It checks the native 640×480 framebuffer before VNC scaling, all five `SYBORGBOOT` barriers, launcher tile diagnostics, and keyboard and pointer input. Deform (yellow lens gradient) and WeatherInfo (SVG sun, offline marker and Options menu) are launched by pointer in their own fresh boots. A third boot then runs all eleven applications in turn from the keyboard, as described in [milestone 28](#28-additional-applications-and-the-launchexit-sequence): each must emit its marker, draw its own content, and exit from its right softkey back to the launcher. A cold/warm pair on one isolated C: drive comes last. Existing headless and console-GUI tests remain unchanged.

### Debugger & Serial Notes
- **Crash Debugger Line Discipline:** `CrashDebugger::Input` in `smondebug.cpp` ignores line feeds (`\n` / `0x0a`) and only terminates commands on carriage returns (`\r` / `0x0d`).
- **Default Password:** `"replacement"`.

### 19. Splash Screen Release and Extended Arrow Keys

- **Splash:** The X over a white screen is `SplashScreen.exe` drawing its no-bitmap fallback. It covers every window until something sets `KPSUidStartup`/`KPSSplashShutdown` to `ESplashShutdown`, which S60 does from `Startup.exe`. This ROM has no Startup app, so the launcher stayed hidden for the splash's two-minute timeout although it was READY after a few seconds. `syborgshell` now sets the key once its window exists (this requires `WriteDeviceData`) and logs `[SYBORGSHELL] splash shutdown err=`.
- **Keyboard:** [0006-syborg-keyboard-map-extended-scancodes.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0006-syborg-keyboard-map-extended-scancodes.patch). QEMU sends the arrow, Home/End, PageUp/PageDown, Insert/Delete and keypad Enter keys as `E0`-prefixed scancodes, which `syborg_keyboard.py` reports as `0x80|code`. The driver mapped every such code to `EStdKeyNull`, so WServ delivered key up/down events with no translated `EEventKey`. Only the numeric-keypad arrows worked. The extended codes now map to the same keys as their keypad equivalents.
- **Harness:** Both bugs were hidden because the launcher check accepted any non-blank frame and any framebuffer change, and the splash timing out inside the test budget produced that change. `system-vnc-smoke.py` now requires the launcher's own background and tile-0 highlight, then requires Right to move the highlight to tile 1. `system-smoke-test.sh` also requires the splash-shutdown marker.

### 20. EABI 64-bit Integer Helpers in `drtaeabi.dll`

- **Cause:** [drtaeabi.c](../qemu/stubs/drtaeabi.c) exported `__aeabi_lmul`, `__aeabi_ldivmod`, `__aeabi_uldivmod` (and the 64-bit shift/compare helpers) as stubs returning 0. GCCE resolves these against `drtaeabi.dso`, so 36 ROM modules imported them, among them euser, the file server, WServ, FNTSTORE, GDI/BitGDI, Open C `libc` and QtCore/QtGui. Every 64-bit multiply or divide in those modules returned garbage. The visible symptom was `CWsScreenDevice::HorizontalTwipsToPixels()` returning 0: Qt requested every font at 0 px, so all labels rendered as 1-pixel dashes.
- **Resolution:** [aeabi_long.s](../qemu/stubs/aeabi_long.s) exports thunks under the frozen EABI names that branch to GCC's `libgcc.a` routines. [build-stubs.sh](../qemu/scripts/build-stubs.sh) extracts those with `objcopy --prefix-symbols=__real_`, as for `dfpaeabi.dll`. The prefix also renames their internal calls, so the closure includes `bpabi.o`, `_udivsi3.o` and `_dvmd_tls.o`. The ordinals do not change, so importers need no relink.

### 21. Framebuffer Twips

- **Cause:** `svpframebuffer` reported a fixed 1996×3550 twips (a 2.5-inch portrait panel), whatever resolution the board model set. At the original 768×640 system resolution that is about 550×260 DPI, so point-sized Qt fonts came out several times too large once 64-bit arithmetic worked.
- **Resolution:** [0007-svpframebuffer-twips-from-resolution.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0007-svpframebuffer-twips-from-resolution.patch) derives the size from the resolution at 15 twips per pixel (96 DPI). 9 pt is now 12 px.

### 22. Softkeys in a Flat Bottom Control Pane

- **Cause:** Avkon has no 768×640 layout and reuses the VGA landscape pack ([milestone 14](#14-reduced-classic-system-image)), whose layout screen is 640×480. Landscape defaulted to right-hand softkeys, which selects the *stacon* status-pane layouts. In stacon mode `CEikCba` covers the whole layout screen and cuts itself down to the two softkey areas with `RWindowBase::SetShape()`. The NGA WServ dropped shaped windows (`Bug 1863 - RWindowBase::SetShape() deprecated and non-functional`), so every application got an opaque black 640×480 CBA window over its content. Only the launcher escaped, because it hides its CBA.
- **Resolution:** [wsini.ini](../qemu/rom/wsini.ini) sets `S60_SCR_SOFTKEY_LOCATION1 bottom`. Avkon then maps the usual layout to `R_AVKON_STATUS_PANE_LAYOUT_USUAL_FLAT`, with the status pane at (0,0)-(640,41) and the CBA in the control pane at (0,439)-(640,480).

### 23. GCCE Double Word Order in euser Maths

- **Cause:** As in milestone 6, `e32def.h` selects its GCC 2.95 block with `__GCC32__ && __MARM__`, which GCCE also defines. That block defines `__DOUBLE_WORDS_SWAPPED__`, the FPA word order, but GCCE stores doubles in EABI little-endian word order. euser's machine-coded `TRealX` code ([uc_realx.cia](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_realx.cia)) and its `SReal64` constant tables therefore read every `TReal` with its halves swapped: `Math::Sqrt(2)` and `Math::Sin(0.5)` both returned 0. Qt on Symbian routes `qSqrt`, `qSin`, `qCos`, `qAtan2` and `qPow` through `Math::`. Radial gradients evaluated to NaN and showed only their first stop, and Deform's lens deformation threw vertices across the canvas. Rasterising those edges also consumed most of the CPU.
- **Resolution:** [0005-e32def-gcce-eabi-double-word-order.patch](../qemu/patches/oss.FCL.sf.os.kernelhwsrv/0005-e32def-gcce-eabi-double-word-order.patch) defines the macro only without `__EABI__`. Only euser uses it (`SDouble` has no users), so the rebuilt `_syborg_euser.dll` is sufficient.

### 24. Demo Rendering Checks and Timing

- **Harness:** Every bug in milestones 20-23 still produced a framebuffer change, so `system-vnc-smoke.py` now also requires content that only correct rendering produces: yellow lens-highlight pixels in Deform's canvas and the SVG sun in WeatherInfo's main pane.
- **Timing:** With continuous VNC polling, as any interactive viewer and the smoke test do, Deform draws about 2.5 s after launch and WeatherInfo completes about 9 s after launch. A client that requests a frame only every few seconds sees the UI advance far more slowly, so measure latency with continuous polling. The cause of that dependency has not been identified. *(Both observations were made through the VNC lag fixed in [milestone 26](#26-one-vnc-update-per-request).)*
- **Performance:** While Deform animates, the OpenWF reference compositor's software blending (`OWF_Image_Blend`, `OWF_Image_DestinationFormatConversion` in `libWFC.dll`, aliased as `libwfchwsyborg.dll`) takes over half of the CPU. *(The UI surface now bypasses composition; see [milestone 30](#30-ui-latency).)*
- **Remaining cosmetics:** The status pane and CBA draw magenta skin placeholders, and WeatherInfo's skin-less palette puts white `WindowText` on a white `Base`.

### 25. Options Menu Scroll Bar Without Skin Graphics

- **Cause:** Pressing WeatherInfo's Options softkey killed the application with `KERN-EXEC 3` (a data abort reading `0x10`). The menu pane's scroll bar draws its background, handle background and handle with `CAknDoubleSpanScrollIndicator::DrawTiled()`. That function fetches the head, middle and tail graphics with `AknsUtils::GetCachedMaskedBitmap()`, then calls `SizeInPixels()` on the middle bitmap. The [default skin](../qemu/rom/syborg-default-skin.txt) defines no items, so every lookup returns NULL. `CWindowGc::BitBltMasked()` already ignores a NULL bitmap, which left `CFbsBitmap::SizeInPixels()` as the first dereference.
- **Resolution:** [0008-doublespan-scroll-indicator-missing-skin-bitmap.patch](../qemu/patches/oss.FCL.sf.mw.classicui/0008-doublespan-scroll-indicator-missing-skin-bitmap.patch) uses an empty source rect when the middle bitmap is missing. The manifest already rebuilds `eikcoctl.dll`. The menu now opens, scrolls and runs its items. Without skin graphics it draws no background or scroll bar, the highlight is a plain white bar that hides the focused item's text, and a black block covers the area above the softkeys.
- **Harness:** The crash produced none of the fault strings the smoke test searched for. The serial log showed only `[QEMU-ABORT]` with the register dump, then EikSrv's `Program closed` notice. `system-smoke-test.sh` now treats `Program closed` as a fault. `system-vnc-smoke.py --options-menu` taps the left softkey, requires the menu's black item text, and picks the third row (Helsinki). It then requires the menu to close and the sun to render again.

### 26. One VNC Update per Request

- **Patch:** [0008-qemu-vnc-one-update-per-request.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0008-qemu-vnc-one-update-per-request.patch)
- **Cause:** QEMU 0.9.1's `vnc_update_client()` never cleared `need_update` after sending. After a client's first request, the server sent another update on every 30 ms refresh in which anything had changed. The smoke-test client reads one update per request, so while a demo animated it fell further behind with each refresh. In the launch sequence every application appeared one launch late: the frame after a launch showed the previous application, while the QEMU monitor (`xp` on the framebuffer) already showed the new pixels in guest memory. One request produced five queued updates; after the fix it produces one.
- **Resolution:** The server clears `need_update` once it has answered a request. Interactive viewers always issue a new incremental request after each update, so they are unaffected.
- **Consequence:** The timing figures and the polling dependency in [milestone 24](#24-demo-rendering-checks-and-timing) were measured through this lag.

### 27. Lost Alarm Exits in a Busy Guest

- **Patch:** [0009-qemu-alarm-exit-request.patch](../qemu/patches/oss.FCL.sf.adapt.Qemu/0009-qemu-alarm-exit-request.patch)
- **Cause:** The host alarm handler stops the CPU loop with `cpu_interrupt(CPU_INTERRUPT_EXIT)`, a read-modify-write of `env->interrupt_request`. When the signal lands inside device code's own read-modify-write of that field, the exit bit is lost. The dynticks alarm is one-shot and is rearmed only from the main loop, so the guest timer interrupts, serial output, VNC and the monitor all stopped. An idle guest recovers at its next `WFI`. PerfMon's CPU-load thread never idles, so QEMU hung at 100% host CPU within seconds of PerfMon starting. Under gdb, every sample was in translated code or `cpu_arm_exec`, running user-mode guest code, with `ALARM_FLAG_EXPIRED` and `event_pending` set but no exit request pending.
- **Resolution:** As later QEMU releases do, the handler also sets an `exit_request` flag that only it writes, and `cpu_exec` checks it before each translation block.

### 28. Additional Applications and the Launch/Exit Sequence

- **Applications:** Besides Deform and WeatherInfo, the image now contains seven Qt demos (pathstroke, gradients, raycasting, animatedtiles, padnavigator, blurpicker and tetrix) and two Avkon S60 SDK examples (Noughts and Crosses and HelloWorldBasic). `build_qmake_app` builds the Qt demos; the component manifest builds the examples with `sbs -p`, which skips their `mifconv` icon makefiles. StemKit's closure lists only Deform and WeatherInfo (gradients and blurpicker appear as `REM MISSING`), so the [overlay](../qemu/rom/syborg-system.oby) lists each application's executable, resource and AppArc registration. Both required-file checks name every executable, because the closure filter silently drops entries whose source is missing.
- **Reproducible Qt demo builds:** Deform linked `demo_shared.lib` and compiled from symlinks in its shadow build directory, but no build step produced either; both came from an earlier manual build. The build now builds `demos/shared` itself. `mirror_qmake_sources` links the project files and every moc, rcc and uic output into each shadow directory, because the symbian-sbsv2 generator compiles a shadow build from `SOURCEPATH .` while the generators write into the project directory.
- **S60 SDK examples:** [0001-s60ex-linux-include-case-and-platform-paths.patch](../qemu/patches/oss.FCL.sftools.depl.sdkcreationmdw.packaging/0001-s60ex-linux-include-case-and-platform-paths.patch). The examples were written on Windows: their mmp, resource and include names differ from the files' case, and their bare `\epoc32\include` paths predate the platform include layout. [0003-nac-avkon-stack-size.patch](../qemu/patches/oss.FCL.sftools.depl.sdkcreationmdw.packaging/0003-nac-avkon-stack-size.patch): Noughts and Crosses overflowed the default 8 KB stack in `AknLayoutUtils::LayoutMetricsRect` while building its first view (a data abort just above SP, in `TAknWindowComponentLayout`'s constructor). It now uses HelloWorldBasic's 20 KB.
- **Readiness markers:** [Qt 0005](../qemu/patches/oss.FCL.sf.mw.qt/0005-syborg-demo-readiness-markers.patch) and [SDK example 0002](../qemu/patches/oss.FCL.sftools.depl.sdkcreationmdw.packaging/0002-s60ex-syborg-readiness-markers.patch) print the markers listed in [Full-system mode](#full-system-mode).
- **Not included:**
  - The Qt calculator example rendered, but Qt never set its softkeys. It had no Exit, and the right softkey did nothing; the cause was not investigated.
  - PerfMon: this kernel reports `RThread::GetCpuTime()` as unsupported, so PerfMon falls back to a busy "NOPs" sampling thread that keeps the emulated CPU at 100%. Its startup note then took about 30 s to close, and after Exit the launcher stayed faded under PerfMon's data popup. It did find the QEMU bug in milestone 27.
- **Harness:** `system-smoke-test.sh` adds one boot that runs every application in turn with `system-vnc-smoke.py --sequence`. Each step works as follows:
  - Arrow keys move the launcher selection and Return launches it.
  - The `LAUNCH ... error=0` line and the application's marker must appear, and its content check must pass. The check stays inside the maximized application's content area and clear of the Avkon panes.
  - The harness waits until the right softkey shows a label, because Qt sets its softkeys only after the first frame and an earlier tap hits an empty button. It then taps it.
  - The launcher must log `[SYBORGSHELL] FOREGROUND` and own the 640×480 display again.
  - Three applications get an extra check: Tetrix taps Start and requires a falling piece in one of its seven colours, Noughts and Crosses plays the centre cell and requires a mark there, and HelloWorld's blank white view is followed by opening and cancelling its Options menu.
  - In this boot `TIMEOUT` is a per-application budget, and QEMU's own limit is scaled to match.
- **Remaining cosmetics:** Raycasting's title reports 0 FPS.

### 29. AppArc Cache Invalidation Across ROM Rebuilds

- **Symptom:** A fresh `test-system` drive showed all eleven applications, while the persistent interactive drive under `out/run/system/` continued to show only Deform and WeatherInfo after the ROM was rebuilt.
- **Cause:** AppArc restores `c:\private\10003a3f\AppsListCache\AppsList.bin` at boot and uses `SysUtil::GetSWVersion()` to detect firmware changes. The reduced image omitted `z:\resource\versions\sw.txt`, so AppArc persisted an empty version and treated every later ROM as the same firmware.
- **Resolution:** [generate-system-version.py](../qemu/tools/generate-system-version.py) hashes the flattened OBY and all of its ROM inputs and writes a deterministic UTF-16 software version. The system overlay installs it as `resource/versions/sw.txt`. A changed ROM now makes AppArc rebuild its application cache while keeping the rest of the persistent C: drive intact.

### 30. UI Latency

- **Measurement:** `make -C qemu latency-system LABEL=<name>` cold-boots the system ROM on a fresh drive and drives it with [system-latency.py](../qemu/tools/system-latency.py). Each interaction waits until the screen is quiet, sends one key or tap, and records the time to the first VNC frame that shows the result. It also records the serial bytes, leaves and QEMU host CPU that the interaction cost. Results go to `out/run/latency/<name>.json`, and `--compare A.json B.json` prints the change between two runs. The VNC scale defaults to 1.
  - `PROFILE=1` adds a guest PC profile. [QEMU patch 0010](../qemu/patches/oss.FCL.sf.adapt.Qemu/0010-qemu-perf-counters-and-pc-sampler.patch) samples PC, LR, CPSR and CONTEXTIDR at 1 kHz from the main loop (`QEMU_PCSAMPLE=<file>:<hz>`). [pcprof.py](../qemu/tools/pcprof.py) maps the samples to functions through `out/rom/ROMBUILD-system.LOG` and each module's `.sym`, per measurement window.
  - The same patch adds TLB flush counts per cp15 cause, fill counts and host ticks to the monitor's `info jit`. `QEMU_GUI_REFRESH_MS` and `QEMU_VNC_REFRESH_MS` override the 30 ms framebuffer and 33 ms VNC refresh ticks.
  - Latencies are quantized by the 30 ms framebuffer tick, so guest-side savings smaller than a tick show up in `cpu_ms` first.
- **Compositor fastpath:** [Graphics patch 0009](../qemu/patches/oss.FCL.sf.os.graphics/0009-openwfc-fastpath-premultiplied-ui-over-black.patch).
  - **Cause:** `WINDOWMODE Color16MA` asks for an ARGB_8888 UI surface, which the SgDriver cannot provide as a DirectGdi target, so WServ falls back to EColor16MAP (`[WSERV-STAGE] CreateRenderTargetL done mode=13`). Because the screen mode has alpha, the UI element has source transparency, and `WFC_FastpathCheckTransparency` accepts that only for XRGB sources. Every frame therefore went through the reference pipeline at full screen in Thumb code: clear, source conversion, crop and scale blits, blend and destination conversion. Then a full-frame copy followed, for about 1.97 MB and eight passes per frame.
  - **Resolution:** A premultiplied source over a black background, with no other contributing element, composes to exactly its own colours. The fastpath check now ignores source transparency in that case, and the HAL display path copies WServ's surface directly (`[WFC] fastpath on`). Composition comes back automatically on the next commit if another element appears.
- **Dirty-region copy:** [Graphics patch 0010](../qemu/patches/oss.FCL.sf.os.graphics/0010-openwfc-copy-dirty-region-and-wake-composer.patch).
  - The Surface Update Server's region was discarded (`(void)aRegion` in `surfacestream.cpp`). The stream now accumulates it, and the new export `SymbianStreamTakeDirtyRegion` (WFCinterop ordinal 55) hands it to the display channel. The display channel copies only those rectangles into the framebuffer. A changed stream, rotation, an update without a region, or more than eight rectangles still copies everything.
  - Copying less also means QEMU converts only the dirty framebuffer rows.
  - The composer used to pick up content updates only when its 15 ms wait expired, rounded up to the 10 ms nanokernel tick. The first update after a composition now wakes it.
- **Flicker buffer:** [wsini.ini](../qemu/rom/wsini.ini) drops the `flickerbuffer` render stage. The framebuffer is a separate copy that the compositor updates only after WServ ends a frame, so the extra off-screen buffer and its dirty-region copy bought nothing here. After each of these graphics changes, VNC captures of the launcher, HelloWorld and its open and closed Options menu were byte-identical to the original ROM's.
- **Launcher:** A highlight move used to redraw the whole full-screen control. It now redraws only the old and new tiles, unless the grid scrolls.
- **VNC:** [QEMU patch 0011](../qemu/patches/oss.FCL.sf.adapt.Qemu/0011-qemu-vnc-prompt-updates-and-nodelay.patch). An outstanding request is answered as soon as the framebuffer tick marks rows dirty, instead of at the next 33 ms VNC tick, and the client socket uses `TCP_NODELAY`. A 10 ms framebuffer tick would save about another 9 ms per interaction but doubles idle host CPU (6% to 12%), so the default stays 30 ms.
- **Serial trace:**
  - Each debug byte is one MMIO write handled in Python, and `drtaeabi.c` printed about a dozen lines for every `User::Leave`. That was 90 KB per HelloWorld launch and about 7% of the guest's busy time during launches.
  - `DRT_TRACE` (0 = fatal only, 1 = one line per throw, 2 = the full unwind trace) now selects the level. `build-rom.sh` uses 1 for the system ROM and 2 for the headless and console ROMs, whose smoke test checks the unwind trace. `make -C qemu rom-system DRT_TRACE=2` brings back the stacks used in [milestone 15](#15-avkon-status-pane-prerequisites).
- **Integer division:** `aeabi_div.s` ran a fixed 32-step loop for every division, which was up to 15% of the guest's busy time during WeatherInfo's background work. Its exports now branch to libgcc's CLZ-based routines, extracted with the `__real_` prefix as in [milestone 20](#20-eabi-64-bit-integer-helpers-in-drtaeabidll). A divide by zero still returns 0.
- **Results:** Medians in milliseconds at VNC scale 1, with p90 in brackets. A launch is a single sample per run, so its column gives the range over two runs. With these defaults an idle launcher costs about 6.5% of one host core.

  | Interaction | Before | After |
  | :--- | ---: | ---: |
  | Launcher Right/Left | 139 (166) | 29 (29) |
  | HelloWorld Options open | 642 (711) | 119 (120) |
  | HelloWorld Options Cancel | 133 (164) | 26 (27) |
  | WeatherInfo Options open | 989 (1112) | 89 (148) |
  | WeatherInfo pick Helsinki | 514 (530) | 90 (90) |
  | HelloWorld launch | 1363–1462 | 452–481 |
  | WeatherInfo launch | 3865–4212 | 2267–2410 |

- **Measured and not changed:**
  - Soft-float and euser's `TRealX` maths were below 4% of busy time in every scenario, so hardware VFP was not enabled; the kernel is still built without `__CPU_HAS_VFP` under GCCE.
  - TLB flushes cost under 0.5% of host time. A 1024-entry QEMU TLB reduced fills by only 4–9%, because most fills are refills after the full flushes on context switches, and it did not change latency.
  - Busy time roughly matches latency inside each measurement window, so the 10 ms nanokernel tick is not what the UI waits on.

### 31. VGA Full-System Geometry and Maximized Qt Demos

- **Cause:** The Syborg board advertised 768×640, but the released Avkon resources contain no layout at that size. Avkon selected its 640×480 VGA landscape pack, so status panes, softkeys and native application clients occupied only the top-left of the framebuffer. Several desktop-oriented Qt demos compounded this by calling plain `show()` at their size hint; BlurPicker explicitly fixed itself at 400×300.
- **Framebuffer:** [QEMU patch 0012](../qemu/patches/oss.FCL.sf.adapt.Qemu/0012-syborg-framebuffer-size-override.patch) lets the framebuffer plug-in take validated width and height overrides. `run-qemu.sh` sets those to 640×480 only in full-system mode, and [wsini.ini](../qemu/rom/wsini.ini) declares the same mode. The headless and framebuffer-console modes retain the board's 768×640 default.
- **Applications:** [Qt patch 0006](../qemu/patches/oss.FCL.sf.mw.qt/0006-syborg-demo-maximized-windows.patch) uses `showMaximized()` for Deform, PathStroke, Gradients, Animated Tiles, Pad Navigator, BlurPicker and Tetrix on Symbian. WeatherInfo and Raycasting already did so. Desktop builds keep their original window sizes.
- **Classic-only build:** [Classic UI patch 0009](../qemu/patches/oss.FCL.sf.mw.classicui/0009-eiksrvui-drop-hb-notification.patch) removes EikSrv's lone Hb device-dialog dependency. The reduced image does not ship HbCore or its dialog server, so a crashed application's notification is written to the serial log instead of pulling in an unusable UI stack.
- **Reduced UI services:** [Classic UI patch 0011](../qemu/patches/oss.FCL.sf.mw.classicui/0011-syborg-reduced-avkon-runtime.patch) rebuilds Avkon for the reduced ROM, disables emergency-call integration because QEMU has no phone service, and lets the status pane start without its optional universal-indicator popup. [StemKit patch 0006](../qemu/patches/oss.FCL.sf.incubator.stemkit/0006-eiksrvui-linux-paths-and-reduced-rom.patch) enables the same reduced-ROM configuration for EikSrv, which treats the absent alarm/telephony service as optional instead of panicking its system-critical UI thread; it also fixes the MMP's case-sensitive Classic UI paths.
- **Clean-host build:** [UI resources patch 0002](../qemu/patches/oss.FCL.sf.mw.uiresources/0002-sdc-standard-library-headers.patch) includes the C library declarations used by the default-skin generator, allowing its existing environment and string calls to compile on the current host toolchain. [Classic UI patch 0010](../qemu/patches/oss.FCL.sf.mw.classicui/0010-eikcoctl-gcce-link-fixes.patch) replaces an unresolved integer `abs()` call and emits the exported list-box font accessor out of line. The break-dependency builder also emits import stubs for DRMHelper, DrmRights and SBEClient, which this clean build exposed as missing optional libraries.
- **CAF runtime:** A clean image also exposed that AknSkinSrv opens protected skin files through Content Access Framework. Without CAF's default F32 agent it exited with `CAF 2`, AknCapServer could not connect to EikSrv, and the kernel stopped with `KERN 4`. The component manifest now builds and includes `f32agent.dll`, `f32agentui.dll` and their resources.
- **Harness:** The system smoke and latency clients now derive launcher geometry from the 640×480 system screen and require that framebuffer size before interacting with it. Content checks remain inside the Avkon client area, and Tetrix's Start tap follows its new maximized layout.

### 32. Qt Image-Format Plug-ins and BlurPicker Input

- **Cause:** BlurPicker ("Application Picker") started, but its circuit-board background was blank white and taps did nothing. Qt on Symbian finds plug-ins only through `.qtplugin` stub files under `\resource\qt\plugins\<type>\`; the DLLs in `sys/bin` are never scanned. Qt's `src/s60installs` project generates those stubs, but this build only compiles the plug-ins, so the closure filter silently dropped StemKit's stub entries. No image-format plug-in loaded, and every JPEG decoded to a null pixmap. Animated Tiles and Pad Navigator lost their JPEG backgrounds the same way. Separately, the Qt 4.7 demo turns its ring only on the Left and Right keys.
- **Plug-in stubs:** `build-system-components.sh` writes the stubs for the GIF, ICO, JPEG, MNG, SVG and TIFF image formats and the SVG icon engine after building them. `prepare-system-oby.sh` fails if the JPEG stub is missing from the generated OBY.
- **Touch:** [Qt patch 0007](../qemu/patches/oss.FCL.sf.mw.qt/0007-blurpicker-tap-to-rotate.patch) turns BlurPicker's ring when the view is tapped: the left half acts like Left and the right half like Right.
- **Harness:** The BlurPicker sequence entry now requires grey background pixels beside the ring and an orange icon in the front slot after a tap on the right half.

### 33. Animated Tiles Frame Rate

- **Symptom:** Animated Tiles moved its 64 tiles at 6–9 VNC frames per second, and its opening animation never played: the tiles stayed stacked in the centre until a button was tapped. QEMU used a full host core while the tiles moved. In guest PC profiles ([milestone 30](#30-ui-latency)), `fbserv.exe` took about 21% of the busy time and the kernel about 25%, creating and destroying bitmaps. WServ, the compositor and the display path each stayed under 5%.
- **Pixmap cache:** Each tile and button draws through a `DeviceCoordinateCache`. At the VGA view scale a tile's cache is a 58×61 ARGB pixmap and a button's is 56×56, about 970 KB in total. Qt on Symbian limits `QPixmapCache` to 1024 KB, so the least recently used entry was always the next item to draw. Every frame re-rendered all 64 tiles into new `CFbsBitmap`s.
- **Opening animation:** The 125 ms timer that starts the opening animation was started before the state machine's queued start. Qt's Symbian event dispatcher runs an expired timer ahead of posted events. While the cache thrashed, the timer expired first in every boot, and its timeout found no transition. With the larger cache alone the animation played.
- **Resolution:** [Qt patch 0008](../qemu/patches/oss.FCL.sf.mw.qt/0008-animatedtiles-pixmap-cache-and-timer-start.patch) raises the cache limit to 4 MB on Symbian, and it starts the timer from the state machine's `started()` signal.
- **Platform version:** `QSysInfo::s60Version()` derives the platform version from the name of `z:\system\install\Series60v*.sis`. The image had no such file, so Qt reported an unknown version and took its pre-Symbian^3 paths.
  - The skinless S60 style's window brush is not opaque, so Qt's windows are translucent. On those paths a translucent window gets a non-premultiplied `EColor16MA` backing store.
  - Qt's raster engine blended into it through its generic convert-and-store path, which took about 43% of the remaining busy time. WServ then premultiplied every blit again (`TMaToMap`, about 7%).
  - The overlay now installs a [version marker](../qemu/rom/Series60v5.2.sis), so every Qt application uses its Symbian^3 paths and gets `EColor16MAP` surfaces. Qt reads only the file's name, and the reduced ROM has no software installer that would parse a SIS stub, so the marker is a plain text file. `prepare-system-oby.sh` requires it.
  - The version also moves Qt's FEP input context, softkey icon masks and style checks to their S60 5.2 behaviour. Every application in `test-system` still passes.
- **Harness:** The Animated Tiles sequence entry now requires green logos on the right arc of the opening ellipse, which the centred stack never reaches.
- **Results:** Measured over the ellipse, figure-8, random and centred transitions, about 2.3 s each. VNC shows at most about 33 frames per second, the 30 ms framebuffer tick, so guest busy time shows the remaining headroom.

  | Image | VNC frames/s | Guest busy | fbserv share |
  | :--- | ---: | ---: | ---: |
  | Before | 7.3 | 98% | 21% |
  | Cache limit only | 29.3 | 90% | 0% |
  | Patch 0008 and version marker | 33.0 | 69% | 0% |

  The [latency run](#30-ui-latency) shows no regressions from the version marker. The Avkon HelloWorld example is unchanged. WeatherInfo's Options menu opens one framebuffer tick sooner (median 119 to 89 ms), and its interactions use 6–12% less guest CPU.

### 34. Demo "Show Source" Dialog and Text Palette

- **Symptom:** Tapping "Show Source" in any Arthur demo (Deform, Gradients, PathStroke) opened a viewport containing seemingly random floating keywords ("2010", "this", "2 1") on a blank white page, with no way to dismiss or close the window. Furthermore, selecting or dragging across any text blanked out the selected region completely.
- **Text Palette:** `ArthurFrame::showSource()` wraps highlighted code in plain `<html><pre>...</pre></html>` without setting an explicit font color or page background. In Qt on Symbian, `QS60Style` sets `QPalette::Text` to the theme text color, which is white/light on Avkon's dark background. `QTextBrowser`'s viewport base background defaults to white. Normal unstyled C++ text (identifiers, types, syntax, brackets) was therefore rendered white-on-white (invisible), leaving only explicit `<font color=...>` tokens (olive keywords, navy digits, red comments) visible across blank space.
- **Selection Palette:** Selecting or dragging pointer across text in `QTextBrowser` blanked out the selected region because `QS60Style::standardPalette()` defaults `QPalette::Highlight` and `QPalette::HighlightedText` to white (`#ffffff`) when no system skin theme is present.
- **Window Geometry and Dismissal:** The desktop implementation created `sourceViewer` as an unmanaged `Qt::Dialog` resized to 600×600. On the 640×480 Symbian screen this exceeded screen boundaries and lacked a close softkey or window title button.
- **Resolution:** [Qt patch 0009](../qemu/patches/oss.FCL.sf.mw.qt/0009-arthurwidgets-show-source-colors-and-window.patch):
  - Sets explicit `#000000` text color on the HTML `<body>` and `<pre>`, and assigns a palette with `QPalette::Base` white, `QPalette::Text` black, `QPalette::Highlight` blue (`#316ac5`), and `QPalette::HighlightedText` white to `sourceViewer`.
  - On Symbian, configures `sourceViewer` with `showMaximized()`, `Qt::WindowSoftkeysVisibleHint`, and a right softkey mapped to `QAction::NegativeSoftKey` ("Close") connected to `sourceViewer->close()`.

### 35. Tetrix Demo Palette, Touch Controls and Keypad Input

- **Symptom:** Tetrix launched, but appeared broken: all text labels (`NEXT`, `LEVEL`, `SCORE`, `LINES REMOVED`) and control buttons (`Start`, `Pause`, `Quit`) were completely invisible white text on a white canvas. Under Symbian's `QS60Style`, `QPalette::WindowText` and `QPalette::ButtonText` default to white (`#ffffff`), while `TetrixWindow` defaulted to a white background and the default skin lacked pushbutton bevel bitmaps. Furthermore, `TetrixBoard` implemented only `keyPressEvent` with no touch handling, making the demo unplayable on touchscreen devices or pointer/VNC interfaces.
- **Palette and Styling:** Assigned a dark slate theme (`#181f2c`) matching Syborg launcher and system UI, pure black `#000000` board and preview backgrounds, vibrant green LCD digits, and styled high-contrast rounded push buttons with visible hover/pressed feedback.
- **Touch Interaction:** Implemented `TetrixBoard::mousePressEvent` supporting intuitive board tap zones (upper third rotates, bottom quarter hard drops, left/right halves move) and added on-screen directional touch buttons (`◀ Left`, `Right ▶`, `Rotate ⟳`, `Drop ▼`) in the control panel.
- **Keypad & Keyboard:** Extended `TetrixBoard::keyPressEvent` to support Symbian phone numeric keypad keys (4/Left, 6/Right, 2/Rotate, 8/Down, 5/Drop), WASD, and standard arrow keys, while ensuring `setFocus()` is called on game start and board taps.
- **Resolution:** [Qt patch 0010](../qemu/patches/oss.FCL.sf.mw.qt/0010-tetrix-touch-and-palette.patch). Preserved Start button coverage at `(108, 379)` and board bounds at `(188, 48, 360, 396)` for seamless test suite compatibility.

### 36. Pad Navigator Rendering and Viewport Update Optimization

- **Symptom:** Pad Navigator renders updates very slowly: navigating between icons with arrow keys took ~1.5 s per move at only ~4 fps, dismissing the splash screen took ~2.8 s, and flipping the pad took nearly 5 seconds (~4.93 s at 1.6 fps).
- **Cause:**
  - **FullViewportUpdate mode:** `PadNavigator::PadNavigator()` was written with desktop OpenGL in mind (`QGLWidget`), explicitly calling `setViewportUpdateMode(FullViewportUpdate)`. On desktop OpenGL, full viewport updates are mandatory because double-buffered OpenGL surfaces cannot be partially blitted. However, on Symbian's software raster engine (`QT_NO_OPENGL`), `FullViewportUpdate` repaints the entire 640×480 screen (the 3D perspective background image, all 9 icons, flippable pad and selection item) on every animation frame tick, rather than updating only the dirty bounding rectangles of moving items.
  - **Symbian Pixmap Cache limit:** Symbian's default `QPixmapCache` limit is 1024 KB. Pad Navigator's `FlippablePad` (450×450 ARGB ≈ 824 KB), 9 icon items (108×108 ARGB ≈ 450 KB), selection item (61 KB), and splash item (280 KB) all enable `ItemCoordinateCache` or `DeviceCoordinateCache`, totaling > 1.6 MB. With a 1024 KB limit, the cache thrashing caused items to be evicted on every single frame, forcing `fbserv.exe` to continuously re-allocate `CFbsBitmap` buffers and re-render vector gradients and rounded rect paths.
- **Resolution:** [Qt patch 0011](../qemu/patches/oss.FCL.sf.mw.qt/0011-padnavigator-viewport-update-mode-and-pixmap-cache.patch):
  - In `main.cpp`, sets `QPixmapCache::setCacheLimit(4096)` under `Q_OS_SYMBIAN`, providing ample headroom to hold all cached scene items without eviction.
  - In `padnavigator.cpp`, configures `BoundingRectViewportUpdate` when `QT_NO_OPENGL` is defined, retaining `FullViewportUpdate` only if OpenGL is active.
- **Results:**
  Interaction latency and animation durations were measured over VNC:

  | Interaction | Before | After | Speedup |
  | :--- | ---: | ---: | ---: |
  | Dismiss splash (Space) | 2768 ms | 891 ms | **3.1×** |
  | Arrow Right (move selection) | 1500 ms | 633 ms | **2.4×** |
  | Arrow Down (move selection) | 1494 ms | 629 ms | **2.4×** |
  | Flip Pad (Return) | 4930 ms | 1173 ms | **4.2×** |
  | Flip Back (Return) | 4934 ms | 1139 ms | **4.3×** |

