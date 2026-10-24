/*
 * Native Symbian C++ (Avkon/CONE) System Information dashboard for the
 * QEMU/Syborg full-system image.
 */
#include <e32debug.h>
#include <e32std.h>
#include <e32base.h>
#include <e32hal.h>
#include <hal.h>
#include <hal_data.h>
#include <sysutil.h>
#include <f32file.h>
#include <w32std.h>
#include <gdi.h>
#include <eikstart.h>
#include <aknapp.h>
#include <akndoc.h>
#include <aknappui.h>
#include <coecntrl.h>
#include <eikenv.h>
#include <eikbtgpc.h>
#include <eikspane.h>
#include <avkon.hrh>
#include <systeminfo.rsg>
#include "systeminfo.hrh"

const TUid KUidSystemInfo = { 0xE0005B02 };
const TInt KHeaderHeight = 44;
const TInt KRefreshIntervalUs = 2000000; // 2 seconds

struct TSysInfoSnapshot
    {
    // OS & Firmware
    TBuf<48> iOsPlatform;
    TBuf<48> iKernelVersion;
    TBuf<48> iRomVersion;
    TBuf<48> iSwBuild;
    TBuf<32> iStartupReason;
    TBuf<32> iUptime;

    // CPU & Hardware (HAL)
    TBuf<48> iCpuAbi;
    TBuf<48> iMachineId;
    TBuf<48> iModelId;
    TBuf<48> iTickInfo;
    TBuf<48> iCorePageInfo;

    // Memory & Storage
    TInt iRamTotalKb;
    TInt iRamFreeKb;
    TInt iRamUsedKb;
    TInt iRamPercent;
    TInt iRomTotalKb;
    TInt iDriveCTotalKb;
    TInt iDriveCFreeKb;
    TInt iDriveCUsedKb;
    TInt iDriveCPercent;
    TBuf<48> iDriveZInfo;

    // Display & Peripherals
    TBuf<48> iResolution;
    TBuf<48> iColorMode;
    TBuf<48> iDpiTwips;
    TBuf<48> iInputCaps;
    TBuf<48> iPowerStatus;
    };

class CSystemInfoControl : public CCoeControl
    {
public:
    static CSystemInfoControl* NewL(const TRect& aRect)
        {
        CSystemInfoControl* self = new (ELeave) CSystemInfoControl;
        CleanupStack::PushL(self);
        self->ConstructL(aRect);
        CleanupStack::Pop(self);
        return self;
        }

    ~CSystemInfoControl()
        {
        if (iPeriodic)
            {
            iPeriodic->Cancel();
            delete iPeriodic;
            }
        CWsScreenDevice* screenDevice = (iCoeEnv && iEikonEnv) ? iEikonEnv->ScreenDevice() : NULL;
        if (screenDevice)
            {
            if (iTitleFont && iTitleFont != iEikonEnv->TitleFont())
                screenDevice->ReleaseFont(iTitleFont);
            if (iSectionFont && iSectionFont != iEikonEnv->TitleFont())
                screenDevice->ReleaseFont(iSectionFont);
            if (iBodyFont && iBodyFont != iEikonEnv->NormalFont())
                screenDevice->ReleaseFont(iBodyFont);
            }
        CWsScreenDevice* screenDevice = (iCoeEnv && iEikonEnv) ? iEikonEnv->ScreenDevice() : NULL;
        if (screenDevice)
            {
            if (iTitleFont && iTitleFontAcquired)
                {
                screenDevice->ReleaseFont(iTitleFont);
                iTitleFont = NULL;
                }
            if (iSectionFont && iSectionFontAcquired)
                {
                screenDevice->ReleaseFont(iSectionFont);
                iSectionFont = NULL;
                }
            if (iBodyFont && iBodyFontAcquired)
                {
                screenDevice->ReleaseFont(iBodyFont);
                iBodyFont = NULL;
                }
            }
        iFs.Close();
        }

    void RefreshData(TBool aRedraw = ETrue)
        {
        CollectSnapshot();
        if (aRedraw && IsActivated())
            {
            DrawNow();
            }
        }

private:
    CSystemInfoControl()
        : iPeriodic(NULL), iTitleFont(NULL), iSectionFont(NULL), iBodyFont(NULL),
          iTitleFontAcquired(EFalse), iSectionFontAcquired(EFalse), iBodyFontAcquired(EFalse),
          iFsConnected(EFalse)
        {
        }

    static CFont* AcquireFont(CWsScreenDevice* aDevice, const TDesC& aName, TInt aPixelHeight,
                              TFontStrokeWeight aWeight, TBool& aAcquired)
        {
        aAcquired = EFalse;
        if (!aDevice)
            return NULL;
        CFont* font = NULL;
        TFontSpec spec(aName, aPixelHeight);
        spec.iFontStyle.SetBitmapType(EAntiAliasedGlyphBitmap);
        spec.iFontStyle.SetStrokeWeight(aWeight);
        TInt err = aDevice->GetNearestFontToDesignHeightInPixels(font, spec);
        if (err != KErrNone || !font)
            err = aDevice->GetNearestFontInPixels(font, spec);
        if (err != KErrNone || !font)
            {
            spec.iTypeface.SetName(_L("DejaVu Sans"));
            err = aDevice->GetNearestFontToDesignHeightInPixels(font, spec);
            if (err != KErrNone || !font)
                err = aDevice->GetNearestFontInPixels(font, spec);
            }
        if (err == KErrNone && font)
            {
            aAcquired = ETrue;
            }
        else
            {
            font = const_cast<CFont*>(AknLayoutUtils::FontFromId(EAknLogicalFontPrimaryFont));
            }
        return font;
        }

    void ConstructL(const TRect& aRect)
        {
        CreateWindowL();
        if (iFs.Connect() == KErrNone)
            iFsConnected = ETrue;

        CWsScreenDevice* screenDevice = iEikonEnv->ScreenDevice();
        iTitleFont = AcquireFont(screenDevice, _L("DejaVu Sans Condensed"), 18,
                                 EStrokeWeightBold, iTitleFontAcquired);
        iSectionFont = AcquireFont(screenDevice, _L("DejaVu Sans Condensed"), 14,
                                   EStrokeWeightBold, iSectionFontAcquired);
        iBodyFont = AcquireFont(screenDevice, _L("DejaVu Sans Condensed"), 13,
                                EStrokeWeightNormal, iBodyFontAcquired);

        CollectSnapshot();
        SetRect(aRect);
        ActivateL();
        SetFocus(ETrue);

        iPeriodic = CPeriodic::NewL(CActive::EPriorityLow);
        iPeriodic->Start(KRefreshIntervalUs, KRefreshIntervalUs, TCallBack(TimerCallback, this));

        RDebug::Print(_L("[SYSTEMINFO] READY ram=%d/%dKB rom=%dKB"),
                      iSnap.iRamUsedKb, iSnap.iRamTotalKb, iSnap.iRomTotalKb);
        }

    static TInt TimerCallback(TAny* aPtr)
        {
        CSystemInfoControl* self = static_cast<CSystemInfoControl*>(aPtr);
        self->RefreshData(ETrue);
        return KErrNone;
        }

    void CollectSnapshot()
        {
        // 1. OS & Firmware
        iSnap.iOsPlatform.Copy(_L("Symbian^3 / S60 5.2 (v9.5)"));

        TVersion kVer = User::Version();
        TVersionName kVerName = kVer.Name();
        iSnap.iKernelVersion.Format(_L("EKA2 %S"), &kVerName);

        TMachineInfoV1Buf machineBuf;
        if (UserHal::MachineInfo(machineBuf) == KErrNone)
            {
            TVersionName rVerName = machineBuf().iRomVersion.Name();
            iSnap.iRomVersion.Format(_L("v%S"), &rVerName);
            }
        else
            {
            iSnap.iRomVersion.Copy(_L("v0.01(0)"));
            }

        TBuf<KSysUtilVersionTextLength> swVer;
        if (SysUtil::GetSWVersion(swVer) == KErrNone && swVer.Length() > 0)
            {
            swVer.TrimAll();
            if (swVer.Length() > 26)
                {
                TPtrC left = swVer.Left(26);
                iSnap.iSwBuild.Format(_L("%S.."), &left);
                }
            else
                {
                iSnap.iSwBuild.Copy(swVer);
                }
            }
        else
            {
            iSnap.iSwBuild.Copy(_L("Syborg System ROM"));
            }

        TInt startupReason = 0;
        if (HAL::Get(HALData::ESystemStartupReason, startupReason) == KErrNone)
            {
            switch (startupReason)
                {
                case HALData::ESystemStartupReason_Cold:
                    iSnap.iStartupReason.Copy(_L("Cold Boot"));
                    break;
                case HALData::ESystemStartupReason_Warm:
                    iSnap.iStartupReason.Copy(_L("Warm Reset"));
                    break;
                case HALData::ESystemStartupReason_Fault:
                    iSnap.iStartupReason.Copy(_L("Fault Recovery"));
                    break;
                default:
                    iSnap.iStartupReason.Format(_L("Code %d"), startupReason);
                    break;
                }
            }
        else
            {
            iSnap.iStartupReason.Copy(_L("Cold Boot"));
            }

        TInt nanoTickUs = 10000;
        HAL::Get(HALData::ENanoTickPeriod, nanoTickUs);
        TUint32 ticksPerSec = (nanoTickUs > 0) ? static_cast<TUint32>(1000000 / nanoTickUs) : 100;
        if (ticksPerSec == 0)
            ticksPerSec = 100;
        TUint32 totalSecs = User::NTickCount() / ticksPerSec;
        TUint32 hrs = totalSecs / 3600;
        TUint32 mins = (totalSecs % 3600) / 60;
        TUint32 secs = totalSecs % 60;
        iSnap.iUptime.Format(_L("Uptime %02u:%02u:%02u"), hrs, mins, secs);

        // 2. CPU & Hardware (HAL)
        TInt cpu = 0, abi = 0, arch = 0;
        HAL::Get(HALData::ECPU, cpu);
        HAL::Get(HALData::ECPUABI, abi);
        HAL::Get(HALData::ECPUArch, arch);

        TPtrC cpuStr = (cpu == HALData::ECPU_ARM) ? _L("ARM") :
                       (cpu == HALData::ECPU_X86) ? _L("x86") : _L("MCORE");
        TPtrC abiStr = (abi == HALData::ECPUABI_ARM5T) ? _L("ARMv5T EABI") :
                       (abi == HALData::ECPUABI_THUMB) ? _L("Thumb") :
                       (abi == HALData::ECPUABI_ARM4) ? _L("ARM4") : _L("EABI");
        iSnap.iCpuAbi.Format(_L("%S (%S, Arch 0x%x)"), &cpuStr, &abiStr, arch);

        TInt machineUid = 0, hwRev = 1, modelId = 0;
        HAL::Get(HALData::EMachineUid, machineUid);
        HAL::Get(HALData::EManufacturerHardwareRev, hwRev);
        HAL::Get(HALData::EModel, modelId);
        iSnap.iMachineId.Format(_L("Syborg 0x%08x (Rev %d)"), static_cast<TUint>(machineUid), hwRev);
        iSnap.iModelId.Format(_L("0x%08x (QEMU Virt)"), static_cast<TUint>(modelId));

        TInt fastFreq = 0, sysTickUs = 15625;
        HAL::Get(HALData::EFastCounterFrequency, fastFreq);
        HAL::Get(HALData::ESystemTickPeriod, sysTickUs);
        iSnap.iTickInfo.Format(_L("NTick %dus | Fast %d kHz"), nanoTickUs, fastFreq / 1000);

        TInt pageSize = 4096, numCpus = 1;
        HAL::Get(HALData::EMemoryPageSize, pageSize);
        if (HAL::Get(HALData::ENumCpus, numCpus) != KErrNone || numCpus < 1)
            numCpus = 1;
        iSnap.iCorePageInfo.Format(_L("%d Core(s) | %d B Page"), numCpus, pageSize);

        // 3. Memory & Storage
        TInt ramTotalBytes = 0, ramFreeBytes = 0, romTotalBytes = 0;
        HAL::Get(HALData::EMemoryRAM, ramTotalBytes);
        HAL::Get(HALData::EMemoryRAMFree, ramFreeBytes);
        HAL::Get(HALData::EMemoryROM, romTotalBytes);

        iSnap.iRamTotalKb = Max(1, (ramTotalBytes >> 10));
        iSnap.iRamFreeKb = Max(0, (ramFreeBytes >> 10));
        iSnap.iRamUsedKb = Max(0, iSnap.iRamTotalKb - iSnap.iRamFreeKb);
        iSnap.iRamPercent = Min(100, Max(0, (iSnap.iRamUsedKb * 100) / iSnap.iRamTotalKb));
        iSnap.iRomTotalKb = Max(0, (romTotalBytes >> 10));

        iSnap.iDriveCTotalKb = 0;
        iSnap.iDriveCFreeKb = 0;
        iSnap.iDriveCUsedKb = 0;
        iSnap.iDriveCPercent = 0;
        if (iFsConnected)
            {
            TVolumeInfo volC;
            if (iFs.Volume(volC, EDriveC) == KErrNone && volC.iSize > 0)
                {
                iSnap.iDriveCTotalKb = Max(1, static_cast<TInt>(volC.iSize >> 10));
                iSnap.iDriveCFreeKb = Max(0, static_cast<TInt>(volC.iFree >> 10));
                iSnap.iDriveCUsedKb = Max(0, iSnap.iDriveCTotalKb - iSnap.iDriveCFreeKb);
                iSnap.iDriveCPercent = Min(100, Max(0, (iSnap.iDriveCUsedKb * 100) / iSnap.iDriveCTotalKb));
                }
            }
        iSnap.iDriveZInfo.Format(_L("Z: ROM FS (%d.%d MB)"),
                                 iSnap.iRomTotalKb / 1024,
                                 ((iSnap.iRomTotalKb % 1024) * 10) / 1024);

        // 4. Display & Peripherals
        CWsScreenDevice* screen = iEikonEnv->ScreenDevice();
        TSize px = screen->SizeInPixels();
        TSize twips = screen->SizeInTwips();
        iSnap.iResolution.Format(_L("%d x %d px (VGA Landscape)"), px.iWidth, px.iHeight);

        TDisplayMode mode = screen->DisplayMode();
        TPtrC modeStr = (mode == EColor16MAP) ? _L("EColor16MAP (32-bit ARGB)") :
                        (mode == EColor16MA)  ? _L("EColor16MA (32-bit ARGB)") :
                        (mode == EColor16MU)  ? _L("EColor16MU (24-bit RGB)") :
                        (mode == EColor64K)   ? _L("EColor64K (16-bit 565)") : _L("Color");
        iSnap.iColorMode.Copy(modeStr);

        TInt dpiX = (twips.iWidth > 0) ? (px.iWidth * 1440 + twips.iWidth / 2) / twips.iWidth : 96;
        TInt dpiY = (twips.iHeight > 0) ? (px.iHeight * 1440 + twips.iHeight / 2) / twips.iHeight : 96;
        iSnap.iDpiTwips.Format(_L("%d x %d DPI (%dx%d twips)"), dpiX, dpiY, twips.iWidth, twips.iHeight);

        TInt hasMouse = 1, mouseButtons = 2;
        HAL::Get(HALData::EMouse, hasMouse);
        HAL::Get(HALData::EMouseButtons, mouseButtons);
        iSnap.iInputCaps.Format(_L("Touch/Pointer (%d btn) + Keys"), mouseButtons);

        TInt powerGood = 1, powerExt = 1;
        HAL::Get(HALData::EPowerGood, powerGood);
        HAL::Get(HALData::EPowerExternal, powerExt);
        TPtrC pwrSrc = powerExt ? _L("External AC") : _L("Battery");
        TPtrC pwrState = powerGood ? _L("Power Good") : _L("Power Low");
        iSnap.iPowerStatus.Format(_L("%S | %S"), &pwrSrc, &pwrState);
        }

    void DrawCardHeader(CWindowGc& aGc, const TRect& aCard, const TDesC& aTitle, const TRgb& aAccent) const
        {
        // Card body
        aGc.SetBrushStyle(CGraphicsContext::ESolidBrush);
        aGc.SetBrushColor(TRgb(26, 36, 52));
        aGc.SetPenColor(TRgb(58, 78, 108));
        aGc.DrawRoundRect(aCard, TSize(8, 8));

        // Top header band inside card
        TRect headerBand(aCard.iTl.iX + 2, aCard.iTl.iY + 2, aCard.iBr.iX - 2, aCard.iTl.iY + 28);
        aGc.SetBrushColor(TRgb(34, 48, 70));
        aGc.SetPenStyle(CGraphicsContext::ENullPen);
        aGc.DrawRect(headerBand);

        // Left glowing pill indicator
        TRect pill(aCard.iTl.iX + 10, aCard.iTl.iY + 7, aCard.iTl.iX + 16, aCard.iTl.iY + 23);
        aGc.SetBrushColor(aAccent);
        aGc.DrawRect(pill);
        aGc.SetPenStyle(CGraphicsContext::ESolidPen);

        // Title text
        aGc.SetBrushStyle(CGraphicsContext::ENullBrush);
        aGc.UseFont(iSectionFont);
        aGc.SetPenColor(TRgb(235, 245, 255));
        aGc.DrawText(aTitle, TPoint(aCard.iTl.iX + 24, aCard.iTl.iY + 20));
        aGc.DiscardFont();
        }

    void DrawKeyValueRow(CWindowGc& aGc, const TRect& aCard, TInt aRowIdx,
                         const TDesC& aLabel, const TDesC& aValue) const
        {
        const TInt y = aCard.iTl.iY + 48 + aRowIdx * 28;
        aGc.SetBrushStyle(CGraphicsContext::ENullBrush);
        aGc.UseFont(iBodyFont);
        aGc.SetPenColor(TRgb(148, 172, 204));
        aGc.DrawText(aLabel, TPoint(aCard.iTl.iX + 12, y));

        aGc.SetPenColor(TRgb(240, 247, 255));
        TRect valRect(aCard.iTl.iX + 96, y - 14, aCard.iBr.iX - 12, y + 6);
        aGc.DrawText(aValue, valRect, 14, CGraphicsContext::ERight, 0);
        aGc.DiscardFont();
        }

    void DrawProgressBar(CWindowGc& aGc, const TRect& aBarRect, TInt aPercent, const TRgb& aFillColor) const
        {
        aGc.SetBrushStyle(CGraphicsContext::ESolidBrush);
        aGc.SetBrushColor(TRgb(15, 22, 34));
        aGc.SetPenColor(TRgb(68, 90, 120));
        aGc.DrawRect(aBarRect);

        TInt innerW = Max(0, aBarRect.Width() - 4);
        TInt fillW = (innerW * Min(100, Max(0, aPercent))) / 100;
        if (fillW < 6 && aPercent >= 0)
            fillW = 6; // Keep a visible minimum indicator sliver
        if (fillW > 0)
            {
            TRect fillRect(aBarRect.iTl.iX + 2, aBarRect.iTl.iY + 2,
                           aBarRect.iTl.iX + 2 + fillW, aBarRect.iBr.iY - 2);
            aGc.SetPenStyle(CGraphicsContext::ENullPen);
            aGc.SetBrushColor(aFillColor);
            aGc.DrawRect(fillRect);
            aGc.SetPenStyle(CGraphicsContext::ESolidPen);
            }
        }

private: // CCoeControl
    void Draw(const TRect& aRect) const
        {
        CWindowGc& gc = SystemGc();
        const TRect bounds = Rect();

        // Main dark background (distinct from syborgshell's 24,31,44)
        gc.SetBrushStyle(CGraphicsContext::ESolidBrush);
        gc.SetBrushColor(TRgb(14, 20, 30));
        gc.Clear(aRect);

        // Top Header Banner
        TRect headerRect(bounds.iTl.iX, bounds.iTl.iY, bounds.iBr.iX, bounds.iTl.iY + KHeaderHeight);
        gc.SetBrushColor(TRgb(18, 28, 44));
        gc.SetPenStyle(CGraphicsContext::ENullPen);
        gc.DrawRect(headerRect);

        // Cyan bottom accent line on header (3px tall for clear visual separation)
        TRect accentLine(bounds.iTl.iX, bounds.iTl.iY + KHeaderHeight - 3,
                         bounds.iBr.iX, bounds.iTl.iY + KHeaderHeight);
        gc.SetBrushColor(TRgb(0, 210, 255));
        gc.DrawRect(accentLine);
        gc.SetPenStyle(CGraphicsContext::ESolidPen);

        gc.SetBrushStyle(CGraphicsContext::ENullBrush);
        gc.UseFont(iTitleFont);
        gc.SetPenColor(TRgb(245, 250, 255));
        gc.DrawText(_L("System Information"), TPoint(16, 29));
        gc.DiscardFont();

        // Right-aligned live uptime badge Pill in header
        TRect uptimePill(bounds.iBr.iX - 156, 8, bounds.iBr.iX - 14, 34);
        gc.SetBrushStyle(CGraphicsContext::ESolidBrush);
        gc.SetBrushColor(TRgb(26, 43, 68));
        gc.SetPenColor(TRgb(0, 210, 255));
        gc.DrawRoundRect(uptimePill, TSize(6, 6));

        gc.SetBrushStyle(CGraphicsContext::ENullBrush);
        gc.UseFont(iBodyFont);
        gc.SetPenColor(TRgb(110, 228, 255));
        gc.DrawText(iSnap.iUptime, uptimePill, 17, CGraphicsContext::ECenter, 0);
        gc.DiscardFont();

        // 2x2 Card Grid geometry
        const TInt marginX = 10;
        const TInt gapX = 10;
        const TInt topY = KHeaderHeight + 8;
        const TInt gapY = 8;
        const TInt cardW = (bounds.Width() - 2 * marginX - gapX) / 2;
        const TInt cardH = (bounds.Height() - topY - gapY - 8) / 2;

        TRect cardOs(TPoint(marginX, topY), TSize(cardW, cardH));
        TRect cardHw(TPoint(marginX + cardW + gapX, topY), TSize(cardW, cardH));
        TRect cardMem(TPoint(marginX, topY + cardH + gapY), TSize(cardW, cardH));
        TRect cardDisp(TPoint(marginX + cardW + gapX, topY + cardH + gapY), TSize(cardW, cardH));

        // Card 1: Operating System & Firmware (5 rows)
        DrawCardHeader(gc, cardOs, _L("OS & Firmware"), TRgb(0, 210, 255));
        DrawKeyValueRow(gc, cardOs, 0, _L("Platform"), iSnap.iOsPlatform);
        DrawKeyValueRow(gc, cardOs, 1, _L("Kernel"), iSnap.iKernelVersion);
        DrawKeyValueRow(gc, cardOs, 2, _L("ROM Ver"), iSnap.iRomVersion);
        DrawKeyValueRow(gc, cardOs, 3, _L("Boot Mode"), iSnap.iStartupReason);
        DrawKeyValueRow(gc, cardOs, 4, _L("SW Build"), iSnap.iSwBuild);

        // Card 2: CPU & Hardware (HAL) (5 rows)
        DrawCardHeader(gc, cardHw, _L("CPU & Hardware (HAL)"), TRgb(76, 217, 100));
        DrawKeyValueRow(gc, cardHw, 0, _L("Processor"), iSnap.iCpuAbi);
        DrawKeyValueRow(gc, cardHw, 1, _L("Machine"), iSnap.iMachineId);
        DrawKeyValueRow(gc, cardHw, 2, _L("Model ID"), iSnap.iModelId);
        DrawKeyValueRow(gc, cardHw, 3, _L("Timers"), iSnap.iTickInfo);
        DrawKeyValueRow(gc, cardHw, 4, _L("Topology"), iSnap.iCorePageInfo);

        // Card 3: Memory & Storage (with live usage bars)
        DrawCardHeader(gc, cardMem, _L("Memory & Storage"), TRgb(0, 210, 255));
        TBuf<64> ramSummary;
        ramSummary.Format(_L("%d.%d / %d.%d MB (%d%%)"),
                          iSnap.iRamUsedKb / 1024, ((iSnap.iRamUsedKb % 1024) * 10) / 1024,
                          iSnap.iRamTotalKb / 1024, ((iSnap.iRamTotalKb % 1024) * 10) / 1024,
                          iSnap.iRamPercent);
        DrawKeyValueRow(gc, cardMem, 0, _L("RAM Used"), ramSummary);

        TRect ramBar(cardMem.iTl.iX + 12, cardMem.iTl.iY + 56,
                     cardMem.iBr.iX - 12, cardMem.iTl.iY + 69);
        DrawProgressBar(gc, ramBar, iSnap.iRamPercent, TRgb(0, 210, 255));

        TBuf<64> driveCSummary;
        if (iSnap.iDriveCTotalKb >= 1024)
            {
            driveCSummary.Format(_L("%d KB / %d.%d MB (%d%%)"),
                                 iSnap.iDriveCUsedKb,
                                 iSnap.iDriveCTotalKb / 1024,
                                 ((iSnap.iDriveCTotalKb % 1024) * 10) / 1024,
                                 iSnap.iDriveCPercent);
            }
        else
            {
            driveCSummary.Format(_L("%d / %d KB (%d%%)"),
                                 iSnap.iDriveCUsedKb, iSnap.iDriveCTotalKb, iSnap.iDriveCPercent);
            }
        DrawKeyValueRow(gc, cardMem, 2, _L("Drive C:"), driveCSummary);

        TRect driveCBar(cardMem.iTl.iX + 12, cardMem.iTl.iY + 112,
                        cardMem.iBr.iX - 12, cardMem.iTl.iY + 125);
        DrawProgressBar(gc, driveCBar, iSnap.iDriveCPercent, TRgb(76, 217, 100));

        DrawKeyValueRow(gc, cardMem, 4, _L("ROM Image"), iSnap.iDriveZInfo);

        // Card 4: Display & Peripherals (5 rows)
        DrawCardHeader(gc, cardDisp, _L("Display & Peripherals"), TRgb(255, 180, 0));
        DrawKeyValueRow(gc, cardDisp, 0, _L("Display"), iSnap.iResolution);
        DrawKeyValueRow(gc, cardDisp, 1, _L("Surface"), iSnap.iColorMode);
        DrawKeyValueRow(gc, cardDisp, 2, _L("Density"), iSnap.iDpiTwips);
        DrawKeyValueRow(gc, cardDisp, 3, _L("Input"), iSnap.iInputCaps);
        DrawKeyValueRow(gc, cardDisp, 4, _L("Power"), iSnap.iPowerStatus);
        }

    TKeyResponse OfferKeyEventL(const TKeyEvent& aKeyEvent, TEventCode aType)
        {
        if (aType != EEventKey)
            return EKeyWasNotConsumed;
        if (aKeyEvent.iCode == EKeyEnter || aKeyEvent.iCode == EKeyDevice3 ||
            aKeyEvent.iCode == 'r' || aKeyEvent.iCode == 'R')
            {
            RefreshData(ETrue);
            return EKeyWasConsumed;
            }
        return EKeyWasNotConsumed;
        }

    void HandlePointerEventL(const TPointerEvent& aPointerEvent)
        {
        if (aPointerEvent.iType == TPointerEvent::EButton1Up)
            {
            RefreshData(ETrue);
            }
        }

private:
    RFs iFs;
    CPeriodic* iPeriodic;
    CFont* iTitleFont;
    CFont* iSectionFont;
    CFont* iBodyFont;
    TBool iTitleFontAcquired;
    TBool iSectionFontAcquired;
    TBool iBodyFontAcquired;
    TBool iFsConnected;
    TSysInfoSnapshot iSnap;
    };

class CSystemInfoAppUi : public CAknAppUi
    {
public:
    CSystemInfoAppUi() : iControl(NULL) { }

    void ConstructL()
        {
        BaseConstructL(CAknAppUi::EAknEnableSkin);
        if (StatusPane())
            StatusPane()->MakeVisible(EFalse);
        const TRect appRect = ApplicationRect();
        const TRect clientRect = ClientRect();
        const TRect controlRect(TPoint(0, 0), TSize(appRect.Width(), clientRect.iBr.iY));
        iControl = CSystemInfoControl::NewL(controlRect);
        AddToStackL(iControl);
        }

    ~CSystemInfoAppUi()
        {
        if (iControl)
            {
            RemoveFromStack(iControl);
            delete iControl;
            iControl = NULL;
            }
        }

    void HandleCommandL(TInt aCommand)
        {
        switch (aCommand)
            {
            case ESystemInfoCmdRefresh:
                if (iControl)
                    iControl->RefreshData(ETrue);
                break;
            case EAknSoftkeyExit:
            case EEikCmdExit:
                Exit();
                break;
            default:
                break;
            }
        }

    void HandleResourceChangeL(TInt aType)
        {
        CAknAppUi::HandleResourceChangeL(aType);
        if (iControl)
            {
            const TRect appRect = ApplicationRect();
            const TRect clientRect = ClientRect();
            iControl->SetRect(TRect(TPoint(0, 0), TSize(appRect.Width(), clientRect.iBr.iY)));
            }
        }

private:
    CSystemInfoControl* iControl;
    };

class CSystemInfoDocument : public CAknDocument
    {
public:
    explicit CSystemInfoDocument(CEikApplication& aApp) : CAknDocument(aApp) { }
    CEikAppUi* CreateAppUiL() { return new (ELeave) CSystemInfoAppUi; }
    };

class CSystemInfoApplication : public CAknApplication
    {
private:
    TUid AppDllUid() const { return KUidSystemInfo; }
    CApaDocument* CreateDocumentL() { return new (ELeave) CSystemInfoDocument(*this); }
    };

LOCAL_C CApaApplication* NewApplication()
    {
    return new CSystemInfoApplication;
    }

GLDEF_C TInt E32Main()
    {
    return EikStart::RunApplication(NewApplication);
    }
