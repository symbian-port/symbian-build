/*
 * Small AppArc-backed launcher for the QEMU/Syborg full-system image.
 * It deliberately uses only stable Avkon and AppArc APIs so the launcher does
 * not pull the phone homescreen, content storage, or telephony stacks into ROM.
 */
#include <e32debug.h>
#include <eikstart.h>
#include <aknapp.h>
#include <akndoc.h>
#include <aknappui.h>
#include <coecntrl.h>
#include <eikenv.h>
#include <apgcli.h>
#include <apacmdln.h>
#include <apgicnfl.h>
#include <eikbtgpc.h>
#include <eikspane.h>
#include <e32property.h>
#include <startupdomainpskeys.h>

const TUid KUidSyborgShell = { 0xE0005B01 };
const TInt KGridColumns = 4;
const TInt KHeaderHeight = 54;
const TInt KTileHeight = 142;
const TInt KIconSize = 64;

class CSyborgAppItem : public CBase
    {
public:
    static CSyborgAppItem* NewL(const TApaAppInfo& aInfo, RApaLsSession& aApa)
        {
        CSyborgAppItem* self = new (ELeave) CSyborgAppItem(aInfo);
        CleanupStack::PushL(self);
        // NewL(const CApaMaskedBitmap*) copies its argument; NewLC is the
        // only empty constructor. self owns the icon from here on.
        self->iIcon = CApaMaskedBitmap::NewLC();
        CleanupStack::Pop(self->iIcon);
        if (aApa.GetAppIcon(aInfo.iUid, TSize(KIconSize, KIconSize), *self->iIcon) != KErrNone)
            {
            delete self->iIcon;
            self->iIcon = NULL;
            }
        CleanupStack::Pop(self);
        return self;
        }

    ~CSyborgAppItem()
        {
        delete iIcon;
        }

public:
    TApaAppInfo iInfo;
    CApaMaskedBitmap* iIcon;

private:
    explicit CSyborgAppItem(const TApaAppInfo& aInfo) : iInfo(aInfo), iIcon(NULL) { }
    };

class CSyborgShellControl : public CCoeControl
    {
public:
    static CSyborgShellControl* NewL(const TRect& aRect)
        {
        CSyborgShellControl* self = new (ELeave) CSyborgShellControl;
        CleanupStack::PushL(self);
        self->ConstructL(aRect);
        CleanupStack::Pop(self);
        return self;
        }

    ~CSyborgShellControl()
        {
        iApps.ResetAndDestroy();
        iApps.Close();
        iApa.Close();
        }

    void RefreshL()
        {
        iApps.ResetAndDestroy();
        TInt err = iApa.GetAllApps();
        RDebug::Print(_L("[SYBORGSHELL] GetAllApps err=%d"), err);
        User::LeaveIfError(err);

        TApaAppInfo info;
        while (iApa.GetNextApp(info) == KErrNone)
            {
            if (info.iUid == KUidSyborgShell || info.iCaption.Length() == 0)
                continue;

            TApaAppCapabilityBuf capability;
            if (iApa.GetAppCapability(capability, info.iUid) != KErrNone ||
                capability().iAppIsHidden || capability().iLaunchInBackground ||
                capability().iEmbeddability == TApaAppCapability::EEmbeddableOnly ||
                capability().iEmbeddability == TApaAppCapability::EEmbeddableUiNotStandAlone)
                continue;

            CSyborgAppItem* item = CSyborgAppItem::NewL(info, iApa);
            CleanupStack::PushL(item);
            TInt position = 0;
            while (position < iApps.Count() &&
                   iApps[position]->iInfo.iCaption.CompareF(info.iCaption) <= 0)
                ++position;
            User::LeaveIfError(iApps.Insert(item, position));
            CleanupStack::Pop(item);
            }

        if (iSelected >= iApps.Count())
            iSelected = Max(0, iApps.Count() - 1);

        // Reaching the critical application is the serial-testable barrier for
        // all preceding synchronous SSM commands.
        RDebug::Print(_L("[SYBORGBOOT] SSM READY"));
        RDebug::Print(_L("[SYBORGBOOT] FBSERV READY"));
        RDebug::Print(_L("[SYBORGBOOT] WSERV READY"));
        RDebug::Print(_L("[SYBORGBOOT] APPARC READY"));
        RDebug::Print(_L("[SYBORGBOOT] AKNCAPSERVER READY"));
        RDebug::Print(_L("[SYBORGSHELL] READY apps=%d"), iApps.Count());
        for (TInt i = 0; i < iApps.Count(); ++i)
            RDebug::Print(_L("[SYBORGSHELL] APP index=%d uid=0x%08x caption=%S"),
                          i, iApps[i]->iInfo.iUid.iUid, &iApps[i]->iInfo.iCaption);
        DrawNow();
        }

private:
    CSyborgShellControl() : iSelected(0), iFirstRow(0) { }

    void ConstructL(const TRect& aRect)
        {
        RDebug::Print(_L("[SYBORGSHELL] Control ConstructL entered"));
        CreateWindowL();
        RDebug::Print(_L("[SYBORGSHELL] CreateWindowL done"));
        TInt err = iApa.Connect();
        RDebug::Print(_L("[SYBORGSHELL] iApa.Connect err=%d"), err);
        User::LeaveIfError(err);
        SetRect(aRect);
        ActivateL();
        SetFocus(ETrue);
        RDebug::Print(_L("[SYBORGSHELL] Calling RefreshL"));
        RefreshL();
        RDebug::Print(_L("[SYBORGSHELL] RefreshL done"));
        }

    TInt VisibleRows() const
        {
        return Max(1, (Rect().Height() - KHeaderHeight) / KTileHeight);
        }

    void KeepSelectionVisible()
        {
        const TInt row = iSelected / KGridColumns;
        if (row < iFirstRow)
            iFirstRow = row;
        else if (row >= iFirstRow + VisibleRows())
            iFirstRow = row - VisibleRows() + 1;
        }

    // The grid cell of a visible tile, margins included.
    TRect CellRect(TInt aIndex) const
        {
        const TInt tileWidth = Rect().Width() / KGridColumns;
        const TInt local = aIndex - iFirstRow * KGridColumns;
        return TRect(TPoint((local % KGridColumns) * tileWidth,
                            KHeaderHeight + (local / KGridColumns) * KTileHeight),
                     TSize(tileWidth, KTileHeight));
        }

    // Redraw only the tiles whose highlight changed. A full redraw makes the
    // window server and the display copy the whole screen for every key.
    void SelectionChanged(TInt aPrevious, TInt aFirstRow)
        {
        if (iFirstRow != aFirstRow)
            {
            DrawNow();
            }
        else if (aPrevious != iSelected)
            {
            DrawNow(CellRect(aPrevious));
            DrawNow(CellRect(iSelected));
            }
        }

    void MoveSelection(TInt aDelta)
        {
        if (!iApps.Count())
            return;
        const TInt previous = iSelected;
        const TInt firstRow = iFirstRow;
        iSelected = Max(0, Min(iApps.Count() - 1, iSelected + aDelta));
        KeepSelectionVisible();
        SelectionChanged(previous, firstRow);
        }

    void LaunchSelectedL()
        {
        if (iSelected < 0 || iSelected >= iApps.Count())
            return;

        const TApaAppInfo& info = iApps[iSelected]->iInfo;
        CApaCommandLine* command = CApaCommandLine::NewLC();
        command->SetExecutableNameL(info.iFullName);
        command->SetCommandL(EApaCommandRun);
        const TInt error = iApa.StartApp(*command);
        CleanupStack::PopAndDestroy(command);
        RDebug::Print(_L("[SYBORGSHELL] LAUNCH index=%d uid=0x%08x caption=%S error=%d"),
                      iSelected, info.iUid.iUid, &info.iCaption, error);
        User::LeaveIfError(error);
        }

private: // CCoeControl
    void Draw(const TRect& aRect) const
        {
        CWindowGc& gc = SystemGc();
        const TRect bounds = Rect();
        gc.SetBrushStyle(CGraphicsContext::ESolidBrush);
        gc.SetBrushColor(TRgb(24, 31, 44));
        gc.Clear(aRect);

        if (aRect.iTl.iY < KHeaderHeight)
            {
            gc.SetPenColor(TRgb(240, 244, 250));
            gc.UseFont(iEikonEnv->TitleFont());
            gc.DrawText(_L("Syborg Applications"), TPoint(22, 38));
            gc.DiscardFont();
            }

        const TInt tileWidth = bounds.Width() / KGridColumns;
        const TInt first = iFirstRow * KGridColumns;
        const TInt last = Min(iApps.Count(), first + VisibleRows() * KGridColumns);
        gc.UseFont(iEikonEnv->NormalFont());
        for (TInt index = first; index < last; ++index)
            {
            if (!CellRect(index).Intersects(aRect))
                continue;
            const TInt local = index - first;
            const TInt column = local % KGridColumns;
            const TInt row = local / KGridColumns;
            TRect tile(TPoint(column * tileWidth + 7, KHeaderHeight + row * KTileHeight + 5),
                       TSize(tileWidth - 14, KTileHeight - 10));

            gc.SetPenColor(index == iSelected ? TRgb(92, 188, 255) : TRgb(66, 76, 92));
            gc.SetBrushColor(index == iSelected ? TRgb(45, 79, 112) : TRgb(35, 43, 57));
            gc.DrawRoundRect(tile, TSize(10, 10));

            CSyborgAppItem* item = iApps[index];
            const TPoint iconPoint(tile.iTl.iX + (tile.Width() - KIconSize) / 2, tile.iTl.iY + 12);
            if (item->iIcon && item->iIcon->Handle())
                {
                if (item->iIcon->Mask() && item->iIcon->Mask()->Handle())
                    gc.BitBltMasked(iconPoint, item->iIcon, TRect(TPoint(0, 0), item->iIcon->SizeInPixels()),
                                    item->iIcon->Mask(), ETrue);
                else
                    gc.BitBlt(iconPoint, item->iIcon);
                }
            else
                {
                TRect fallback(iconPoint, TSize(KIconSize, KIconSize));
                gc.SetBrushColor(TRgb(76, 139, 194));
                gc.SetPenColor(TRgb(167, 217, 255));
                gc.DrawRoundRect(fallback, TSize(14, 14));
                }

            gc.SetPenColor(TRgb(245, 247, 250));
            TRect caption(tile.iTl.iX + 5, tile.iTl.iY + 84, tile.iBr.iX - 5, tile.iBr.iY - 5);
            gc.DrawText(item->iInfo.iCaption, caption,
                        (caption.Height() + iEikonEnv->NormalFont()->AscentInPixels()) / 2,
                        CGraphicsContext::ECenter, 0);
            }
        gc.DiscardFont();
        }

    TKeyResponse OfferKeyEventL(const TKeyEvent& aKeyEvent, TEventCode aType)
        {
        if (aType != EEventKey)
            return EKeyWasNotConsumed;
        switch (aKeyEvent.iCode)
            {
            case EKeyLeftArrow:  MoveSelection(-1); return EKeyWasConsumed;
            case EKeyRightArrow: MoveSelection(1); return EKeyWasConsumed;
            case EKeyUpArrow:    MoveSelection(-KGridColumns); return EKeyWasConsumed;
            case EKeyDownArrow:  MoveSelection(KGridColumns); return EKeyWasConsumed;
            case EKeyEnter:
            case EKeyDevice3:
                LaunchSelectedL();
                return EKeyWasConsumed;
            default:
                return EKeyWasNotConsumed;
            }
        }

    void HandlePointerEventL(const TPointerEvent& aPointerEvent)
        {
        if (aPointerEvent.iType == TPointerEvent::EButton1Up)
            {
            if (aPointerEvent.iPosition.iY < KHeaderHeight)
                return;
            const TInt tileWidth = Rect().Width() / KGridColumns;
            const TInt row = (aPointerEvent.iPosition.iY - KHeaderHeight) / KTileHeight;
            const TInt column = aPointerEvent.iPosition.iX / tileWidth;
            const TInt index = (iFirstRow + row) * KGridColumns + column;
            if (row >= 0 && column >= 0 && column < KGridColumns && index < iApps.Count())
                {
                const TInt previous = iSelected;
                iSelected = index;
                SelectionChanged(previous, iFirstRow);
                LaunchSelectedL();
                }
            }
        }

private:
    RApaLsSession iApa;
    RPointerArray<CSyborgAppItem> iApps;
    TInt iSelected;
    TInt iFirstRow;
    };

class CSyborgShellAppUi : public CAknAppUi
    {
public:
    CSyborgShellAppUi() : iControl(NULL) { }

    void ConstructL()
        {
        RDebug::Print(_L("[SYBORGSHELL] AppUi ConstructL entered"));
        TRAPD(err1, BaseConstructL(CAknAppUi::EAknEnableSkin));
        RDebug::Print(_L("[SYBORGSHELL] BaseConstructL err=%d"), err1);
        User::LeaveIfError(err1);
        // The launcher draws its own header and has no softkeys, so it uses
        // the whole screen; the VNC smoke test relies on that geometry.
        if (StatusPane())
            StatusPane()->MakeVisible(EFalse);
        if (Cba())
            Cba()->MakeVisible(EFalse);
        const TRect rect = ApplicationRect();
        RDebug::Print(_L("[SYBORGSHELL] rect=(%d,%d)-(%d,%d)"),
                      rect.iTl.iX, rect.iTl.iY, rect.iBr.iX, rect.iBr.iY);
        TRAPD(err2, iControl = CSyborgShellControl::NewL(rect));
        RDebug::Print(_L("[SYBORGSHELL] Control::NewL err=%d"), err2);
        User::LeaveIfError(err2);
        AddToStackL(iControl);
        // SplashScreen covers every window until the startup application
        // releases it; S60 does this from Startup.exe, which this ROM lacks.
        // Without it the splash (an X without its bitmap) stays for its
        // two-minute timeout. Requires WriteDeviceData.
        const TInt splashErr = RProperty::Set(KPSUidStartup, KPSSplashShutdown, ESplashShutdown);
        RDebug::Print(_L("[SYBORGSHELL] splash shutdown err=%d"), splashErr);
        RDebug::Print(_L("[SYBORGSHELL] AppUi ConstructL done"));
        }

    ~CSyborgShellAppUi()
        {
        if (iControl)
            {
            RemoveFromStack(iControl);
            delete iControl;
            }
        }

    void HandleCommandL(TInt) { }

    void HandleResourceChangeL(TInt aType)
        {
        CAknAppUi::HandleResourceChangeL(aType);
        if (iControl)
            iControl->SetRect(ApplicationRect());
        }

    void HandleForegroundEventL(TBool aForeground)
        {
        CAknAppUi::HandleForegroundEventL(aForeground);
        if (aForeground && iControl)
            {
            TRAP_IGNORE(iControl->RefreshL());
            // The smoke test counts these to see an exited application
            // hand the screen back to the launcher.
            RDebug::Print(_L("[SYBORGSHELL] FOREGROUND"));
            }
        }

private:
    CSyborgShellControl* iControl;
    };

class CSyborgShellDocument : public CAknDocument
    {
public:
    explicit CSyborgShellDocument(CEikApplication& aApplication) : CAknDocument(aApplication) { }
    CEikAppUi* CreateAppUiL()
        {
        RDebug::Print(_L("[SYBORGSHELL] CreateAppUiL"));
        return new (ELeave) CSyborgShellAppUi;
        }
    };

class CSyborgShellApplication : public CAknApplication
    {
private:
    TUid AppDllUid() const { return KUidSyborgShell; }
    CApaDocument* CreateDocumentL()
        {
        RDebug::Print(_L("[SYBORGSHELL] CreateDocumentL"));
        return new (ELeave) CSyborgShellDocument(*this);
        }
    };

LOCAL_C CApaApplication* NewApplication()
    {
    RDebug::Print(_L("[SYBORGSHELL] NewApplication"));
    return new CSyborgShellApplication;
    }

GLDEF_C TInt E32Main()
    {
    RDebug::Print(_L("[SYBORGSHELL] E32Main entered"));
    TInt ret = EikStart::RunApplication(NewApplication);
    RDebug::Print(_L("[SYBORGSHELL] RunApplication returned %d"), ret);
    return ret;
    }

