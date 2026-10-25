#!/bin/bash
# Generate ARMv5 EABI import libraries (.dso) from SDK/PDK DEF files
# to satisfy GCCE linker resolution for full-system components.
set -euo pipefail

LIBDIR=/epoc32/release/armv5/lib
mkdir -p "$LIBDIR"

generate_dso() {
    local def="$1"
    local name="$2"
    local dll="$3"
    local uid3="${4:-}"
    local ver="${5:-000a0000}"

    if [ ! -f "$def" ]; then
        echo "[!] DEF file missing: $def" >&2
        return 1
    fi

    # Always write the real file to lowercase name to avoid conflicts
    local lower=$(echo "$name" | tr '[:upper:]' '[:lower:]')
    local upper=$(echo "$name" | tr '[:lower:]' '[:upper:]')

    # Fast-path: if DSO already exists and is newer than DEF, ensure symlinks and return
    if [ "${FORCE_REBUILD:-0}" != 1 ] && [ -f "$LIBDIR/$lower.dso" ] && [ "$LIBDIR/$lower.dso" -nt "$def" ]; then
        if [ "$name" != "$lower" ] && [ ! -e "$LIBDIR/$name.dso" ]; then
            ln -sf "$lower.dso" "$LIBDIR/$name.dso"
        fi
        if [ "$upper" != "$lower" ] && [ ! -e "$LIBDIR/$upper.dso" ]; then
            ln -sf "$lower.dso" "$LIBDIR/$upper.dso"
        fi
        return 0
    fi

    local base="${dll%.*}"
    local ext="${dll##*.}"

    local linkas
    if [ -n "$uid3" ] && [ "$uid3" != "00000000" ] && [ "$uid3" != "0" ]; then
        linkas="${base}{${ver}}[${uid3}].${ext}"
    else
        linkas="${base}{${ver}}.${ext}"
    fi

    rm -f "$LIBDIR/$lower.dso" "$LIBDIR/$upper.dso" "$LIBDIR/$name.dso"
    if [ -d "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib" ]; then
        rm -f "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib/$lower.dso" \
              "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib/$upper.dso" \
              "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib/$name.dso"
    fi

    local cmd=(elf2e32 --definput="$def" --dso="$LIBDIR/$lower.dso" --linkas="$linkas")
    if [ -n "$uid3" ] && [ "$uid3" != "00000000" ] && [ "$uid3" != "0" ]; then
        cmd+=(--uid3="0x$uid3")
    fi
    local maj=$(( 16#${ver:0:4} ))
    local min=$(( 16#${ver:4:4} ))
    cmd+=(--version="${maj}.${min}")

    "${cmd[@]}"

    if [ "$name" != "$lower" ]; then
        ln -sf "$lower.dso" "$LIBDIR/$name.dso"
    fi
    if [ "$upper" != "$lower" ]; then
        ln -sf "$lower.dso" "$LIBDIR/$upper.dso"
    fi
    rm -f "$LIBDIR/${lower}{${ver}}.dso"
    if [ -n "$uid3" ] && [ "$uid3" != "00000000" ] && [ "$uid3" != "0" ]; then
        rm -f "$LIBDIR/${lower}{${ver}}[${uid3}].dso"
    fi
    if [ -d "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib" ]; then
        rm -f "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib/${lower}{${ver}}.dso"
        if [ -n "$uid3" ] && [ "$uid3" != "00000000" ] && [ "$uid3" != "0" ]; then
            rm -f "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib/${lower}{${ver}}[${uid3}].dso"
        fi
    fi
}

# 1. Classic UI / Graphics / OS services needed by stemkit and Qt
generate_dso "/sf/mw/classicui/lafagnosticuifoundation/cone/eabi/CONEU.DEF" "cone" "cone.dll" "10003a41" "000a0000"
generate_dso "/sf/os/mmimaging/imaging/imagingfws/eabi/ImageConversionU.def" "ImageConversion" "ImageConversion.dll" "101f45ad" "000a0000"
generate_dso "/sf/os/ossrv/genericopenlibs/cstdlib/eabi/estlib3u.def" "estlib" "estlib.dll" "10003b0b" "000a0000"
generate_dso "/sf/app/messaging/email/pop3andsmtpmtm/servermtmutils/eabi/v2_imutU.DEF" "imut" "imut.dll" "10004837" "00000000"
generate_dso "/sf/os/ossrv/compressionlibs/ziplib/eabi/ezlib2u.def" "EZLib" "EZLib.dll" "10005706" "000a0000"
generate_dso "/sf/mw/svgt/svgtopt/VGRenderer/eabi/VGRendereru.def" "VGRenderer" "VGRenderer.dll" "0152d27e" "000a0000"
generate_dso "/sf/mw/classicui/commonuisupport/uikon/eabi/EIKCOREU.DEF" "eikcore" "eikcore.dll" "10004892" "000a0000"
generate_dso "/sf/mw/uiresources/fontsupport/fontprovider/EABI/FONTPROVIDERU.DEF" "FontProvider" "FontProvider.dll" "1020509c" "000a0000"
generate_dso "/sf/mw/uiresources/fontsupport/fontutils/FontUtils/EABI/FONTUTILSU.DEF" "FontUtils" "FontUtils.dll" "1020509d" "000a0000"
generate_dso "/sf/mw/classicui/uifw/EikStd/EABI/EIKCOCTLU.DEF" "eikcoctl" "eikcoctl.dll" "1000489e" "000a0000"
generate_dso "/sf/mw/classicui/uifw/eikctl/EABI/EIKCTLU.DEF" "eikctl" "eikctl.dll" "1000489c" "000a0000"
generate_dso "/sf/mw/classicui/lafagnosticuifoundation/uigraphicsutils/eabi/EGUL_DATACAGEDU.DEF" "egul" "egul.dll" "100048a2" "000a0000"
generate_dso "/sf/mw/classicui/uifw/EikStd/EABI/EIKDLGU.DEF" "eikdlg" "eikdlg.dll" "10004898" "000a0000"
generate_dso "/sf/os/textandloc/textrendering/texthandling/eabi/ETEXTU.DEF" "etext" "etext.dll" "10003a1c" "000a0000"
generate_dso "/sf/mw/classicui/lafagnosticuifoundation/bmpanimation/eabi/BmpAnimU.DEF" "BMPANIM" "BMPANIM.dll" "100048f2" "000a0000"
generate_dso "/sf/mw/inputmethods/fep/frontendprocessor/eabi/FEPBASU.DEF" "fepbase" "fepbase.dll" "10003b14" "000a0000"
generate_dso "/sf/os/textandloc/textrendering/textformatting/eabi/FORMU.DEF" "form" "form.dll" "10003b27" "000a0000"
generate_dso "/sf/os/ossrv/genericservices/s60compatibilityheaders/commonengine/eabi/CommonEngineCRu.DEF" "CommonEngine" "CommonEngine.dll" "100058fe" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AvKon/EABI/AknNotifyU.DEF" "AknNotify" "aknnotify.dll" "010f9a43" "000a0000"
generate_dso "/sf/mw/classicui/commonuisupport/uikon/eabi/EIKSRVCU.DEF" "eiksrvc" "eiksrvc.dll" "100053b1" "000a0000"
generate_dso "/sf/mw/classicui/commonuisupport/uikon/eabi/EIKSRVU.DEF" "eiksrv" "eiksrv.dll" "10003a4a" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AknGlobalUI/NotifierWrapper/EABI/AKNNOTIFIERWRAPPERU.DEF" "aknnotifierwrapper" "aknnotifierwrapper.dll" "101f882a" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AknGlobalUI/AknDynamicSoftNote/eabi/AknDynamicSoftNoteEventManageru.def" "AknDynamicSoftNoteEventManager" "akndynamicsoftnoteeventmanager.dll" "200159a8" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AknGlobalUI/AknCapServer/eabi/EComPluginNotifieru.def" "ecompluginnotifier" "ecompluginnotifier.dll" "00000000" "000a0000"
generate_dso "/sf/mw/classicui/uifw/EikStd/EABI/EIKSVUIU.DEF" "eiksrvui" "eiksrvui.dll" "100053d0" "000a0000"
generate_dso "/sf/mw/uiresources/skins/AknSkins/EABI/AKNSKINSU.DEF" "AknSkins" "AknSkins.dll" "10005a26" "000a0000"
generate_dso "/sf/os/textandloc/textrendering/numberformatting/eabi/NumberConversionU.DEF" "NumberConversion" "NumberConversion.dll" "101f7800" "000a0000"
generate_dso "/sf/mw/classicui/uiutils/Findutil/EABI/FINDUTILU.DEF" "findutil" "findutil.dll" "10005a19" "000a0000"
generate_dso "/sf/mw/uiresources/pictographs/AknPictograph/EABI/AknPictographU.DEF" "aknpictograph" "aknpictograph.dll" "10207364" "000a0000"
generate_dso "/sf/mw/uiresources/layouts/cdl/CdlEngine/EABI/CdlEngineU.DEF" "CdlEngine" "CdlEngine.dll" "101f8243" "000a0000"
generate_dso "/sf/mw/uiresources/uigraphics/AknIcon/EABI/AknIconU.DEF" "AknIcon" "AknIcon.dll" "1020735a" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AknGlobalUI/AknCapServer/eabi/AknCapServerClientU.def" "AknCapServerClient" "akncapserverclient.dll" "10207244" "000a0000"
generate_dso "/sf/mw/classicui/lafagnosticuifoundation/clockanim/eabi/CLOCKU.DEF" "Clock" "clock.dll" "10003a4c" "000a0000"
generate_dso "/sf/mw/classicui/applicationinterworkingfw/ServiceHandler/EABI/ServiceHandlerU.DEF" "servicehandler" "servicehandler.dll" "101f865a" "000a0000"
generate_dso "/sf/mw/uiresources/layouts/aknlayout2/EABI/AknLayout2U.DEF" "AknLayout2" "AknLayout2.dll" "10158c94" "000a0000"
generate_dso "/sf/mw/uiresources/layouts/aknlayout2/EABI/AknLayout2ScalableU.DEF" "AknLayout2Scalable" "AknLayout2Scalable.dll" "102040d7" "000a0000"
generate_dso "/sf/mw/inputmethods/textinput/ptienginev2/EABI/PtiEngineU.DEF" "PtiEngine" "PtiEngine.dll" "101f8610" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AvKon/AknListLoaderTfx/eabi/aknlistloadertfxu.def" "aknlistloadertfx" "aknlistloadertfx.dll" "00000000" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AvKon/AknTransitionUtils/eabi/akntransitionutilsu.def" "akntransitionutils" "akntransitionutils.dll" "00000000" "000a0000"
generate_dso "/sf/mw/classicui/lafagnosticuifoundation/graphicseffects/eabi/GfxTransEffectU.def" "gfxtrans" "gfxtrans.dll" "102822a4" "000a0000"
generate_dso "/sf/app/helps/symhelp/helpmodel/eabi/HLPLCHU.DEF" "hlplch" "hlplch.dll" "101f423b" "000a0000"
generate_dso "/sf/mw/hapticsservices/tactilefeedback/tactilefeedbackclient/eabi/touchfeedbacku.def" "touchfeedback" "touchfeedback.dll" "2000b491" "000a0000"
generate_dso "/sf/mw/hapticsservices/tacticonserver/client/eabi/tacticonu.def" "tacticon" "tacticon.dll" "2001fe4e" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AvKon/aknphysics/eabi/aknphysicsu.def" "aknphysics" "aknphysics.dll" "20021194" "000a0000"
generate_dso "/sf/os/devicesrv/resourcemgmt/hwresourcesmgr/light/eabi/HWRMLightClientU.DEF" "HWRMLightClient" "HWRMLightClient.dll" "10205029" "000a0000"
generate_dso "/sf/os/devicesrv/resourcemgmt/hwresourcesmgr/common/eabi/HWRMCommonU.DEF" "HWRMCommon" "HWRMCommon.dll" "10205027" "000a0000"
generate_dso "/sf/mw/phonesrv/phoneclientserver/aiwdialdata/eabi/aiwdialdatau.def" "aiwdialdata" "aiwdialdata.dll" "00000000" "000a0000"
generate_dso "/sf/mw/phonesrv/phoneclientserver/phoneclient/eabi/phoneclient_aiwu.def" "phoneclient" "phoneclient.dll" "1000084f" "000a0000"
generate_dso "/sf/os/commsfw/datacommsserver/esockserver/eabi/esockU.DEF" "esock" "esock.dll" "10003d3f" "00000000"
generate_dso "/sf/os/commsfw/serialserver/c32serialserver/eabi/c32U.def" "c32" "c32.dll" "10003d33" "00000000"
generate_dso "/sf/os/networkingsrv/esockapiextensions/internetsockets/eabi/insockU.DEF" "insock" "insock.dll" "10003d44" "000a0000"
generate_dso "/sf/mw/appsupport/tzservices/tzserver/eabi/TZCLIENTU.DEF" "tzclient" "tzclient.dll" "1020383d" "000a0000"
generate_dso "/sf/mw/securitysrv/securitydialogs/lockclient/eabi/lockclientu.def" "lockclient" "lockclient.dll" "2000b124" "000a0000"
generate_dso "/sf/os/graphics/openvg/openvginterface/eabi/libopenvg11u.def" "libopenvg_sw" "libopenvg_sw.dll" "10281ab9" "000a0000"
generate_dso "/sf/os/ossrv/stdcpp/eabi/libstdcppu_gcceu.def" "libstdcpp" "libstdcpp.dll" "20017610" "000a0000"
generate_dso "/sf/os/graphics/openvg/openvgrefimplementation/sfopenvg/eabi/sflibopenvgrefimplu.def" "sflibopenvgrefimpl" "sflibopenvgrefimpl.dll" "10281ca6" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AvKon/AknNotifyPlugin_dll/EABI/AknNotifyPluginU.DEF" "aknnotifyplugin" "aknnotifyplugin.dll" "010f9a40" "000a0000"
generate_dso "/sf/os/devicesrv/mediator/EABI/MediatorClientU.DEF" "mediatorclient" "mediatorclient.dll" "10207448" "000a0000"
generate_dso "/sf/mw/svgt/svgtopt/SVG/SVGEngine/eabi/SVGENGINE-OpenVGU.def" "svgengine" "svgengine.dll" "101f856e" "000a0000"
generate_dso "/sf/mw/securitysrv/securitydialogs/keylockpolicyapi/eabi/keylockpolicyapiu.def" "keylockpolicyapi" "keylockpolicyapi.dll" "2000b1aa" "000a0000"
generate_dso "/sf/mw/uiresources/skins/AknSkins/EABI/AKNSKINSRVU.DEF" "aknskinsrv" "aknskinsrv.dll" "10005a35" "000a0000"
generate_dso "/sf/mw/inputmethods/textinput/AknInputLanguage/EABI/AKNINPUTLANGUAGEU.DEF" "akninputlanguage" "akninputlanguage.dll" "10158c95" "000a0000"
generate_dso "/sf/mw/messagingmw/messagingfw/sendas/client/eabi/sendas2U.DEF" "sendas2" "sendas2.dll" "10204285" "00000000"
generate_dso "/sf/mw/classicui/commonuis/CommonUi/EABI/CommonUIU.DEF" "commonui" "commonui.dll" "100058fd" "00000000"
generate_dso "/sf/os/mmaudio/mmlibs/mmfw/MMPFiles/eabi/MediaClientAudio.def" "mediaclientaudio" "mediaclientaudio.dll" "10003992" "000a0000"
generate_dso "/sf/os/ossrv/genericopenlibs/cppstdlib/eabi/libstdcppv5u.def" "libstdcppv5" "libstdcppv5.dll" "20017610" "000a0000"
generate_dso "/sf/os/ossrv/genericopenlibs/cppstdlib/eabi/stdnewu.def" "stdnew" "stdnew.dll" "20022178" "000a0000"
generate_dso "/sf/os/security/cryptoservices/certificateandkeymgmt/eabi/certstoreu.def" "certstore" "certstore.dll" "00000000" "000a0000"
generate_dso "/sf/os/security/cryptomgmtlibs/cryptotokenfw/eabi/CTFRAMEWORK_V2U.def" "ctframework" "ctframework.dll" "00000000" "000a0000"
generate_dso "/sf/os/devicesrv/commonservices/PlatformEnv/disknotifyhandler/eabi/disknotifyhandleru.def" "disknotifyhandler" "disknotifyhandler.dll" "10283315" "000a0000"
generate_dso "/sf/os/devicesrv/commonservices/PlatformEnv/platformver/eabi/platformveru.def" "platformver" "platformver.dll" "2000b123" "000a0000"
generate_dso "/sf/os/devicesrv/resourcemgmt/hwresourcesmgr/extendedlight/eabi/HWRMExtendedLightClientU.DEF" "HWRMExtendedLightClient" "HWRMExtendedLightClient.dll" "10205076" "000a0000"
generate_dso "/sf/mw/hapticsservices/tactilefeedback/tactilefeedbackresolver/eabi/tactilefeedbackresolveru.def" "tactilefeedbackresolver" "tactilefeedbackresolver.dll" "2000b494" "000a0000"
generate_dso "/sf/os/security/contentmgmt/contentaccessfwfordrm/EABI/cafutils_v2U.DEF" "cafutils" "cafutils.dll" "00000000" "000a0000"
generate_dso "/sf/os/ossrv/genericopenlibs/cstdlib/eabi/redircli2.def" "redircli" "redircli.dll" "100053e3" "000a0000"
generate_dso "/sf/os/mmaudio/mmlibs/mmutilitylib/eabi/MMCommon.def" "mmcommon" "mmcommon.dll" "101f7d8f" "000a0000"
generate_dso "/sf/os/mmaudio/mmlibs/mmutilitylib/eabi/MMCommonUtils.def" "mmcommonutils" "mmcommonutils.dll" "102070c1" "000a0000"
generate_dso "/sf/os/mmimaging/imaging/imagingfws/BitmapTransform/eabi/BitmapTransformsU.def" "BitmapTransforms" "BitmapTransforms.dll" "101f45ec" "000a0000"
generate_dso "/sf/os/mmimaging/imaging/imagingfws/ImageTransform/eabi/ImageTransformU.def" "imagetransform" "imagetransform.dll" "101f7c27" "000a0000"
generate_dso "/sf/os/mmimaging/imagingextensions/imageadaptationextensions/iclextjpegapi/EABI/IclExtJpegApiU.DEF" "IclExtJpegApi" "IclExtJpegApi.dll" "10204bf0" "000a0000"
generate_dso "/sf/mw/classicui/uifw/AvKon/EABI/AVKONU.def" "avkon" "avkon.dll" "100056c6" "000a0000"
generate_dso "/sf/os/commsfw/commsconfig/commsdatabaseshim/commdbshim/eabi/COMMDBU.DEF" "commdb" "commdb.dll" "10004e1c" "00000000"
generate_dso "/sf/mw/appsupport/sysresmonitoring/oommonitor/eabi/oommonitorU.DEF" "oommonitor" "oommonitor.dll" "10282dbf" "000a0000"
generate_dso "/sf/os/xmlsrv/xml/cxmllibrary/group/eabi/CXMLPARSERU.DEF" "cxmlparser" "cXmlParser.dll" "00000000" "000a0000"

# 2. Mixed-case and uppercase aliases for existing libraries
link_alias() {
    local target="$1"
    local alias="$2"
    if [ "$target" = "$alias" ]; then
        return 0
    fi
    if [ -f "$LIBDIR/$target" ] && [ ! -L "$LIBDIR/$target" ]; then
        rm -f "$LIBDIR/$alias"
        ln -sf "$target" "$LIBDIR/$alias"
    elif [ -e "$LIBDIR/$target" ] && [ ! -e "$LIBDIR/$alias" ]; then
        rm -f "$LIBDIR/$alias"
        ln -sf "$target" "$LIBDIR/$alias"
    fi
}

link_alias "featmgr.dso" "FeatMgr.dso"
link_alias "featmgr.dso" "FEATMGR.dso"
link_alias "ecom.dso" "ECom.dso"
link_alias "ecom.dso" "ECOM.dso"
link_alias "apmime.dso" "Apmime.dso"
link_alias "apmime.dso" "APMIME.dso"
link_alias "euser.dso" "EUSER.dso"
link_alias "apgrfx.dso" "APGRFX.dso"
link_alias "uiklaf.dso" "Uiklaf.dso"
link_alias "uiklaf.dso" "UIKLAF.dso"
link_alias "aknnotify.dso" "AknNotify.dso"
link_alias "aknnotify.dso" "AKNNOTIFY.dso"
link_alias "eiksrv.dso" "EIKSRV.dso"
link_alias "akndynamicsoftnoteeventmanager.dso" "AknDynamicSoftNoteEventManager.dso"
link_alias "ecompluginnotifier.dso" "EComPluginNotifier.dso"
link_alias "aknnotifierwrapper.dso" "AknNotifierWrapper.dso"
link_alias "eiksrvui.dso" "EikSrvUi.dso"
link_alias "eiksrvui.dso" "EIKSRVUI.dso"
link_alias "eiksrvui.dso" "eiksvui.dso"
link_alias "eiksrvui.dso" "EIKSVUI.dso"
link_alias "aknnotifyplugin.dso" "AknNotifyPlugin.dso"
link_alias "mediatorclient.dso" "MediatorClient.dso"
link_alias "svgengine.dso" "SvgEngine.dso"
link_alias "svgengine.dso" "SVGEngine.dso"
link_alias "keylockpolicyapi.dso" "KeyLockPolicyApi.dso"
link_alias "keylockpolicyapi.dso" "KeylockPolicyApi.dso"
link_alias "aknskinsrv.dso" "AKNSKINSRV.dso"
link_alias "aknskinsrv.dso" "AknSkinSrv.dso"
link_alias "akninputlanguage.dso" "AKNINPUTLANGUAGE.dso"
link_alias "akninputlanguage.dso" "AknInputLanguage.dso"
link_alias "sendas2.dso" "SENDAS2.dso"
link_alias "sendas2.dso" "SendAs2.dso"
link_alias "commonui.dso" "CommonUI.dso"
link_alias "commonui.dso" "COMMONUI.dso"
link_alias "mediaclientaudio.dso" "MediaClientAudio.dso"
link_alias "mediaclientaudio.dso" "MEDIACLIENTAUDIO.dso"
link_alias "bitmaptransforms.dso" "BitmapTransforms.dso"
link_alias "bitmaptransforms.dso" "BITMAPTRANSFORMS.dso"
link_alias "iclextjpegapi.dso" "IclExtJpegApi.dso"
link_alias "iclextjpegapi.dso" "ICLEXTJPEGAPI.dso"
link_alias "imagetransform.dso" "ImageTransform.dso"
link_alias "imagetransform.dso" "IMAGETRANSFORM.dso"
link_alias "avkon.dso" "AvKon.dso"
link_alias "avkon.dso" "AVKON.dso"
link_alias "commdb.dso" "CommDb.dso"
link_alias "commdb.dso" "COMMDB.dso"
link_alias "oommonitor.dso" "OomMonitor.dso"
link_alias "oommonitor.dso" "OOMMONITOR.dso"
link_alias "cxmlparser.dso" "cXmlParser.dso"
link_alias "cxmlparser.dso" "CXMLPARSER.dso"

if [ -d "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib" ]; then
    cp -a "$LIBDIR"/* "${WORKSPACE_DIR:-/workspace}/.epoc32_release/armv5/lib/" 2>/dev/null || true
fi

echo "[+] Successfully generated and indexed import libraries in $LIBDIR"
