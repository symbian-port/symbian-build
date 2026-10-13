# Symbian OS Build Environment (Docker)

This container provides a complete, self-contained Linux build environment for the **Symbian Foundation Code Line (FCL)** (Symbian^3 / Symbian^4).

It includes all required toolchain components, 32-bit runtime libraries, Python 2.7, Perl, host cross-compilers, the open-source **GCCE cross-compiler** (`arm-none-symbianelf-*`), and the **Symbian Build System v2 (SBSv2 / Raptor)**. No proprietary ARM RVCT compiler licenses are required.

Detailed compiler and toolchain technical documentation is available in [docs/tools.md](file:///home/bradley/symbian-build/docs/tools.md).

---

## 1. Quick Start

### Build the Docker Image

From the repository root (`/home/bradley/symbian-build`):

```bash
docker build -t symbian-build:latest .
```

*Or using Docker Compose:*

```bash
docker compose build
```

---

### Run the Container (Interactive Shell)

Mount the repository workspace into `/workspace`:

```bash
docker run -it --rm -v "$(pwd):/workspace" symbian-build:latest
```

*Or using Docker Compose:*

```bash
docker compose run --rm symbian-builder
```

When the container starts, the entrypoint script automatically:
1. Symlinks all **216 repository packages** into canonical `/sf` and `/sftools` mount paths.
2. Normalizes line terminators (CRLF -> LF) on build scripts.
3. Automatically sets up `/epoc32` and applies Linux compatibility patches.
4. Restores cached host tools from `.epoc32_tools/` (`elf2e32`, `rcomp`, `checklib`).
5. Restores cached target libraries from `.epoc32_release/`.
6. Configures the ARM GCCE cross-compiler (`arm-none-symbianelf-*`).
7. Compiles and installs native Raptor helper binaries (`talon`, `talonctl`, `descramble`, `tmkdir`, `ransleep`).
8. Configures all environment variables (`EPOCROOT`, `SBS_HOME`, `PATH`).

---

## 2. Using the `symbian-build` Helper CLI

Inside the container, a helper utility `symbian-build` is available globally in `PATH`:

```bash
# Check environment and mounted repositories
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

# Clean build artifacts
symbian-build clean
```

---

## 3. Direct Toolchain Invocations

### Using Raptor / SBSv2 Directly

```bash
# Build a component using bld.inf
cd /sf/os/kernelhwsrv/kernel/eka
sbs -c armv5_urel

# Build with verbose output
sbs -c armv5_urel -v

# Build host tools using native host compiler
cd /sftools/dev/build/e32tools/elf2e32/group
sbs -c tools2

# Build the complete system model
sbs -s /sf/os/deviceplatformrelease/foundation_system/system_model/system_definition.xml -c armv5_urel
```

### Using Classic ABLD / Bldmake (SBSv1)

```bash
cd /sf/os/kernelhwsrv/kernel/eka
bldmake bldfiles
abld build armv5 urel
```

---

## 4. Architecture & Mount Topology

The container maps the 216 packages from `/workspace/repos` into the canonical tree:

```text
/sf
├── /adaptation          # Hardware abstraction, BSPs (BeagleBoard, QEMU, NaviEngine)
│   └── /adapt -> /sf/adaptation (alias for system_definition.xml)
├── /os                  # Kernel (EKA2), userlib, fileserver, graphics, comms
├── /mw                  # Classic UI (Avkon), Qt, multimedia, web runtime
└── /app                 # Applications (Phone, Contacts, Messaging, Media)
/sftools
├── /dev/build           # Raptor (sbsv2), e32tools, bintools, imgtools
└── /fbf                 # Foundation Build Framework & manifests
/epoc32                  # Target build output, headers, and exports
```

---

## 5. Environment Variables Reference

| Variable | Default Value | Description |
| :--- | :--- | :--- |
| `EPOCROOT` | `/` | Root path containing the `epoc32/` directory |
| `SBS_HOME` | `/sftools/dev/build/sbsv2/raptor` | Home directory of the Raptor build system |
| `PATH` | `/usr/local/bin:${SBS_HOME}/bin:/epoc32/tools:$PATH` | System execution path |
| `LANG` | `C.UTF-8` | System locale |
