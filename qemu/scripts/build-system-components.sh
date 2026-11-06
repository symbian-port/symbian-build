#!/bin/bash
# Build the deliberately bounded classic UI/Qt stack used by rom-system.
# Runs inside the symbian-build container after the Syborg baseport is built.
set -euo pipefail
umask 000

WS="${WORKSPACE_DIR:-/workspace}"
MANIFEST="$WS/qemu/rom/system-components.conf"
BUILD="$WS/out/build/system"
LOGS="$WS/out/rom/logs/system"
RELEASE=/epoc32/release/armv5/urel
KERNEL_LIBDIR=/epoc32/release/armv5/lib
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

mkdir -p "$BUILD" "$LOGS" "$WS/.epoc32_release" "$WS/.epoc32_data" "$WS/.epoc32_include"
trap 'checkpoint_epoc; chmod -R a+rwX "$WS/out" "$WS/.epoc32_release" "$WS/.epoc32_data" "$WS/.epoc32_include" 2>/dev/null || true' EXIT

run_logged() { # label working-directory command...
    local label="$1" directory="$2"; shift 2
    local log="$LOGS/$label.log" rc=0
    [ -d "$directory" ] || { echo "[!] component directory missing: $directory"; return 1; }
    echo "    $label"
    (cd "$directory" && "$@") >"$log" 2>&1 || rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "[!] $label failed (log: ${log#$WS/})"
        tail -40 "$log"
        return "$rc"
    fi
    echo "      complete (log: ${log#$WS/})"
}

checkpoint_epoc() {
    rsync -a /epoc32/release/ "$WS/.epoc32_release/" 2>/dev/null || cp -a --remove-destination /epoc32/release/. "$WS/.epoc32_release/"
    rsync -a /epoc32/data/ "$WS/.epoc32_data/" 2>/dev/null || cp -a --remove-destination /epoc32/data/. "$WS/.epoc32_data/"
    rsync -a /epoc32/include/ "$WS/.epoc32_include/" 2>/dev/null || cp -a --remove-destination /epoc32/include/. "$WS/.epoc32_include/"
}

# SBS resolves the implicit first library for an LDD/PDD from armv5/lib, while
# the QEMU bootstrap keeps its rebuilt entry archives in urel for ROM input.
# Make the same archives visible in both locations before building drivers.
mkdir -p "$KERNEL_LIBDIR"
for entry_library in evar.lib eext.lib edev.lib; do
    if [ -f "$RELEASE/$entry_library" ]; then
        install -m 755 "$RELEASE/$entry_library" "$KERNEL_LIBDIR/$entry_library"
    fi
done

if [ -f "$WS/qemu/rom/wsini.ini" ]; then
    mkdir -p /epoc32/data "$WS/.epoc32_data"
    # Keep the tracked file reviewable while preserving the UTF-16 format
    # expected by Window Server in the ROM.
    iconv -f UTF-8 -t UTF-16 "$WS/qemu/rom/wsini.ini" \
        -o /epoc32/data/wsini.ini
    install -m 644 /epoc32/data/wsini.ini /epoc32/data/WSINI.ini
    install -m 644 /epoc32/data/wsini.ini "$WS/.epoc32_data/wsini.ini"
    install -m 644 /epoc32/data/wsini.ini "$WS/.epoc32_data/WSINI.ini"
fi

if [ -d "$WS/qemu/rom/cenrep" ]; then
    mkdir -p /epoc32/data/z/private/10202be9 /epoc32/data/Z/private/10202BE9 \
             "$WS/.epoc32_data/z/private/10202be9" "$WS/.epoc32_data/Z/private/10202BE9"
    for crf in "$WS/qemu/rom/cenrep/"*.txt; do
        bcrf=$(basename "$crf")
        install -m 644 "$crf" "/epoc32/data/z/private/10202be9/$bcrf"
        install -m 644 "$crf" "/epoc32/data/Z/private/10202BE9/$bcrf"
        install -m 644 "$crf" "$WS/.epoc32_data/z/private/10202be9/$bcrf"
        install -m 644 "$crf" "$WS/.epoc32_data/Z/private/10202BE9/$bcrf"
    done
    for crf in "$WS/qemu/rom/cenrep/"*.txt.in; do
        bcrf=$(basename "$crf" .in)
        iconv -f UTF-8 -t UTF-16 "$crf" > "/epoc32/data/z/private/10202be9/$bcrf"
        install -m 644 "/epoc32/data/z/private/10202be9/$bcrf" "/epoc32/data/Z/private/10202BE9/$bcrf"
        install -m 644 "/epoc32/data/z/private/10202be9/$bcrf" "$WS/.epoc32_data/z/private/10202be9/$bcrf"
        install -m 644 "/epoc32/data/z/private/10202be9/$bcrf" "$WS/.epoc32_data/Z/private/10202BE9/$bcrf"
    done
fi

if [ -f "$WS/repos/oss.FCL.sf.incubator.stemkit/commdb/cccccc00.cre" ]; then
    mkdir -p /epoc32/data/z/private/10202be9 /epoc32/data/Z/private/10202BE9 \
             "$WS/.epoc32_data/z/private/10202be9" "$WS/.epoc32_data/Z/private/10202BE9"
    install -m 644 "$WS/repos/oss.FCL.sf.incubator.stemkit/commdb/cccccc00.cre" /epoc32/data/z/private/10202be9/cccccc00.cre
    install -m 644 "$WS/repos/oss.FCL.sf.incubator.stemkit/commdb/cccccc00.cre" /epoc32/data/Z/private/10202BE9/cccccc00.cre
    install -m 644 "$WS/repos/oss.FCL.sf.incubator.stemkit/commdb/cccccc00.cre" "$WS/.epoc32_data/z/private/10202be9/cccccc00.cre"
    install -m 644 "$WS/repos/oss.FCL.sf.incubator.stemkit/commdb/cccccc00.cre" "$WS/.epoc32_data/Z/private/10202BE9/cccccc00.cre"
fi

LANG_SRC="$WS/repos/oss.FCL.sf.os.deviceplatformrelease/Version/data/Languages.txt"
if [ -f "$LANG_SRC" ]; then
    mkdir -p /epoc32/data/z/resource/bootdata /epoc32/data/Z/Resource/bootdata \
             "$WS/.epoc32_data/z/resource/bootdata" "$WS/.epoc32_data/Z/Resource/bootdata"
    install -m 644 "$LANG_SRC" /epoc32/data/z/resource/bootdata/languages.txt
    install -m 644 "$LANG_SRC" /epoc32/data/Z/Resource/bootdata/languages.txt
    install -m 644 "$LANG_SRC" "$WS/.epoc32_data/z/resource/bootdata/languages.txt"
    install -m 644 "$LANG_SRC" "$WS/.epoc32_data/Z/Resource/bootdata/languages.txt"
fi

echo "=== [system 1/5] native Symbian UI services (ordered manifest) ==="
[ -f "$MANIFEST" ] || { echo "[!] missing component manifest: $MANIFEST"; exit 1; }
MANIFEST_STAMP="$BUILD/.manifest_done"
if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$MANIFEST_STAMP" ] || [ "$MANIFEST" -nt "$MANIFEST_STAMP" ]; then
    while IFS='|' read -r label directory command; do
        case "$label" in ""|\#*) continue ;; esac
        [ -n "$directory" ] && [ -n "$command" ] || {
            echo "[!] malformed component manifest entry: $label|$directory|$command"; exit 1; }
        run_logged "$label" "$directory" bash -lc "$command"
    done <"$MANIFEST"
    touch "$MANIFEST_STAMP"
    checkpoint_epoc
else
    echo "    manifest components up to date (stamp: ${MANIFEST_STAMP#$WS/})"
fi

echo "=== [system 2/5] syborgshell Avkon launcher and guest apps ==="
run_logged syborgshell "$WS/qemu/guest/syborgshell/group" \
    sbs --use-rsg-casefolding -b bld.inf -c armv5_urel
run_logged systeminfo "$WS/qemu/guest/systeminfo/group" \
    sbs --use-rsg-casefolding -b bld.inf -c armv5_urel
checkpoint_epoc

QT_SOURCE="$WS/repos/oss.FCL.sf.mw.qt"
QT_BUILD="$BUILD/qt"
QT_MOBILITY_SOURCE="$WS/repos/oss.FCL.sf.mw.qtmobility"
QT_MOBILITY_BUILD="$BUILD/qtmobility"

echo "=== [system 3/5] Qt 4.7 host tools and ARM libraries ==="
chmod +x "$QT_SOURCE/configure" "$QT_SOURCE/bin/syncqt" 2>/dev/null || true
find "$QT_SOURCE/config.tests" -type f -name '*.test' -exec chmod +x {} + 2>/dev/null || true
mkdir -p "$QT_BUILD"
if [ ! -x "$QT_BUILD/config.status" ]; then
    run_logged qt-configure "$QT_BUILD" "$QT_SOURCE/configure" \
        -opensource -confirm-license -release -shared \
        -platform linux-g++ -xplatform symbian-sbsv2 \
        -prefix /epoc32 -graphicssystem raster \
        -no-opengl -no-openvg -no-webkit -no-phonon -no-multimedia \
        -no-declarative -no-script -no-scripttools -no-xmlpatterns \
        -no-qt3support -no-dbus -no-accessibility \
        -no-openssl -no-cups -no-nis -no-glib -no-gtkstyle \
        -qt-zlib -qt-libpng -qt-libjpeg -qt-libtiff -qt-libmng \
        -make libs -make tools -nomake examples -nomake demos
fi

# Qt's Symbian configure pass creates target wrappers for these tools as well.
# Re-run qmake with the host spec in their canonical shadow directories so the
# generators used by the ARM build are native Linux executables.
for tool in bootstrap moc rcc uic; do
    tool_build="$QT_BUILD/src/tools/$tool"
    if [ ! -x "$QT_BUILD/bin/$tool" ]; then
        run_logged "qt-host-$tool-qmake" "$tool_build" env QTDIR="$QT_BUILD" \
            "$QT_BUILD/bin/qmake" -spec "$QT_SOURCE/mkspecs/linux-g++" \
            "$QT_SOURCE/src/tools/$tool/$tool.pro"
        run_logged "qt-host-$tool-build" "$tool_build" make -j"$JOBS"
    fi
done

# Prepare templates, mkspecs, runtime DSOs, and shadow symlinks for ARM build
mkdir -p /epoc32/tools/makefile_templates/qt "$WS/.epoc32_tools/makefile_templates/qt"
cp -rf "$QT_SOURCE/mkspecs/symbian-sbsv2/flm/qt/"* /epoc32/tools/makefile_templates/qt/
cp -rf "$QT_SOURCE/src/s60installs/deviceconfiguration/qtconfig."* /epoc32/tools/makefile_templates/qt/
cp -rf "$QT_SOURCE/mkspecs/symbian-sbsv2/flm/qt/"* "$WS/.epoc32_tools/makefile_templates/qt/"
cp -rf "$QT_SOURCE/src/s60installs/deviceconfiguration/qtconfig."* "$WS/.epoc32_tools/makefile_templates/qt/"

mkdir -p /epoc32/mkspecs
cp -rf "$QT_SOURCE/mkspecs/"* /epoc32/mkspecs/

# Note: libstdcppv5.dso and stdnew.dso are generated with proper versions and UID3s by generate-import-libraries.sh


# Relative symlink for include
if [ ! -L "$QT_SOURCE/include" ]; then
    rm -rf "$QT_SOURCE/include"
    ln -s ../../out/build/system/qt/include "$QT_SOURCE/include"
fi

# Ensure source symlinks into build directory for all Qt source files (once)
if [ ! -f "$QT_BUILD/.prepared" ]; then
    python3 -c "
import os
qt_src = '$QT_SOURCE'
qt_bld = '$QT_BUILD'
for root, dirs, files in os.walk(qt_src):
    rel = os.path.relpath(root, qt_src)
    if rel == '.' or rel.startswith('.git') or rel.startswith('config.tests'):
        continue
    target_dir = os.path.join(qt_bld, rel)
    os.makedirs(target_dir, exist_ok=True)
    for f in files:
        target_file = os.path.join(target_dir, f)
        if not os.path.lexists(target_file):
            src_file = os.path.join(root, f)
            rel_src = os.path.relpath(src_file, target_dir)
            os.symlink(rel_src, target_file)
"

    # Symlink .moc, .rcc, .uic between build and source
    for mod in src/corelib src/gui src/network src/svg src/plugins/s60; do
        s_mod="$QT_SOURCE/$mod"
        b_mod="$QT_BUILD/$mod"
        for hidden in .moc .rcc .uic; do
            s_hid="$s_mod/$hidden"
            b_hid="$b_mod/$hidden"
            mkdir -p "$s_hid/release-shared"
            if [ -L "$b_hid" ] || [ ! -e "$b_hid" ]; then
                rm -f "$b_hid"
                ln -s "$s_hid" "$b_hid"
            fi
        done
    done

    # Ensure all MMP files link libstdcppv5 and define __SYMBIAN_STDCPP_SUPPORT__
    python3 -c "
import glob
for path in glob.glob('$QT_BUILD/**/*.mmp', recursive=True):
    try:
        with open(path, 'r', encoding='latin-1') as f:
            c = f.read()
    except Exception:
        continue
    ch = False
    if 'LIBRARY\t\tlibstdcpp.lib' in c:
        c = c.replace('LIBRARY\t\tlibstdcpp.lib', 'LIBRARY\t\tlibstdcppv5.lib\nLIBRARY\t\tstdnew.lib')
        ch = True
    elif 'LIBRARY libstdcpp.lib' in c:
        c = c.replace('LIBRARY libstdcpp.lib', 'LIBRARY libstdcppv5.lib\nLIBRARY stdnew.lib')
        ch = True
    if '__SYMBIAN_STDCPP_SUPPORT__' not in c:
        if 'MACRO\t\tQT_SHARED' in c:
            c = c.replace('MACRO\t\tQT_SHARED', 'MACRO\t\tQT_SHARED\nMACRO\t\t__SYMBIAN_STDCPP_SUPPORT__')
            ch = True
        elif '// Qt Macros' in c:
            c = c.replace('// Qt Macros', '// Qt Macros\nMACRO\t\t__SYMBIAN_STDCPP_SUPPORT__')
            ch = True
    if ch:
        with open(path, 'w', encoding='latin-1') as f:
            f.write(c)
"
    touch "$QT_BUILD/.prepared"
fi

# Build just the target modules and plug-ins used by the two demos.  Invoking
# the generated top-level Makefile would also pull QtSql, QtScript, Designer and
# other unrelated projects into this intentionally reduced image.
qt_targets=(
    src/corelib src/gui src/network src/svg src/xml
    src/plugins/imageformats src/plugins/iconengines src/plugins/s60/5_0
)
for target in "${qt_targets[@]}"; do
    label="${target//\//-}"
    case "$target" in
        src/corelib) out_target="$RELEASE/QtCore.dll" ;;
        src/gui) out_target="$RELEASE/QtGui.dll" ;;
        src/network) out_target="$RELEASE/QtNetwork.dll" ;;
        src/svg) out_target="$RELEASE/QtSvg.dll" ;;
        src/xml) out_target="$RELEASE/QtXml.dll" ;;
        src/plugins/imageformats) out_target="$RELEASE/qjpeg.dll" ;;
        src/plugins/iconengines) out_target="$RELEASE/qsvgicon.dll" ;;
        src/plugins/s60/5_0) out_target="$RELEASE/qts60plugin_5_0.dll" ;;
        *) out_target="" ;;
    esac
    if [ "${FORCE_REBUILD:-0}" = 1 ] || [ -z "$out_target" ] || [ ! -f "$out_target" ]; then
        run_logged "qt-arm-$label" "$QT_BUILD/$target" make -j"$JOBS" release-armv5
    fi
done
checkpoint_epoc

# Qt on Symbian finds plug-ins only through stub files under
# \resource\qt\plugins\<type>\; the DLLs themselves load from sys\bin. Qt's
# src/s60installs project would generate the stubs while packaging the whole
# SIS, so write them here for the plug-ins built above. Without them QImage
# cannot decode JPEG and the demos' background images silently stay blank.
# StemKit's closure already lists these ROM paths.
for plugin in imageformats/qgif imageformats/qico imageformats/qjpeg \
              imageformats/qmng imageformats/qsvg imageformats/qtiff \
              iconengines/qsvgicon; do
    [ -f "$RELEASE/${plugin#*/}.dll" ] || {
        echo "[!] Qt plug-in missing: $RELEASE/${plugin#*/}.dll"; exit 1; }
    mkdir -p "/epoc32/data/z/resource/qt/plugins/${plugin%/*}"
    echo "This file is a Qt plugin stub file. The real Qt plugin is located in /sys/bin." \
        >"/epoc32/data/z/resource/qt/plugins/$plugin.qtplugin"
done
checkpoint_epoc

for lib in QtCore QtGui QtNetwork QtSvg QtXml; do
    if [ -f "$RELEASE/$lib.dll" ]; then
        lower=$(echo "$lib" | tr '[:upper:]' '[:lower:]')
        ln -sf "$lib.dll" "$RELEASE/$lower.dll" 2>/dev/null || true
        ln -sf "$lib.dso" "$KERNEL_LIBDIR/$lower.dso" 2>/dev/null || true
        cp -a "$RELEASE/$lower.dll" "$WS/.epoc32_release/armv5/urel/" 2>/dev/null || true
        cp -a "$KERNEL_LIBDIR/$lower.dso" "$WS/.epoc32_release/armv5/lib/" 2>/dev/null || true
    fi
done
mkdir -p /epoc32/bin
for tool in qmake moc rcc uic; do
    if [ -x "$QT_BUILD/bin/$tool" ]; then
        install -m 755 "$QT_BUILD/bin/$tool" /epoc32/bin/
        install -m 755 "$QT_BUILD/bin/$tool" /epoc32/tools/
        install -m 755 "$QT_BUILD/bin/$tool" "$WS/.epoc32_tools/"
    elif [ -x "/epoc32/tools/$tool" ]; then
        install -m 755 "/epoc32/tools/$tool" /epoc32/bin/
    fi
    [ -x "/epoc32/bin/$tool" ] || { echo "[!] Qt host tool missing: $tool"; exit 1; }
done

echo "=== [system 4/5] Qt Mobility bearer/location and demos ==="
chmod +x "$QT_MOBILITY_SOURCE/configure" "$QT_MOBILITY_SOURCE/bin/"* 2>/dev/null || true
mkdir -p "$QT_MOBILITY_BUILD"
if [ ! -f "$QT_MOBILITY_BUILD/Makefile" ]; then
    run_logged qtmobility-configure "$QT_MOBILITY_BUILD" env \
        PATH="$QT_BUILD/bin:$PATH" QTDIR="$QT_BUILD" \
        QMAKESPEC="$QT_SOURCE/mkspecs/symbian-sbsv2" \
        "$QT_MOBILITY_SOURCE/configure" -release -no-docs -no-tools \
        -modules "bearer location"
fi
if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$RELEASE/qtmobility.dll" ]; then
    run_logged qtmobility-build "$QT_MOBILITY_BUILD" make -j"$JOBS" release-armv5
fi
checkpoint_epoc

mkdir -p /epoc32/mkspecs/features
cp -f "$QT_MOBILITY_BUILD/features/"*.prf /epoc32/mkspecs/features/ 2>/dev/null || true
cp -f "$QT_MOBILITY_SOURCE/features/"*.prf /epoc32/mkspecs/features/ 2>/dev/null || true

mkdir -p "$BUILD/apps"
ln -sfn "$QT_SOURCE/demos/shared" "$BUILD/apps/shared"
ln -sfn "$QT_MOBILITY_SOURCE/examples/satellitedialog" "$BUILD/apps/satellitedialog"
ln -sfn "$QT_MOBILITY_SOURCE/examples/flickrdemo" "$BUILD/apps/flickrdemo"

# The symbian-sbsv2 generator compiles a shadow build from SOURCEPATH . and
# resolves quoted includes there, but qmake writes the .loc file and moc, rcc
# and uic write their outputs into the project directory. Link both into the
# shadow directory; generated files do not exist until sbs runs.
link_into_shadow() { # target shadow-directory
    local name="${1##*/}"
    if [ ! -e "$2/$name" ] && [ ! -L "$2/$name" ]; then
        ln -s "$1" "$2/$name"
    fi
}

mirror_qmake_sources() { # project-directory shadow-directory
    local source_dir="$1" app_build="$2" entry
    for entry in "$source_dir"/* "$source_dir"/.[!.]*; do
        [ -e "$entry" ] && link_into_shadow "$entry" "$app_build"
    done
    [ -f "$app_build/bld.inf" ] || return 0
    for entry in $(grep -o -E -- '-o +[^ ]+' "$app_build/bld.inf" | sed 's/^-o *//'); do
        [ "${entry%/*}" = "$source_dir" ] && link_into_shadow "$entry" "$app_build"
    done
    return 0
}

build_qmake_app() { # label .pro
    local label="$1" project="$2" app_build="$BUILD/apps/$1"
    mkdir -p "$app_build"
    local bin="$RELEASE/$label.exe"
    [ "$label" = demo_shared ] && bin="$RELEASE/demo_shared.lib"
    if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$bin" ] || [ "$project" -nt "$bin" ]; then
        if [ ! -f "$app_build/bld.inf" ] || [ "$project" -nt "$app_build/bld.inf" ]; then
            run_logged "$label-qmake" "$app_build" env QTDIR="$QT_BUILD" \
                QMAKEPATH="$QT_MOBILITY_BUILD" "$QT_BUILD/bin/qmake" \
                -spec symbian-sbsv2 "$project"
            mirror_qmake_sources "${project%/*}" "$app_build"
        fi
        if [ -f "$app_build/bld.inf" ]; then
            run_logged "$label-build" "$app_build" sbs -b bld.inf -c armv5_urel
        else
            run_logged "$label-build" "$app_build" make -j"$JOBS" release-armv5
        fi
    fi
}

# Deform, pathstroke and gradients link this static library of shared widgets.
build_qmake_app demo_shared "$QT_SOURCE/demos/shared/shared.pro"
build_qmake_app deform "$QT_SOURCE/demos/deform/deform.pro"
build_qmake_app weatherinfo "$QT_MOBILITY_SOURCE/examples/weatherinfo/weatherinfo.pro"
build_qmake_app pathstroke "$QT_SOURCE/demos/pathstroke/pathstroke.pro"
build_qmake_app gradients "$QT_SOURCE/demos/gradients/gradients.pro"
build_qmake_app raycasting "$QT_SOURCE/demos/embedded/raycasting/raycasting.pro"
build_qmake_app animatedtiles "$QT_SOURCE/examples/animation/animatedtiles/animatedtiles.pro"
build_qmake_app padnavigator "$QT_SOURCE/examples/graphicsview/padnavigator/padnavigator.pro"
build_qmake_app blurpicker "$QT_SOURCE/examples/effects/blurpicker/blurpicker.pro"
build_qmake_app tetrix "$QT_SOURCE/examples/widgets/tetrix/tetrix.pro"
checkpoint_epoc

echo "=== [system 5/5] publish and verify system outputs ==="
cp -a /epoc32/release/. "$WS/.epoc32_release/"
cp -a /epoc32/data/. "$WS/.epoc32_data/"

required=(
    sysstatemgr.exe fbserv.exe ewsrv.exe apserv.dll apsexe.exe
    akncapserver.exe syborgshell.exe systeminfo.exe QtCore.dll QtGui.dll QtNetwork.dll
    QtSvg.dll qts60plugin_5_0.dll demo_shared.lib deform.exe weatherinfo.exe
    pathstroke.exe gradients.exe raycasting.exe animatedtiles.exe
    padnavigator.exe blurpicker.exe tetrix.exe HelloWorldBasic.exe nac.exe
    lockclient.dll ImageTransform.dll jpegexifplugin.dll jpegimageframeplugin.dll
    AKNSKINSRV.dll c32.dll commdb.dll esock.dll commonui.dll sendas2.dll imut.dll
    ServiceHandler.dll splashscreen.exe touchfeedback.dll
    FontProvider.dll ode.dll oodmonitor.dll oommonitor.dll QtXml.dll
    eikcoctl.dll eikdlg.dll eikcdlg.dll avkonfep.dll aknfepuiinterface.dll
    101fe2aa.dll cdlserver.exe apstart.dll
    c32exe.exe c32start.exe esocksvr.dll nullagt.agt ethint.nif ether802.dll
    EtherPkt.drv tcpip6.prt enet.ldd _syborg_ethernet.pdd
    agentdialog.dll esockmessagesimpl.dll logwrap.dll logcli.dll
    agentprcore.dll simpleselectorbase.dll coreproviders.dll
    agentpr.dll coreprovidersecom.dll
    mobilitycoreproviders.dll upscoreproviders.dll
    etel.dll etelmm.dll etelpckt.dll umtsif.dll addressinfo.prt
    netstsrv.dll netcfgext.dll ipproto.dll
    netups.dll iptransportimpl.dll iptransport.dll iptransportmanagement.dll
    ipaddrinfoparams.dll subconparams.dll
)
missing=0
for name in "${required[@]}"; do
    if ! find "$RELEASE" -maxdepth 1 -type f -iname "$name" -print -quit | grep -q .; then
        echo "  MISSING: $RELEASE/$name"
        missing=$((missing + 1))
    fi
done
[ "$missing" -eq 0 ] || { echo "[!] $missing required system binary/binaries missing"; exit 1; }
echo "[+] required SSM, UI, Qt and demo binaries are present"
