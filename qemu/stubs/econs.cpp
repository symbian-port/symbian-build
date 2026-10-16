// Minimal serial console implementation for the headless Syborg ROM.
//
// The stock econs.dll is a client for EWSRV, which is deliberately absent
// from this ROM.  ESHELL still loads "econs" through Console::NewL(), so this
// replacement connects the CConsoleBase interface directly to Syborg UART 0.

#include <d32comm.h>
#include <e32cons.h>
#include <e32debug.h>
#include <e32keys.h>
#include <e32std.h>

namespace
	{
	const TInt KConsoleWidth = 80;
	const TInt KConsoleHeight = 24;

	class CSerialConsole : public CConsoleBase
		{
	public:
		CSerialConsole();
		virtual ~CSerialConsole();

		virtual TInt Create(const TDesC& aTitle, TSize aSize);
		virtual void Read(TRequestStatus& aStatus);
		virtual void ReadCancel();
		virtual void Write(const TDesC& aDes);
		virtual TPoint CursorPos() const;
		virtual void SetCursorPosAbs(const TPoint& aPoint);
		virtual void SetCursorPosRel(const TPoint& aPoint);
		virtual void SetCursorHeight(TInt aPercentage);
		virtual void SetTitle(const TDesC& aTitle);
		virtual void ClearScreen();
		virtual void ClearToEndOfLine();
		virtual TSize ScreenSize() const;
		virtual TKeyCode KeyCode() const;
		virtual TUint KeyModifiers() const;

	private:
		void MoveCursor();
		void RawWrite(const TDesC& aDes) const;

	private:
		RBusDevComm iComm;
		TBuf8<1> iInput;
		TPoint iCursor;
		TSize iSize;
		};

	CSerialConsole::CSerialConsole()
		: iCursor(0, 0), iSize(KConsoleWidth, KConsoleHeight)
		{
		}

	CSerialConsole::~CSerialConsole()
		{
		if (iComm.Handle())
			{
			iComm.ReadCancel();
			iComm.Close();
			}
		}

	TInt CSerialConsole::Create(const TDesC& /*aTitle*/, TSize aSize)
		{
		if (aSize.iWidth > 0)
			iSize.iWidth = aSize.iWidth;
		if (aSize.iHeight > 0)
			iSize.iHeight = aSize.iHeight;

		// The drivers are present in ROM, but DEVICE entries are not installed
		// until requested from user side.
		_LIT(KPdd, "EUART1.PDD");
		_LIT(KLdd, "ECOMM.LDD");
		TInt r = User::LoadPhysicalDevice(KPdd);
		RDebug::Printf("[ECONS] LoadPhysicalDevice -> %d", r);
		if (r != KErrNone && r != KErrAlreadyExists)
			return r;
		r = User::LoadLogicalDevice(KLdd);
		RDebug::Printf("[ECONS] LoadLogicalDevice -> %d", r);
		if (r != KErrNone && r != KErrAlreadyExists)
			return r;

		// Unit 0 is the Syborg UART that QEMU exposes as serial0/stdin+stdout.
		r = iComm.Open(0);
		RDebug::Printf("[ECONS] RBusDevComm::Open(0) -> %d", r);
		if (r == KErrNone)
			iComm.ResetBuffers();
		return r;
		}

	void CSerialConsole::Read(TRequestStatus& aStatus)
		{
		iInput.Zero();
		iComm.Read(aStatus, iInput, 1);
		}

	void CSerialConsole::ReadCancel()
		{
		if (iComm.Handle())
			iComm.ReadCancel();
		}

	void CSerialConsole::RawWrite(const TDesC& aDes) const
		{
		// RDebug::RawPrint truncates descriptors longer than 256 characters.
		for (TInt offset = 0; offset < aDes.Length(); offset += 256)
			RDebug::RawPrint(aDes.Mid(offset, Min(256, aDes.Length() - offset)));
		}

	void CSerialConsole::Write(const TDesC& aDes)
		{
		// Debug output already targets UART 0 and avoids blocking the shell on
		// a synchronous serial write.  Add CR before bare LF for host terminals.
		TBuf<256> output;
		TText previous = 0;
		for (TInt i = 0; i < aDes.Length(); ++i)
			{
			const TText ch = aDes[i];
			if (ch == '\n' && previous != '\r')
				{
				if (output.Length() == output.MaxLength())
					{
					RawWrite(output);
					output.Zero();
					}
				output.Append('\r');
				}
			if (output.Length() == output.MaxLength())
				{
				RawWrite(output);
				output.Zero();
				}
			output.Append(ch);

			if (ch == '\r')
				iCursor.iX = 0;
			else if (ch == '\n')
				{
				iCursor.iX = 0;
				if (iCursor.iY < iSize.iHeight - 1)
					++iCursor.iY;
				}
			else if (ch >= 0x20)
				{
				if (++iCursor.iX >= iSize.iWidth)
					{
					iCursor.iX = 0;
					if (iCursor.iY < iSize.iHeight - 1)
						++iCursor.iY;
					}
				}
			previous = ch;
			}
		if (output.Length())
			RawWrite(output);
		}

	TPoint CSerialConsole::CursorPos() const
		{
		return iCursor;
		}

	void CSerialConsole::MoveCursor()
		{
		TBuf<24> sequence;
		sequence.Format(_L("\x1b[%d;%dH"), iCursor.iY + 1, iCursor.iX + 1);
		RawWrite(sequence);
		}

	void CSerialConsole::SetCursorPosAbs(const TPoint& aPoint)
		{
		iCursor.iX = Max(0, Min(aPoint.iX, iSize.iWidth - 1));
		iCursor.iY = Max(0, Min(aPoint.iY, iSize.iHeight - 1));
		MoveCursor();
		}

	void CSerialConsole::SetCursorPosRel(const TPoint& aPoint)
		{
		SetCursorPosAbs(TPoint(iCursor.iX + aPoint.iX, iCursor.iY + aPoint.iY));
		}

	void CSerialConsole::SetCursorHeight(TInt aPercentage)
		{
		_LIT(KShowCursor, "\x1b[?25h");
		_LIT(KHideCursor, "\x1b[?25l");
		RawWrite(aPercentage ? KShowCursor() : KHideCursor());
		}

	void CSerialConsole::SetTitle(const TDesC& /*aTitle*/)
		{
		}

	void CSerialConsole::ClearScreen()
		{
		_LIT(KClearScreen, "\x1b[2J\x1b[H");
		iCursor = TPoint(0, 0);
		RawWrite(KClearScreen());
		}

	void CSerialConsole::ClearToEndOfLine()
		{
		_LIT(KClearLine, "\x1b[K");
		RawWrite(KClearLine());
		}

	TSize CSerialConsole::ScreenSize() const
		{
		return iSize;
		}

	TKeyCode CSerialConsole::KeyCode() const
		{
		if (!iInput.Length())
			return EKeyNull;
		const TUint8 ch = iInput[0];
		if (ch == '\n')
			return EKeyEnter;
		if (ch == 0x7f)
			return EKeyBackspace;
		return static_cast<TKeyCode>(ch);
		}

	TUint CSerialConsole::KeyModifiers() const
		{
		return 0;
		}
	}

extern "C" EXPORT_C TAny* NewConsole()
	{
	RDebug::Printf("[ECONS] NewConsole");
	return new CSerialConsole;
	}
