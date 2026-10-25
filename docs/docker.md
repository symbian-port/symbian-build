# Symbian OS Build Environment (Docker)

This container provides a complete, self-contained, and reproducible Linux build environment for the **Symbian Foundation Code Line (FCL)** (Symbian^3 / Symbian^4).

It includes all required toolchain components, 32-bit runtime libraries, Python 2.7, Perl, host cross-compilers, the open-source **GCCE cross-compiler** (`arm-none-symbianelf-*`), and the **Symbian Build System v2 (SBSv2 / Raptor)**. No proprietary ARM RVCT compiler licenses are required.

Detailed compiler and toolchain technical documentation is available in [toolchain.md](toolchain.md), and emulator execution is documented in [qemu.md](qemu.md).

---

## 1. Quick Start

### Build the Docker Image

The container can be built directly via Docker, Docker Compose, or the host Makefile:

```bash
# Direct Docker build
docker build -t symbian-build:latest .

# Or using Docker Compose
docker compose build

# Or using the host Makefile (automatically downloads toolchain archive if missing)
make -C qemu image
```

> [!NOTE]
> If `docker/gcce-toolchain.tar.bz2` is not present locally, the build script or Dockerfile will automatically invoke `docker/download_toolchain.sh` to download and verify the Sourcery CodeBench Lite ARM GCCE toolchain.

---

### Run the Container (Interactive Shell)

Mount the repository workspace into `/workspace`:

```bash
# Direct Docker run
docker run -it --rm -v "$(pwd):/workspace" symbian-build:latest

# Or using the Makefile target
make -C qemu shell

# Or using Docker Compose
docker compose run --rm symbian-builder
```

---

### Host Makefile Targets (Containerized Builds)

The top-level `qemu/Makefile` wraps Docker calls so you can build and test ROM images directly from the host terminal without manually entering the container:

| Target | Description | Output |
| :--- | :--- | :--- |
| `make -C qemu patches-check` | Verify submodule compatibility patches (<2s) | Terminal status |
| `make -C qemu patches` | Apply all submodule patches idempotently | Submodule trees |
| `make -C qemu qemu` | Build patched QEMU 0.9.1 emulator binaries | `out/host/` |
| `make -C qemu rom` | Build headless ROM (E32 tools, baseport, EKA2) | `out/rom/syborg.img` |
| `make -C qemu rom-gui` | Build framebuffer GUI ROM (WServ + ESHELL) | `out/rom/syborg-gui.img` |
| `make -C qemu rom-system` | Build full classic system ROM (Avkon + Qt 4.7) | `out/rom/syborg-system.img` |
| `make -C qemu run` | Interactive headless boot (serial on current terminal) | QEMU session |
| `make -C qemu run-gui` | Boot GUI ROM over loopback VNC (`127.0.0.1:5900`) | VNC display |
| `make -C qemu run-system` | Boot full-system ROM over loopback VNC | VNC display |
| `make -C qemu test` | Automated headless smoke test | Exit code 0/1 |
| `make -C qemu test-gui` | Automated GUI smoke test (VNC screen + keys) | Exit code 0/1 |
| `make -C qemu test-system` | Automated full-system test (all 12 apps launch/exit) | Exit code 0/1 |
| `make -C qemu clean` | Remove ROM and test outputs from `out/` | Clean workspace |
| `make -C qemu distclean` | Remove entire `out/` directory including build caches | Pristine state |

---

## 2. Container Lifecycle & Initialization (`entrypoint.sh`)

When the container launches, [`docker/entrypoint.sh`](../docker/entrypoint.sh) executes an automated bootstrap sequence:

```mermaid
flowchart TD
    A["Container Launch"] --> B["Hot-Reload Wrappers\n(docker/sbs, build_symbian.sh)"]
    B --> C["Map Repository Topology\n(216 packages to /sf, /sftools)"]
    C --> D["Line Ending Normalization\n(out/build/.dos2unix_done stamp)"]
    D --> E["Persistent Build Cache Setup\n(/epoc32/build -> out/build/epoc32)"]
    E --> F["Restore Host Asset Caches\n(.epoc32_tools, .epoc32_release, .epoc32_data, .epoc32_include)"]
    F --> G["ARM GCCE & Raptor Setup\n(Compile talon, descramble, tmkdir)"]
    G --> H["Kernel Headers & GenExec\n(Export platform headers, genexec.pl)"]
    H --> I["EABI Runtime Stubs\n(drtaeabi, dfpaeabi, scppnwdl)"]
    I --> J["Ready: Execute Command or /bin/bash"]
```

### Key Initialization Phases

1. **Hot-Reloading & Wrapper Hot-Linking**:
   The entrypoint detects workspace copies of `docker/entrypoint.sh`, `docker/sbs`, and `docker/build_symbian.sh`. If present in the mounted workspace, they are dynamically hot-linked into `/usr/local/bin` and re-executed. Changes to build scripts on the host take effect immediately without rebuilding the Docker image.

2. **Repository Topology Mapping**:
   Symlinks all 216 repository submodules from `/workspace/repos` into the canonical Symbian filesystem hierarchy (`/sf`, `/sftools`, `/utilities`, `/interim`) via `docker/map_repositories.py` and `docker/repository_mapping.json`.

3. **One-Time Line Ending Normalization**:
   Build scripts inside toolchain packages are converted to Unix LF line endings via `dos2unix`. A stamp file (`out/build/.dos2unix_done`) records completion so subsequent container invocations skip this scan entirely (0.0s overhead).

4. **Persistent Build Object Mapping (`SBS_BUILD_DIR`)**:
   The internal `/epoc32/build` directory is symlinked to the host workspace at `/workspace/out/build/epoc32`, and `SBS_BUILD_DIR` is exported. Raptor retains all compiled object files (`.o`), dependency files (`.d`), and generated makefiles across Docker container restarts.

5. **Host Asset & Cache Restoration**:
   Pre-built artifacts and exported headers from previous builds are synchronized into the container's `/epoc32` root:
   - `.epoc32_tools/`: Host cross-compilation tools (`elf2e32`, `rcomp`, `checklib`).
   - `.epoc32_release/`: Target binaries, static libraries, and DSOs (`/epoc32/release/armv5/`).
   - `.epoc32_data/`: Compiled ROM resources, UI layouts, fonts, bitmaps, and Central Repository data.
   - `.epoc32_include/`: Exported API and platform C/C++ header files.

6. **Automatic Multi-Core Concurrency**:
   The `docker/sbs` wrapper detects host CPU cores via `getconf _NPROCESSORS_ONLN` and automatically injects `-j <N>` when `-j` or `--jobs` is omitted, bypassing Raptor's default `-j4` cap.

7. **Native Raptor Helpers Compilation**:
   Native host utilities (`talon`, `talonctl`, `descramble`, `tmkdir`, `ransleep`) are compiled on-demand for the host architecture if not already present.

8. **Platform Header Synchronization & GenExec**:
   Essential platform headers are exported to `/epoc32/include/platform/` and executive dispatch tables (`genexec.pl`) are synthesized.

9. **Exit Trap & Workspace Cleanup**:
   A trap on script exit safely tears down ephemeral workspace symlinks, leaving the host repository clean.

---

## 3. Caching Architecture & Performance

### Cache Directory Structure

All persistent data generated across builds is stored inside the workspace root:

```text
symbian-build/
├── out/
│   ├── build/
│   │   ├── epoc32/          # Persistent /epoc32/build (Raptor .o files, .d deps, makefiles)
│   │   ├── system/          # Qt & demo build worktrees and manifest stamps
│   │   └── .dos2unix_done   # One-time line-ending normalization stamp
│   ├── host/                # Compiled QEMU emulator binaries and helper libraries
│   ├── rom/                 # Output ROM images (syborg-system.img, features.dat, logs)
│   └── run/                 # Runtime logs, VNC test artifacts, persistent drive images
├── .epoc32_tools/           # Cached host tools (elf2e32, rcomp, checklib)
├── .epoc32_release/         # Cached target binaries (armv5/urel, armv5/lib)
├── .epoc32_data/            # Cached ROM resources, CenRep keys, fonts, bitmaps
└── .epoc32_include/         # Cached exported platform and public header files
```

### Measured Performance Gains

| Operation | Without Caching | With Persistent Caching & Parallelism | Speedup |
| :--- | ---: | ---: | ---: |
| **Patch Check** (`make patches-check`) | 20.2s | **1.8s** | **11.2× faster** |
| **Clean ROM Build** (`make rom-system`) | 26m 05s (1,565s) | **8m 10s (490s)** | **3.2× faster** |
| **Incremental ROM Build** (`make rom-system`) | 26m 05s (1,565s) | **35.5s** | **44.1× faster** |
| **Smoke Test Suite** (`make test-system`) | Failed | **PASS (100% Reliable)** | 12 apps verified |

---

## 4. Using the `symbian-build` Helper CLI

Inside the container, a helper utility `symbian-build` is available globally in `PATH` (mapped to [`docker/build_symbian.sh`](../docker/build_symbian.sh)):

```bash
# Check environment, toolchains, and repository mount status
symbian-build status

# Build host development tools (TOOLS2: elf2e32, rcomp, checklib, etc.)
symbian-build tools

# Build EKA2 Kernel (ARMv5 Release)
symbian-build kernel armv5_urel

# Build EKA2 Kernel (ARMv5 Debug)
symbian-build kernel armv5_udeb

# Build User Library & File Server (euser, f32)
symbian-build userlib armv5_urel

# Build an individual component
symbian-build component /sf/os/kernelhwsrv/kernel/eka armv5_urel

# Build full system definition model (Symbian^4 / Symbian^3)
symbian-build system armv5_urel

# Clean build artifacts from /epoc32/build
symbian-build clean

# Launch an interactive subshell
symbian-build shell
```

---

## 5. Direct Toolchain Invocations

### Using Raptor / SBSv2 Directly

Inside the container, `sbs` points to the optimized wrapper [`docker/sbs`](../docker/sbs):

```bash
# Build a component using its bld.inf
cd /sf/os/kernelhwsrv/kernel/eka
sbs -c armv5_urel

# Build a single project (.mmp) inside a bld.inf
sbs -b bld.inf -p exstart.mmp -c armv5_urel

# Build with explicit concurrency (overriding auto-detection)
sbs -c armv5_urel -j 8

# Build with case-folding for mixed-case Linux headers
sbs --use-rsg-casefolding -b bld.inf -c armv5_urel

# Build host tools using native host compiler
cd /sftools/dev/build/e32tools/elf2e32/group
sbs -c tools2

# Build the complete foundation system model
sbs -s /sf/os/deviceplatformrelease/foundation_system/system_model/system_definition.xml -c armv5_urel
```

### Using Classic ABLD / Bldmake (SBSv1)

Legacy Symbian components using the ABLD toolchain are supported via wrapper scripts:

```bash
cd /sf/os/kernelhwsrv/kernel/eka
bldmake bldfiles
abld build armv5 urel
```

---

## 6. Architecture & Mount Topology

The container maps the 216 packages from `/workspace/repos` into canonical root paths:

```text
/sf
├── /adaptation          # Hardware abstraction, BSPs (BeagleBoard, QEMU, NaviEngine)
│   ├── /adapt -> /sf/adaptation (alias for system_definition.xml)
│   └── /qemu -> /sf/adaptation/Qemu (compatibility alias)
├── /os                  # Kernel (EKA2), userlib, fileserver, graphics, comms
├── /mw                  # Classic UI (Avkon), Qt 4.7, multimedia, web runtime
└── /app                 # Applications (Phone, Contacts, Messaging, Media)
/sftools
├── /dev/build           # Raptor (sbsv2), e32tools, bintools, imgtools
└── /fbf                 # Foundation Build Framework & manifests
/utilities               # Documentation, testing, and packaging utilities
/interim                 # Linux compatibility layers and helper trees
/epoc32                  # Target build output, headers, and exports
```

---

## 7. Environment Variables Reference

| Variable | Default Value | Description |
| :--- | :--- | :--- |
| `EPOCROOT` | `/` | Root path containing the `epoc32/` directory |
| `SBS_HOME` | `/sftools/dev/build/sbsv2/raptor` | Home directory of the Raptor build system |
| `SBS_SHELL` | `/bin/bash` | Shell used by Raptor for executing recipe rules |
| `SBS_BUILD_DIR` | `/workspace/out/build/epoc32` | Path to persistent object cache (`/epoc32/build`) |
| `SBS_JOBS` | Auto (`nproc`) | Number of parallel build jobs for Raptor (`-j`) |
| `SBS_GCCE441BIN` | `/opt/symbian/toolchains/gcce/bin` | Path to ARM GCCE cross-compiler binaries |
| `SBS_GCCE432BIN` | `/opt/symbian/toolchains/gcce/bin` | Compatibility fallback for GCCE 4.3.2 |
| `SBS_GCCE443BIN` | `/opt/symbian/toolchains/gcce/bin` | Compatibility fallback for GCCE 4.4.3 |
| `PATH` | `/usr/local/bin:${SBS_HOME}/bin:/epoc32/tools:/opt/symbian/toolchains/gcce/bin:$PATH` | System execution path |
| `LANG` / `LC_ALL` | `C.UTF-8` | System locale setting |
| `WORKSPACE_DIR` | `/workspace` | Mount point of the host workspace repository |
| `FORCE_REBUILD` | `0` | If set to `1`, forces recompilation of cached binaries |
| `ROM_MODE` | `system` / `gui` | ROM build target selector for `build-rom.sh` |
| `DRT_TRACE` | `1` | Unwind tracing verbosity for EABI runtime stubs |

---

## 8. Troubleshooting & Tips

### Permissions on Generated Files (`out/`)

Because builds inside Docker run as `root`, generated files inside `out/` may be owned by `root`.
- The build scripts set `umask 000` to allow full read and write access from the host user.
- To clean all generated files without permission issues, use the host Makefile target:
  ```bash
  make -C qemu clean       # Cleans out/rom, out/run, out/stubs
  make -C qemu distclean   # Cleans entire out/ directory including build caches
  ```

### Forcing a Complete Clean Build

If you suspect corrupted intermediate state, force a fresh rebuild:
```bash
make -C qemu distclean
make -C qemu rom-system
```

### Bypassing or Overriding Job Concurrency

If your system is memory-constrained, reduce Raptor concurrency:
```bash
docker run --rm -it -e SBS_JOBS=4 -v "$(pwd):/workspace" symbian-build:latest \
    bash /workspace/qemu/scripts/build-rom.sh
```
