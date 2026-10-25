#!/bin/bash
set -e

# ==============================================================================
# Symbian Build Container Entrypoint
# ==============================================================================

WORKSPACE_DIR="${WORKSPACE_DIR:-/workspace}"
if [ ! -d "$WORKSPACE_DIR/repos" ] && [ -d "$PWD/repos" ]; then
    WORKSPACE_DIR="$PWD"
fi

# Hot-reload updated entrypoint from mounted workspace if invoked from container image
if [ -f "$WORKSPACE_DIR/docker/entrypoint.sh" ] && [ -z "$ENTRYPOINT_SYNCED" ] && [ "$0" != "$WORKSPACE_DIR/docker/entrypoint.sh" ]; then
    export ENTRYPOINT_SYNCED=1
    exec /bin/bash "$WORKSPACE_DIR/docker/entrypoint.sh" "$@"
fi

echo "================================================================="
echo "   Symbian OS Build Environment (EKA2 / Raptor / SBSv2)"
echo "================================================================="
echo "[*] Workspace directory: ${WORKSPACE_DIR}"

# 1. Map repositories to canonical /sf and /sftools hierarchy
if [ -d "$WORKSPACE_DIR/repos" ]; then
    echo "[*] Setting up Symbian Foundation repository topology..."
    MAP_SCRIPT="/opt/symbian/scripts/map_repositories.py"
    if [ -f "$WORKSPACE_DIR/docker/map_repositories.py" ]; then
        MAP_SCRIPT="$WORKSPACE_DIR/docker/map_repositories.py"
    fi
    MAP_ARGS=(--workspace "$WORKSPACE_DIR" --target-root /)
    if [ -f "$WORKSPACE_DIR/docker/repository_mapping.json" ]; then
        MAP_ARGS+=(--mapping "$WORKSPACE_DIR/docker/repository_mapping.json")
    elif [ -f "/opt/symbian/scripts/repository_mapping.json" ]; then
        MAP_ARGS+=(--mapping "/opt/symbian/scripts/repository_mapping.json")
    fi
    python3 "$MAP_SCRIPT" "${MAP_ARGS[@]}"
else
    echo "[!] Warning: No repos/ directory found in $WORKSPACE_DIR."
fi

# Hot-link symbian-build orchestrator & wrappers from workspace if present
if [ -f "$WORKSPACE_DIR/docker/build_symbian.sh" ]; then
    ln -sf "$WORKSPACE_DIR/docker/build_symbian.sh" /usr/local/bin/symbian-build
    chmod +x "$WORKSPACE_DIR/docker/build_symbian.sh"
fi
if [ -f "$WORKSPACE_DIR/docker/sbs" ]; then
    ln -sf "$WORKSPACE_DIR/docker/sbs" /usr/local/bin/sbs
    chmod +x "$WORKSPACE_DIR/docker/sbs"
fi

# 2. Fix CRLF line terminators on shell scripts in toolchains (once)
if [ ! -f "$WORKSPACE_DIR/out/build/.dos2unix_done" ]; then
    echo "[*] Ensuring Unix line endings (LF) on build scripts..."
    if [ -d "/sftools/dev/build/sbsv2/raptor/bin" ]; then
        find /sftools/dev/build/sbsv2/raptor/bin -type f -exec dos2unix -q {} + 2>/dev/null || true
        chmod +x /sftools/dev/build/sbsv2/raptor/bin/* 2>/dev/null || true
    fi
    if [ -d "/interim/SFTools.LinuxBuild" ]; then
        find /interim/SFTools.LinuxBuild -type f -name "*.sh" -exec dos2unix -q {} + 2>/dev/null || true
    fi
    mkdir -p "$WORKSPACE_DIR/out/build"
    touch "$WORKSPACE_DIR/out/build/.dos2unix_done"
fi

# 3. Detect and link libc version for gethost.sh
LIBC_PATH=$(find /lib /lib/x86_64-linux-gnu /usr/lib -name "libc.so.6" 2>/dev/null | head -n 1)
if [ -n "$LIBC_PATH" ]; then
    LIBC_VER=$(readlink -f "$LIBC_PATH" | grep -o -E '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n 1 || echo "2.27")
    if [ ! -e "/lib/libc-${LIBC_VER}.so" ]; then
        ln -sf "$LIBC_PATH" "/lib/libc-${LIBC_VER}.so" 2>/dev/null || true
    fi
fi

# 4. Initialize EPOCROOT (/epoc32) tree
export EPOCROOT="/"
export SBS_HOME="/sftools/dev/build/sbsv2/raptor"
export SBS_SHELL="/bin/bash"
export SBS_GCCE441BIN="${SBS_GCCE441BIN:-/opt/symbian/toolchains/gcce/bin}"
export SBS_GCCE432BIN="${SBS_GCCE432BIN:-/opt/symbian/toolchains/gcce/bin}"
export SBS_GCCE443BIN="${SBS_GCCE443BIN:-/opt/symbian/toolchains/gcce/bin}"
export PATH="/usr/local/bin:${SBS_HOME}/bin:/epoc32/tools:/opt/symbian/toolchains/gcce/bin:${PATH}"

# Ensure GCCE toolchain is unpacked if missing
if [ ! -x "/opt/symbian/toolchains/gcce/bin/arm-none-symbianelf-gcc" ]; then
    echo "[*] GCCE toolchain binary not found in /opt/symbian/toolchains/gcce."
    GCCE_ARCHIVE="$WORKSPACE_DIR/docker/gcce-toolchain.tar.bz2"
    if [ ! -f "$GCCE_ARCHIVE" ]; then
        echo "[*] GCCE toolchain archive missing from host cache. Downloading..."
        DOWNLOAD_SCRIPT="$WORKSPACE_DIR/docker/download_toolchain.sh"
        if [ ! -f "$DOWNLOAD_SCRIPT" ]; then
            DOWNLOAD_SCRIPT="/opt/symbian/scripts/download_toolchain.sh"
        fi
        if [ -x "$DOWNLOAD_SCRIPT" ]; then
            "$DOWNLOAD_SCRIPT" "$WORKSPACE_DIR" || true
        fi
    fi
    if [ -f "$GCCE_ARCHIVE" ]; then
        echo "[*] Setting up ARM GCCE cross-compiler toolchain from cached archive..."
        mkdir -p /opt/symbian/toolchains/gcce
        tar -xjf "$GCCE_ARCHIVE" -C /opt/symbian/toolchains/gcce --strip-components=1 2>/dev/null || true
    fi
fi

mkdir -p /epoc32/include/gcc \
         /epoc32/include/platform \
         /epoc32/include/variant \
         /epoc32/release/tools2/rel \
         /epoc32/release/tools2/deb \
         /epoc32/release/armv5/urel \
         /epoc32/release/armv5/udeb \
         /epoc32/tools/variant \
         /epoc32/data \
         /epoc32/sbs_config

# Map /epoc32/build to persistent workspace cache so sbs object files persist across containers
mkdir -p "$WORKSPACE_DIR/out/build/epoc32"
if [ ! -L /epoc32/build ]; then
    rm -rf /epoc32/build
    ln -s "$WORKSPACE_DIR/out/build/epoc32" /epoc32/build
fi
export SBS_BUILD_DIR="$WORKSPACE_DIR/out/build/epoc32"

# Populate base SDK include headers from Public_API if available
if [ -d "/api_ref/Public_API/epoc32/include" ]; then
    cp -rn /api_ref/Public_API/epoc32/include/* /epoc32/include/ 2>/dev/null || true
fi

# Ensure canonical EKA2 kernel and toolchain headers take precedence over Public_API reference headers
if [ -d "/sf/os/kernelhwsrv/kernel/eka/include" ]; then
    echo "[*] Synchronizing canonical EKA2 kernel headers into /epoc32/include..."
    cp -rf /sf/os/kernelhwsrv/kernel/eka/include/* /epoc32/include/ 2>/dev/null || true
    mkdir -p /epoc32/include/platform
    find /sf/os/kernelhwsrv/kernel/eka/include -maxdepth 1 -name "*_private.h" -exec cp -f {} /epoc32/include/platform/ \; 2>/dev/null || true
    for sub in kernel nkern nkernsmp memmodel drivers; do
        if [ -d "/sf/os/kernelhwsrv/kernel/eka/include/$sub" ]; then
            mkdir -p "/epoc32/include/platform/$sub"
            cp -rf "/sf/os/kernelhwsrv/kernel/eka/include/$sub"/* "/epoc32/include/platform/$sub/" 2>/dev/null || true
        fi
    done
    mkdir -p /epoc32/include/kernel
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/include/heap_hybrid.h" ]; then
        cp -f "/sf/os/kernelhwsrv/kernel/eka/include/heap_hybrid.h" "/epoc32/include/kernel/heap_hybrid.h" 2>/dev/null || true
    fi
fi

# Synchronize compsupp toolchain runtime headers (gcce.h, rvct.h, symcpp.h)
if [ -d "/sf/os/kernelhwsrv/kernel/eka/compsupp" ]; then
    mkdir -p /epoc32/include/gcce /epoc32/include/rvct
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/gcce/gcce.h" ]; then
        cp -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/gcce/gcce.h" "/epoc32/include/gcce/gcce.h" 2>/dev/null || true
    fi
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/rvct.h" ]; then
        cp -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/rvct.h" "/epoc32/include/rvct/rvct.h" 2>/dev/null || true
        cp -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/rvct.h" "/epoc32/include/rvct.h" 2>/dev/null || true
    fi
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/symcpp/symcpp.h" ]; then
        cp -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/symcpp/symcpp.h" "/epoc32/include/symcpp.h" 2>/dev/null || true
    fi
fi

# Synchronize example personality headers
if [ -d "/sf/os/kernelhwsrv/kernel/eka/personality/example" ]; then
    mkdir -p /epoc32/include/platform/personality/example
    cp -f /sf/os/kernelhwsrv/kernel/eka/personality/example/*.h /epoc32/include/platform/personality/example/ 2>/dev/null || true
fi

# Synchronize kernel profiler headers
if [ -f "/sf/os/kernelhwsrv/kerneltest/e32utils/profiler/profiler.h" ]; then
    cp -f "/sf/os/kernelhwsrv/kerneltest/e32utils/profiler/profiler.h" "/epoc32/include/platform/profiler.h" 2>/dev/null || true
    cp -f "/sf/os/kernelhwsrv/kerneltest/e32utils/profiler/profiler.h" "/epoc32/include/profiler.h" 2>/dev/null || true
fi

# Synchronize system startup headers
if [ -d "/sf/os/devicesrv/sysstatemgmt/systemstarter/inc" ]; then
    cp -f /sf/os/devicesrv/sysstatemgmt/systemstarter/inc/startup.* /epoc32/include/ 2>/dev/null || true
    cp -f /sf/os/devicesrv/sysstatemgmt/systemstarter/inc/startup.* /epoc32/include/platform/ 2>/dev/null || true
fi

# Synchronize HAL headers (hal.h, hal_data.h)
if [ -d "/sf/os/kernelhwsrv/halservices/hal/inc" ]; then
    cp -f /sf/os/kernelhwsrv/halservices/hal/inc/*.h /epoc32/include/platform/ 2>/dev/null || true
    cp -f /sf/os/kernelhwsrv/halservices/hal/inc/*.h /epoc32/include/ 2>/dev/null || true
fi

# Synchronize FileServer and DomainMgr headers (f32file_private.h, domainmanager.h, etc.)
if [ -d "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc" ]; then
    cp -rf /sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/* /epoc32/include/platform/ 2>/dev/null || true
    cp -rf /sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/* /epoc32/include/ 2>/dev/null || true
fi
if [ -d "/sf/os/kernelhwsrv/userlibandfileserver/domainmgr/inc" ]; then
    cp -rf /sf/os/kernelhwsrv/userlibandfileserver/domainmgr/inc/* /epoc32/include/platform/ 2>/dev/null || true
    cp -rf /sf/os/kernelhwsrv/userlibandfileserver/domainmgr/inc/* /epoc32/include/ 2>/dev/null || true
fi

# Synchronize Syborg baseport platform headers
if [ -d "/sf/adaptation/Qemu/baseport/syborg/specific" ]; then
    mkdir -p /epoc32/include/syborg
    cp -rf /sf/adaptation/Qemu/baseport/syborg/specific/* /epoc32/include/syborg/ 2>/dev/null || true
    if [ -d "/sf/adaptation/Qemu/baseport/syborg/webcamera" ]; then
        cp -rf /sf/adaptation/Qemu/baseport/syborg/webcamera/*.h /epoc32/include/syborg/ 2>/dev/null || true
        cp -rf /sf/adaptation/Qemu/baseport/syborg/webcamera/*.inl /epoc32/include/syborg/ 2>/dev/null || true
    fi
fi

# Transient workspace-relative symlinks for baseport traversal (e.g. ../../../../os/...)
cleanup_workspace_symlinks() {
    for link in "$WORKSPACE_DIR/os" "$WORKSPACE_DIR/adaptation" "$WORKSPACE_DIR/sftools"; do
        if [ -L "$link" ]; then
            target="$(readlink "$link" 2>/dev/null || true)"
            case "$target" in
                /sf*|/sftools*)
                    rm -f "$link" 2>/dev/null || true
                    ;;
            esac
        fi
    done
}
trap cleanup_workspace_symlinks EXIT INT TERM HUP

if [ ! -e "$WORKSPACE_DIR/os" ]; then
    ln -sf /sf/os "$WORKSPACE_DIR/os" 2>/dev/null || true
fi
if [ ! -e "$WORKSPACE_DIR/adaptation" ]; then
    ln -sf /sf/adaptation "$WORKSPACE_DIR/adaptation" 2>/dev/null || true
fi
if [ ! -e "$WORKSPACE_DIR/sftools" ]; then
    ln -sf /sftools "$WORKSPACE_DIR/sftools" 2>/dev/null || true
fi

# Populate buildsystem shell makefile templates and extension rules
mkdir -p /epoc32/tools/shell /epoc32/tools/makefile_templates
if [ -d "/sf/os/buildtools/toolsandutils/buildsystem/shell" ]; then
    cp -rn /sf/os/buildtools/toolsandutils/buildsystem/shell/* /epoc32/tools/shell/ 2>/dev/null || true
    ln -sf sh.mk /epoc32/tools/shell/bash.mk 2>/dev/null || true
elif [ -d "/interim/SFTools.LinuxBuild/sbsv1/buildsystem/shell" ]; then
    cp -rn /interim/SFTools.LinuxBuild/sbsv1/buildsystem/shell/* /epoc32/tools/shell/ 2>/dev/null || true
    ln -sf sh.mk /epoc32/tools/shell/bash.mk 2>/dev/null || true
fi

if [ -d "/sf/os/buildtools/toolsandutils/buildsystem/extension" ]; then
    cp -rf /sf/os/buildtools/toolsandutils/buildsystem/extension/* /epoc32/tools/makefile_templates/ 2>/dev/null || true
elif [ -d "/interim/SFTools.LinuxBuild/sbsv1/buildsystem/extension" ]; then
    cp -rf /interim/SFTools.LinuxBuild/sbsv1/buildsystem/extension/* /epoc32/tools/makefile_templates/ 2>/dev/null || true
fi

# Populate Qt mkspecs and makefile templates
mkdir -p /epoc32/mkspecs /epoc32/tools/makefile_templates/qt
if [ -d "/sf/mw/qt/mkspecs" ]; then
    cp -rn /sf/mw/qt/mkspecs/* /epoc32/mkspecs/ 2>/dev/null || true
fi
if [ -d "/sf/mw/qt/src/s60installs/deviceconfiguration" ]; then
    cp -rn /sf/mw/qt/src/s60installs/deviceconfiguration/* /epoc32/tools/makefile_templates/qt/ 2>/dev/null || true
fi


# Populate Symbian build utility scripts (prepdef.pl, efreeze.pl, defutl.pm, etc.) into /epoc32/tools
if [ -d "/interim/SFTools.LinuxBuild/sbsv1/abld/e32util" ]; then
    cp -rn /interim/SFTools.LinuxBuild/sbsv1/abld/e32util/* /epoc32/tools/ 2>/dev/null || true
    chmod +x /epoc32/tools/*.pl 2>/dev/null || true
elif [ -d "/sftools/dev/build/sbsv1/abld/e32util" ]; then
    cp -rn /sftools/dev/build/sbsv1/abld/e32util/* /epoc32/tools/ 2>/dev/null || true
    chmod +x /epoc32/tools/*.pl 2>/dev/null || true
fi

# Ensure case-insensitive perl module aliases in /epoc32/tools (e.g. Defutl.pm -> defutl.pm)
for f in /epoc32/tools/*.pm; do
    [ -f "$f" ] || continue
    base=$(basename "$f")
    titlecase="$(echo "${base:0:1}" | tr '[:lower:]' '[:upper:]')${base:1}"
    if [ ! -e "/epoc32/tools/$titlecase" ]; then
        ln -sf "$base" "/epoc32/tools/$titlecase" 2>/dev/null || true
    fi
    lowercase="$(echo "$base" | tr '[:upper:]' '[:lower:]')"
    if [ ! -e "/epoc32/tools/$lowercase" ]; then
        ln -sf "$base" "/epoc32/tools/$lowercase" 2>/dev/null || true
    fi
done

# Restore cached host tools (elf2e32, rcomp, checklib, elfdump) if available
if [ -d "$WORKSPACE_DIR/.epoc32_tools" ]; then
    echo "[*] Restoring cached host tools from .epoc32_tools..."
    cp -rf "$WORKSPACE_DIR/.epoc32_tools"/* /epoc32/tools/ 2>/dev/null || true
    chmod +x /epoc32/tools/* 2>/dev/null || true
fi

# Restore cached release binaries (euser.dso, etc.) if available
if [ -d "$WORKSPACE_DIR/.epoc32_release" ]; then
    echo "[*] Restoring cached release binaries from .epoc32_release..."
    cp -rf "$WORKSPACE_DIR/.epoc32_release"/* /epoc32/release/ 2>/dev/null || true
fi

# Full-system builds also produce ROM resources, registration files, fonts and
# Central Repository data outside the release tree.  Preserve those separately
# so an incremental rom-system invocation has exactly the same inputs as the
# container which compiled them.
if [ -d "$WORKSPACE_DIR/.epoc32_data" ]; then
    echo "[*] Restoring cached ROM data from .epoc32_data..."
    cp -rf "$WORKSPACE_DIR/.epoc32_data"/* /epoc32/data/ 2>/dev/null || true
fi

# Restore cached include headers if available
if [ -d "$WORKSPACE_DIR/.epoc32_include" ]; then
    echo "[*] Restoring cached include headers from .epoc32_include..."
    cp -rf "$WORKSPACE_DIR/.epoc32_include"/* /epoc32/include/ 2>/dev/null || true
fi

# Set up ROM include and platform configuration
echo "[*] Synchronizing ROM and IBY files into /epoc32/rom..."
mkdir -p /epoc32/rom/include /epoc32/rom/syborg /epoc32/rom/hal /epoc32/rom/f32
if [ -d "/sf/adaptation/Qemu/baseport/syborg" ]; then
    cp -f /sf/adaptation/Qemu/baseport/syborg/syborg.oby /epoc32/rom/include/ 2>/dev/null || true
    cp -rf /sf/adaptation/Qemu/baseport/syborg/rom/* /epoc32/rom/syborg/ 2>/dev/null || true
    cp -rf /sf/adaptation/Qemu/baseport/syborg/rom/* /epoc32/rom/include/ 2>/dev/null || true
    cp -f /sf/adaptation/Qemu/baseport/syborg/estart.txt /epoc32/rom/syborg/ 2>/dev/null || true
    cp -f /sf/adaptation/Qemu/baseport/syborg/syborg.dtb /epoc32/rom/syborg/ 2>/dev/null || true
fi
if [ -d "/sf/os/kernelhwsrv/kernel/eka/rombuild" ]; then
    cp -rf /sf/os/kernelhwsrv/kernel/eka/rombuild/* /epoc32/rom/include/ 2>/dev/null || true
fi
if [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/compsupp.iby" ]; then
    cp -f /sf/os/kernelhwsrv/kernel/eka/compsupp/compsupp.iby /epoc32/rom/include/ 2>/dev/null || true
fi
if [ -d "/sf/os/kernelhwsrv/halservices/hal/rom" ]; then
    cp -rf /sf/os/kernelhwsrv/halservices/hal/rom/* /epoc32/rom/hal/ 2>/dev/null || true
    cp -rf /sf/os/kernelhwsrv/halservices/hal/rom/* /epoc32/rom/include/ 2>/dev/null || true
fi
if [ -d "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/rom" ]; then
    cp -rf /sf/os/kernelhwsrv/userlibandfileserver/fileserver/rom/* /epoc32/rom/f32/ 2>/dev/null || true
    cp -rf /sf/os/kernelhwsrv/userlibandfileserver/fileserver/rom/* /epoc32/rom/include/ 2>/dev/null || true
fi
if [ -d "$WORKSPACE_DIR/.epoc32_rom" ]; then
    cp -rn "$WORKSPACE_DIR/.epoc32_rom"/* /epoc32/rom/ 2>/dev/null || true
fi

# Ensure compiler runtime libraries (rt_3_1.zip, rt_2_2.zip) are unpacked into /epoc32/release
if [ ! -f "/epoc32/release/armv5/udeb/ksrt3_1.lib" ]; then
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/rt_3_1.zip" ]; then
        echo "[*] Unpacking compiler runtime libraries (rt_3_1.zip)..."
        unzip -qo "/sf/os/kernelhwsrv/kernel/eka/compsupp/rt_3_1.zip" -d /epoc32/release/ 2>/dev/null || true
    fi
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/rt_2_2.zip" ]; then
        echo "[*] Unpacking compiler runtime libraries (rt_2_2.zip)..."
        unzip -qo "/sf/os/kernelhwsrv/kernel/eka/compsupp/rt_2_2.zip" -d /epoc32/release/ 2>/dev/null || true
    fi
fi

# Keep container orchestrator synchronized with workspace
if [ -f "$WORKSPACE_DIR/docker/build_symbian.sh" ]; then
    cp -f "$WORKSPACE_DIR/docker/build_symbian.sh" /opt/symbian/scripts/build_symbian.sh 2>/dev/null || true
    chmod +x /opt/symbian/scripts/build_symbian.sh 2>/dev/null || true
fi

# Set up platform variant configuration
if [ -f "/sf/os/deviceplatformrelease/foundation_system/sf_config/config/inc/variant.cfg" ]; then
    cp -f "/sf/os/deviceplatformrelease/foundation_system/sf_config/config/inc/variant.cfg" "/epoc32/tools/variant/variant.cfg"
    cp -f /sf/os/deviceplatformrelease/foundation_system/sf_config/config/inc/*.hrh "/epoc32/include/" 2>/dev/null || true
fi

# 5. Apply Linux build fixes from LinuxBuild package if present
if [ -d "/interim/SFTools.LinuxBuild" ]; then
    # Patch gcc.h preinclude header
    if [ -f "/interim/SFTools.LinuxBuild/cross-plat-dev-utils/patch-files/linux/epoc32/include/gcc/gcc_4_4_3.h" ]; then
        cp -f "/interim/SFTools.LinuxBuild/cross-plat-dev-utils/patch-files/linux/epoc32/include/gcc/gcc_4_4_3.h" "/epoc32/include/gcc/gcc.h"
    fi
    # Patch raptor gcc.xml to use modern system libc/libstdc++ instead of legacy stlport
    if [ -f "/interim/SFTools.LinuxBuild/cross-plat-dev-utils/patch-files/linux/linux_build/sbsv2/raptor/lib/config/gcc.xml" ] && [ -d "${SBS_HOME}/lib/config" ]; then
        if [ ! -f "${SBS_HOME}/lib/config/gcc.xml.orig" ]; then
            cp -f "${SBS_HOME}/lib/config/gcc.xml" "${SBS_HOME}/lib/config/gcc.xml.orig"
        fi
        cp -f "/interim/SFTools.LinuxBuild/cross-plat-dev-utils/patch-files/linux/linux_build/sbsv2/raptor/lib/config/gcc.xml" "${SBS_HOME}/lib/config/gcc.xml"
    fi
    # Patch s60_sbs_config.xml
    if [ -f "/interim/SFTools.LinuxBuild/cross-plat-dev-utils/patch-files/linux/epoc32/sbs_config/s60_sbs_config.xml" ]; then
        cp -f "/interim/SFTools.LinuxBuild/cross-plat-dev-utils/patch-files/linux/epoc32/sbs_config/s60_sbs_config.xml" "/epoc32/sbs_config/s60_sbs_config.xml"
    fi
    # Patch raptor locations.xml if newer relaxed version is present in LinuxBuild
    if [ -f "/interim/SFTools.LinuxBuild/sbsv2/raptor/lib/config/locations.xml" ] && [ -d "${SBS_HOME}/lib/config" ]; then
        cp -f "/interim/SFTools.LinuxBuild/sbsv2/raptor/lib/config/locations.xml" "${SBS_HOME}/lib/config/locations.xml"
    fi
fi

# Workaround for Linux filesystem case sensitivity (#1399 and variants)
if [ -f "/epoc32/include/ProductVariant.hrh" ] && [ ! -f "/epoc32/include/productvariant.hrh" ]; then
    ln -sf "/epoc32/include/ProductVariant.hrh" "/epoc32/include/productvariant.hrh"
fi
if [ -f "/epoc32/include/variant/symbian_os.hrh" ] && [ ! -f "/epoc32/include/variant/Symbian_OS.hrh" ]; then
    ln -sf "/epoc32/include/variant/symbian_os.hrh" "/epoc32/include/variant/Symbian_OS.hrh"
fi
if [ -f "/epoc32/include/variant/platform_paths.hrh" ] && [ ! -f "/epoc32/include/variant/Platform_Paths.hrh" ]; then
    ln -sf "/epoc32/include/variant/platform_paths.hrh" "/epoc32/include/variant/Platform_Paths.hrh"
fi
if [ -f "/epoc32/include/opensystemtrace.h" ] && [ ! -f "/epoc32/include/OpenSystemTrace.h" ]; then
    ln -sf "/epoc32/include/opensystemtrace.h" "/epoc32/include/OpenSystemTrace.h"
fi
if [ -f "/epoc32/include/sysutil.h" ] && [ ! -f "/epoc32/include/SysUtil.h" ]; then
    ln -sf "/epoc32/include/sysutil.h" "/epoc32/include/SysUtil.h"
fi
if [ -d "/sf/os/graphics/windowing/windowserver/inc/Graphics" ]; then
    mkdir -p "/sf/os/graphics/windowing/windowserver/inc/graphics"
    for f in /sf/os/graphics/windowing/windowserver/inc/Graphics/*; do
        b=$(basename "$f")
        if [ ! -e "/sf/os/graphics/windowing/windowserver/inc/graphics/$b" ]; then
            ln -sf "../Graphics/$b" "/sf/os/graphics/windowing/windowserver/inc/graphics/$b" 2>/dev/null || true
        fi
    done
fi
mkdir -p /epoc32/include/platform/graphics /epoc32/include/graphics
[ ! -e /epoc32/include/platform/Graphics ] && ln -sf graphics /epoc32/include/platform/Graphics 2>/dev/null || true
[ ! -e /epoc32/include/Graphics ] && ln -sf graphics /epoc32/include/Graphics 2>/dev/null || true
[ -d /epoc32/include/VG ] && [ ! -e /epoc32/include/vg ] && ln -sf VG /epoc32/include/vg 2>/dev/null || true
[ -d /epoc32/include/vg ] && [ ! -e /epoc32/include/VG ] && ln -sf vg /epoc32/include/VG 2>/dev/null || true
[ -d /epoc32/include/EGL ] && [ ! -e /epoc32/include/egl ] && ln -sf EGL /epoc32/include/egl 2>/dev/null || true
[ -d /epoc32/include/egl ] && [ ! -e /epoc32/include/EGL ] && ln -sf egl /epoc32/include/EGL 2>/dev/null || true
[ -d /epoc32/include/platform/vg ] && [ ! -e /epoc32/include/platform/VG ] && ln -sf vg /epoc32/include/platform/VG 2>/dev/null || true
[ -d /epoc32/include/platform/VG ] && [ ! -e /epoc32/include/platform/vg ] && ln -sf VG /epoc32/include/platform/vg 2>/dev/null || true
if [ -f "/sf/os/graphics/windowing/windowserver/inc/Graphics/openwfc/WSGRAPHICDRAWERINTERFACE.H" ]; then
    cp -f "/sf/os/graphics/windowing/windowserver/inc/Graphics/openwfc/WSGRAPHICDRAWERINTERFACE.H" "/epoc32/include/platform/graphics/wsgraphicdrawerinterface.h" 2>/dev/null || true
    ln -sf "wsgraphicdrawerinterface.h" "/epoc32/include/platform/graphics/WSGRAPHICDRAWERINTERFACE.H" 2>/dev/null || true
    cp -f "/sf/os/graphics/windowing/windowserver/inc/Graphics/openwfc/WSGRAPHICDRAWERINTERFACE.H" "/epoc32/include/graphics/wsgraphicdrawerinterface.h" 2>/dev/null || true
    ln -sf "wsgraphicdrawerinterface.h" "/epoc32/include/graphics/WSGRAPHICDRAWERINTERFACE.H" 2>/dev/null || true
fi

# 6. Build and install Raptor host binaries if not present
if [ -d "${SBS_HOME}" ]; then
    HOST_DIR=$("${SBS_HOME}/bin/gethost.sh" -d 2>/dev/null || echo "linux-x86_64-libc2_27")
    HOST_BIN="${SBS_HOME}/${HOST_DIR}/bin"
    mkdir -p "${HOST_BIN}"

    # Provide critical host shell & make symlinks expected by Raptor
    ln -sf /bin/bash "${HOST_BIN}/bash" 2>/dev/null || true
    ln -sf /bin/sh "${HOST_BIN}/sh" 2>/dev/null || true
    ln -sf /usr/bin/make "${HOST_BIN}/make" 2>/dev/null || true

    # Build talon, descramble, tmkdir, ransleep if missing
    if [ ! -f "${HOST_BIN}/talon" ] && [ -d "${SBS_HOME}/util/talon" ]; then
        echo "[*] Compiling native Raptor helper utilities for ${HOST_DIR}..."
        gcc -std=gnu89 -I"${SBS_HOME}/util/talon" -o "${HOST_BIN}/tmkdir" \
            "${SBS_HOME}/util/tmkdir/tmkdir.c" "${SBS_HOME}/util/talon/log.c" 2>/dev/null || true
        gcc -std=gnu89 -o "${HOST_BIN}/ransleep" \
            "${SBS_HOME}/util/ransleep/ransleep.c" 2>/dev/null || true
        g++ -o "${HOST_BIN}/descramble" \
            "${SBS_HOME}/util/descramble/descramble.cpp" 2>/dev/null || true
        gcc -std=gnu89 -I"${SBS_HOME}/util/talon" -o "${HOST_BIN}/talon" \
            "${SBS_HOME}/util/talon/talon.c" "${SBS_HOME}/util/talon/buffer.c" \
            "${SBS_HOME}/util/talon/sema.c" "${SBS_HOME}/util/talon/log.c" \
            "${SBS_HOME}/util/talon/process.c" -lpthread -lrt 2>/dev/null || true
        gcc -std=gnu89 -I"${SBS_HOME}/util/talon" -o "${HOST_BIN}/talonctl" \
            "${SBS_HOME}/util/talon/talonctl.c" "${SBS_HOME}/util/talon/sema.c" \
            "${SBS_HOME}/util/talon/log.c" -lpthread -lrt 2>/dev/null || true

        chmod +x "${HOST_BIN}/"* 2>/dev/null || true
    fi

    # Create platform symlinks for gethost.sh variants
    for VARIANT in "linux-unknown-libc2_27" "linux-i386-libc2_27" "linux-unknown-libc2_11" "linux-x86_64-libc2_11" "linux-x86_64-libc2_27"; do
        if [ "${VARIANT}" != "${HOST_DIR}" ] && [ ! -e "${SBS_HOME}/${VARIANT}" ]; then
            ln -sf "${HOST_DIR}" "${SBS_HOME}/${VARIANT}" 2>/dev/null || true
        fi
    done

    # Ensure all host platform bin directories contain essential shell & make symlinks
    for DIR in "${SBS_HOME}"/linux-*; do
        if [ -d "${DIR}/bin" ]; then
            ln -sf /bin/bash "${DIR}/bin/bash" 2>/dev/null || true
            ln -sf /bin/sh "${DIR}/bin/sh" 2>/dev/null || true
            ln -sf /usr/bin/make "${DIR}/bin/make" 2>/dev/null || true
            ln -sf /usr/bin/unzip "${DIR}/bin/unzip" 2>/dev/null || true
            ln -sf /usr/bin/zip "${DIR}/bin/zip" 2>/dev/null || true
        fi
    done
fi

# Ensure bld.inf case-insensitive compatibility across build trees
if [ -d "/interim/SFTools.LinuxBuild" ]; then
    find /interim/SFTools.LinuxBuild -name "BLD.INF" -execdir sh -c '[ ! -e bld.inf ] && ln -s BLD.INF bld.inf' \; 2>/dev/null || true
fi

# Export essential kernel and fileserver platform headers into /epoc32/include/platform
mkdir -p /epoc32/include/platform
if [ ! -f "/epoc32/include/platform/e32ldr_private.h" ]; then
    echo "[*] Exporting platform foundation headers..."
    if [ -d "/sf/os/kernelhwsrv/kernel/eka" ]; then
        (cd /sf/os/kernelhwsrv/kernel/eka && sbs -c tools2 --toolcheck=off EXPORT) >/dev/null 2>&1 || true
    fi
    if [ -d "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/group" ]; then
        (cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/group && sbs -c tools2 --toolcheck=off EXPORT) >/dev/null 2>&1 || true
    fi
fi
if [ -f "/sf/os/kernelhwsrv/kernel/eka/include/e32def.h" ]; then
    cp -f "/sf/os/kernelhwsrv/kernel/eka/include/e32def.h" "/epoc32/include/" 2>/dev/null || true
fi
if [ -f "/sf/os/kernelhwsrv/kernel/eka/include/e32def_private.h" ]; then
    cp -f "/sf/os/kernelhwsrv/kernel/eka/include/e32def_private.h" "/epoc32/include/platform/" 2>/dev/null || true
fi
if [ -f "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/f32image.h" ]; then
    cp -f "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/f32image.h" "/epoc32/include/platform/" 2>/dev/null || true
fi
if [ -f "/sf/os/kernelhwsrv/kernel/eka/include/e32cia.h" ]; then
    cp -f "/sf/os/kernelhwsrv/kernel/eka/include/e32cia.h" "/epoc32/include/" 2>/dev/null || true
fi

# Generate executive dispatch headers (genexec) if missing or dummy
if [ ! -f "/epoc32/include/exec_user.h" ] || ! grep -q "class Exec" "/epoc32/include/platform/exec_user.h" 2>/dev/null; then
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/kernel/genexec.pl" ] && [ -f "/sf/os/kernelhwsrv/kernel/eka/kernel/execs.txt" ]; then
        echo "[*] Generating executive dispatch headers (genexec)..."
        perl /sf/os/kernelhwsrv/kernel/eka/kernel/genexec.pl \
            -i /sf/os/kernelhwsrv/kernel/eka/kernel/execs.txt \
            -e /epoc32/include/platform/exec_enum.h \
            -u /epoc32/include/platform/exec_user.h \
            -k /epoc32/include/platform/kernel/exec_kernel.h 2>/dev/null || true
        cp -f /epoc32/include/platform/exec_enum.h /epoc32/include/ 2>/dev/null || true
        cp -f /epoc32/include/platform/exec_user.h /epoc32/include/ 2>/dev/null || true
        mkdir -p /epoc32/include/kernel /epoc32/include/platform/kernel
        cp -f /epoc32/include/platform/kernel/exec_kernel.h /epoc32/include/kernel/ 2>/dev/null || true
        cp -f /epoc32/include/platform/kernel/exec_kernel.h /epoc32/include/platform/kernel/ 2>/dev/null || true
    fi
fi

# Ensure EABI compiler runtime stub libraries (dfpaeabi, drtaeabi, scppnwdl) exist
mkdir -p /epoc32/release/armv5/lib /epoc32/release/armv5/udeb /epoc32/release/armv5/urel
for name in dfpaeabi drtaeabi scppnwdl; do
    if [ ! -f "/epoc32/release/armv5/lib/${name}.dso" ] && [ -f "/sf/os/kernelhwsrv/kernel/eka/compsupp/eabi/${name}u.def" ]; then
        if [ -x "/epoc32/tools/elf2e32" ] && [ -f "/epoc32/tools/prepdef.pl" ]; then
            perl /epoc32/tools/prepdef.pl "/sf/os/kernelhwsrv/kernel/eka/compsupp/eabi/${name}u.def" "/tmp/${name}.prep" 2>/dev/null || true
            elf2e32 --definput="/tmp/${name}.prep" --dso="/epoc32/release/armv5/lib/${name}.dso" --linkas="${name}.dll" 2>/dev/null || true
            cp -f "/epoc32/release/armv5/lib/${name}.dso" "/epoc32/release/armv5/lib/${name}{000a0000}.dso" 2>/dev/null || true
            rm -f "/tmp/${name}.prep"
        fi
    fi
done

# 7. Persist environment variables for subshells and login sessions
cat << EOF > /etc/profile.d/symbian.sh
export EPOCROOT="/"
export SBS_HOME="/sftools/dev/build/sbsv2/raptor"
export SBS_SHELL="/bin/bash"
export SBS_BUILD_DIR="${WORKSPACE_DIR}/out/build/epoc32"
export SBS_GCCE441BIN="/opt/symbian/toolchains/gcce/bin"
export SBS_GCCE432BIN="/opt/symbian/toolchains/gcce/bin"
export SBS_GCCE443BIN="/opt/symbian/toolchains/gcce/bin"
export PATH="/usr/local/bin:${SBS_HOME}/bin:/epoc32/tools:/opt/symbian/toolchains/gcce/bin:${PATH}"
export LANG="C.UTF-8"
export LC_ALL="C.UTF-8"
EOF

if ! grep -q "symbian.sh" /root/.bashrc 2>/dev/null; then
    echo "source /etc/profile.d/symbian.sh" >> /root/.bashrc
fi

echo "[*] Symbian build environment is READY."
echo "================================================================="

# Execute provided arguments or drop into interactive shell
set +e
if [ $# -eq 0 ]; then
    /bin/bash
    EXIT_CODE=$?
else
    "$@"
    EXIT_CODE=$?
fi
cleanup_workspace_symlinks
exit $EXIT_CODE
