#!/bin/bash
set -e

# ==============================================================================
# symbian-build: Convenient CLI orchestrator for building the Symbian codebase
# ==============================================================================

export EPOCROOT="${EPOCROOT:-/}"
export SBS_HOME="${SBS_HOME:-/sftools/dev/build/sbsv2/raptor}"
export SBS_SHELL="${SBS_SHELL:-/bin/bash}"
export PATH="/usr/local/bin:${SBS_HOME}/bin:/epoc32/tools:${PATH}"

show_help() {
    cat << 'EOF'
Usage: symbian-build <command> [options]

Commands:
  status                Display build environment status, paths, and toolchains
  setup                 Re-run repository mapping and initialize Raptor utilities
  tools                 Build host development tools (TOOLS2: elf2e32, rcomp, checklib)
  kernel [config]       Build EKA2 nanokernel/microkernel (default config: armv5_urel)
  userlib [config]      Build user library (euser) and file server (f32)
  component <path> [c]  Build a specific component directory (e.g. /sf/os/commsfw)
  system [config]       Build full system definition model (Symbian^4 / Symbian^3)
  clean                 Clean build artifacts and temporary files from /epoc32/build
  shell                 Launch an interactive bash subshell with Symbian environment
  help                  Show this help message

Configurations:
  armv5_urel            ARMv5 Release build (target hardware) [Default]
  armv5_udeb            ARMv5 Debug build (with debugging symbols)
  tools2                Host Linux x86 development tools
  tools2_rel            Host Linux x86 Release tools
  tools2_deb            Host Linux x86 Debug tools

Examples:
  symbian-build status
  symbian-build tools
  symbian-build kernel armv5_urel
  symbian-build component /sf/os/kernelhwsrv/kernel/eka armv5_urel
  symbian-build system armv5_urel
EOF
}

cmd_status() {
    echo "================================================================="
    echo " Symbian Environment Status"
    echo "================================================================="
    echo "EPOCROOT          : ${EPOCROOT}"
    echo "SBS_HOME          : ${SBS_HOME}"
    echo "Python version    : $(python --version 2>&1 || echo 'Missing')"
    echo "Host GCC version  : $(gcc --version 2>&1 | head -n 1 || echo 'Missing')"
    echo "Make version      : $(make --version 2>&1 | head -n 1 || echo 'Missing')"
    echo "-----------------------------------------------------------------"
    echo "Repository Mounts:"
    echo "  /sf             : $(test -d /sf && echo 'OK' || echo 'Not mounted')"
    echo "  /sf/os          : $(test -d /sf/os && echo 'OK' || echo 'Not mounted')"
    echo "  /sf/adaptation  : $(test -d /sf/adaptation && echo 'OK' || echo 'Not mounted')"
    echo "  /sf/mw          : $(test -d /sf/mw && echo 'OK' || echo 'Not mounted')"
    echo "  /sf/app         : $(test -d /sf/app && echo 'OK' || echo 'Not mounted')"
    echo "  /sftools        : $(test -d /sftools && echo 'OK' || echo 'Not mounted')"
    echo "-----------------------------------------------------------------"
    echo "Raptor (sbs):"
    if [ -x "${SBS_HOME}/bin/sbs" ]; then
        echo "  Binary          : ${SBS_HOME}/bin/sbs (Found)"
        HOST_DIR=$("${SBS_HOME}/bin/gethost.sh" -d 2>/dev/null || echo "unknown")
        echo "  Host Platform   : ${HOST_DIR}"
        echo "  Talon status    : $(test -x "${SBS_HOME}/${HOST_DIR}/bin/talon" && echo 'Compiled & Ready' || echo 'Missing')"
    else
        echo "  Binary          : Missing at ${SBS_HOME}/bin/sbs"
    fi
    echo "-----------------------------------------------------------------"
    echo "Toolchains:"
    GCCE_BIN="${SBS_GCCE441BIN:-/opt/symbian/toolchains/gcce/bin}"
    if [ -x "${GCCE_BIN}/arm-none-symbianelf-gcc" ]; then
        echo "  ARM GCCE        : $(${GCCE_BIN}/arm-none-symbianelf-gcc --version 2>&1 | head -n 1) (Ready)"
    else
        echo "  ARM GCCE        : Missing at ${GCCE_BIN}"
    fi
    if [ -n "${RVCT22BIN}" ] && [ -x "${RVCT22BIN}/armcc" ]; then
        echo "  ARM RVCT 2.2    : $(${RVCT22BIN}/armcc --vsn 2>&1 | head -n 1) (Ready)"
    else
        echo "  ARM RVCT 2.2    : Not configured (Defaulting to GCCE for ARM targets)"
    fi
    echo "================================================================="
}

cmd_tools() {
    echo "[*] Building Host Development Tools (TOOLS2)..."
    BUILD_DIR="/sftools/dev/build"
    if [ -d "/interim/SFTools.LinuxBuild" ]; then
        BUILD_DIR="/interim/SFTools.LinuxBuild"
    fi

    # Ensure essential platform headers are exported before compiling host tools
    mkdir -p /epoc32/include/platform
    if [ ! -f "/epoc32/include/platform/e32ldr_private.h" ]; then
        if [ -d "/sf/os/kernelhwsrv/kernel/eka" ]; then
            echo "[*] Exporting platform foundation kernel headers..."
            (cd /sf/os/kernelhwsrv/kernel/eka && sbs -c tools2 --toolcheck=off EXPORT) >/dev/null 2>&1 || true
        fi
    fi
    if [ -f "/sf/os/kernelhwsrv/kernel/eka/include/e32def_private.h" ]; then
        cp -f "/sf/os/kernelhwsrv/kernel/eka/include/e32def_private.h" "/epoc32/include/platform/" 2>/dev/null || true
    fi
    if [ -f "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/f32image.h" ]; then
        cp -f "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/f32image.h" "/epoc32/include/platform/" 2>/dev/null || true
    fi

    cd "${BUILD_DIR}"
    if [ -f "bld.inf" ] || [ -f "BLD.INF" ]; then
        sbs -c tools2 --toolcheck=off
    elif [ -d "group" ] && ([ -f "group/bld.inf" ] || [ -f "group/BLD.INF" ]); then
        cd group
        sbs -c tools2 --toolcheck=off
    else
        # Build individual tool components
        for COMP in e32tools/elf2e32 bintools/checklib bintools/rcomp bintools/elftools; do
            if [ -d "${BUILD_DIR}/${COMP}/group" ]; then
                echo "[*] Compiling ${COMP}..."
                (cd "${BUILD_DIR}/${COMP}/group" && sbs -c tools2 --toolcheck=off) || true
            fi
        done
    fi
    mkdir -p /workspace/.epoc32_tools
    cp -rn /epoc32/tools/* /workspace/.epoc32_tools/ 2>/dev/null || true
    echo "[SUCCESS] Host development tools build finished."
}

sync_canonical_headers() {
    mkdir -p /epoc32/include/platform /epoc32/include/gcce /epoc32/include/rvct

    # 1. Canonical EKA2 kernel headers (takes precedence over Public_API SDK headers)
    if [ -d "/sf/os/kernelhwsrv/kernel/eka/include" ]; then
        cp -rf /sf/os/kernelhwsrv/kernel/eka/include/* /epoc32/include/ 2>/dev/null || true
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

    # 2. Toolchain runtime support headers (gcce.h, rvct.h, symcpp.h)
    if [ -d "/sf/os/kernelhwsrv/kernel/eka/compsupp" ]; then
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

    # 3. Example RTOS personality headers
    if [ -d "/sf/os/kernelhwsrv/kernel/eka/personality/example" ]; then
        mkdir -p /epoc32/include/platform/personality/example
        cp -f /sf/os/kernelhwsrv/kernel/eka/personality/example/*.h /epoc32/include/platform/personality/example/ 2>/dev/null || true
    fi

    # 4. Fileserver and DomainMgr private and platform headers
    if [ -d "/sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc" ]; then
        cp -rf /sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/* /epoc32/include/platform/ 2>/dev/null || true
        cp -rf /sf/os/kernelhwsrv/userlibandfileserver/fileserver/inc/* /epoc32/include/ 2>/dev/null || true
    fi
    if [ -d "/sf/os/kernelhwsrv/userlibandfileserver/domainmgr/inc" ]; then
        cp -rf /sf/os/kernelhwsrv/userlibandfileserver/domainmgr/inc/* /epoc32/include/platform/ 2>/dev/null || true
        cp -rf /sf/os/kernelhwsrv/userlibandfileserver/domainmgr/inc/* /epoc32/include/ 2>/dev/null || true
    fi

    # 5. HAL headers (hal.h, hal_data.h)
    if [ -d "/sf/os/kernelhwsrv/halservices/hal/inc" ]; then
        cp -f /sf/os/kernelhwsrv/halservices/hal/inc/*.h /epoc32/include/platform/ 2>/dev/null || true
        cp -f /sf/os/kernelhwsrv/halservices/hal/inc/*.h /epoc32/include/ 2>/dev/null || true
    fi
}

cmd_kernel() {
    CONFIG="${1:-armv5_urel}"
    BUILD_TYPE="${CONFIG#*_}"
    sync_canonical_headers

    # Automatically ensure host tools (elf2e32) are present
    if [ ! -x "/epoc32/tools/elf2e32" ]; then
        if [ -x "/workspace/.epoc32_tools/elf2e32" ]; then
            echo "[*] Restoring host tools from .epoc32_tools..."
            cp -rn /workspace/.epoc32_tools/* /epoc32/tools/ 2>/dev/null || true
            chmod +x /epoc32/tools/* 2>/dev/null || true
        else
            echo "[*] Host development tools (elf2e32) not found in /epoc32/tools. Building tools first..."
            cmd_tools
        fi
    fi

    # Ensure prerequisite User Library (euser) is built if euser.dso or edllstub.lib are missing
    if [ ! -f "/epoc32/release/armv5/lib/euser.dso" ] || [ ! -f "/epoc32/release/armv5/${BUILD_TYPE}/edllstub.lib" ]; then
        echo "[*] Building prerequisite User Library (euser) with config: ${CONFIG}..."
        (cd /sf/os/kernelhwsrv/kernel/eka/euser && sbs -c "${CONFIG}")
    fi

    echo "[*] Building EKA2 Kernel with config: ${CONFIG}..."
    cd /sf/os/kernelhwsrv/kernel/eka
    sbs -c "${CONFIG}"

    # Cache built target binaries
    mkdir -p /workspace/.epoc32_release
    cp -rn /epoc32/release/* /workspace/.epoc32_release/ 2>/dev/null || true

    echo "[SUCCESS] Kernel build completed."
}

cmd_userlib() {
    CONFIG="${1:-armv5_urel}"
    sync_canonical_headers

    echo "[*] Building User Library (euser) with config: ${CONFIG}..."
    (cd /sf/os/kernelhwsrv/kernel/eka/euser && sbs -c "${CONFIG}")
    mkdir -p /workspace/.epoc32_release
    cp -rn /epoc32/release/* /workspace/.epoc32_release/ 2>/dev/null || true

    echo "[*] Building File Server (f32) with config: ${CONFIG}..."
    cd /sf/os/kernelhwsrv/userlibandfileserver
    sbs -c "${CONFIG}"
    cp -rn /epoc32/release/* /workspace/.epoc32_release/ 2>/dev/null || true
    echo "[SUCCESS] User library and file server build completed."
}

cmd_component() {
    COMP_PATH="$1"
    CONFIG="${2:-armv5_urel}"
    sync_canonical_headers
    if [ -z "$COMP_PATH" ]; then
        echo "[ERROR] Component path required."
        exit 1
    fi

    if [ ! -d "$COMP_PATH" ]; then
        echo "[ERROR] Directory does not exist: $COMP_PATH"
        exit 1
    fi

    echo "[*] Building component: ${COMP_PATH} [${CONFIG}]..."
    cd "${COMP_PATH}"
    if [ -d "group" ] && ([ -f "group/bld.inf" ] || [ -f "group/BLD.INF" ]); then
        cd group
    fi
    sbs -c "${CONFIG}"
    echo "[SUCCESS] Component build completed: ${COMP_PATH}"
}

cmd_system() {
    CONFIG="${1:-armv5_urel}"
    SYSDEF="/sf/os/deviceplatformrelease/foundation_system/system_model/system_definition.xml"
    if [ ! -f "$SYSDEF" ]; then
        echo "[ERROR] System definition file not found at: $SYSDEF"
        exit 1
    fi

    echo "[*] Building full system definition model: ${SYSDEF} [${CONFIG}]..."
    sbs -s "$SYSDEF" -c "${CONFIG}"
    echo "[SUCCESS] System definition build completed."
}

cmd_clean() {
    echo "[*] Cleaning build artifacts..."
    rm -rf /epoc32/build/* 2>/dev/null || true
    echo "[SUCCESS] Clean complete."
}

ACTION="${1:-help}"
shift || true

case "${ACTION}" in
    status)
        cmd_status
        ;;
    setup)
        /opt/symbian/scripts/entrypoint.sh /bin/true
        ;;
    tools)
        cmd_tools
        ;;
    kernel)
        cmd_kernel "$@"
        ;;
    userlib)
        cmd_userlib "$@"
        ;;
    component)
        cmd_component "$@"
        ;;
    system)
        cmd_system "$@"
        ;;
    clean)
        cmd_clean
        ;;
    shell)
        exec /bin/bash
        ;;
    help|--help|-h)
        show_help
        ;;
    *)
        echo "Unknown command: ${ACTION}"
        show_help
        exit 1
        ;;
esac
