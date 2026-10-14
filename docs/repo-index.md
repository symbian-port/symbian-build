# Symbian Source Codebase: Master Architecture & Index Mapping

> **Platform**: Symbian Foundation Code Line (FCL) — Symbian^3 / Symbian^4  
> **Total Packages**: 216 repositories indexed across 9 architectural domains  

---

## Table of Contents

1. [Architectural Overview & Boot Execution Flow](#1-architectural-overview--boot-execution-flow)
2. [System Entry Points Reference](#2-system-entry-points-reference)
   - [2.1 Bootloader & Hardware Reset](#21-bootloader--hardware-reset)
   - [2.2 EKA2 Kernel & Microkernel Initialization](#22-eka2-kernel--microkernel-initialization)
   - [2.3 User Space Handover (Secondary Process & File Server)](#23-user-space-handover-secondary-process--file-server)
   - [2.4 System Startup & State Management (SSM)](#24-system-startup--state-management-ssm)
   - [2.5 Process Runtime & User Library Entry Points (_E32Startup / E32Main)](#25-process-runtime--user-library-entry-points-_e32startup--e32main)
   - [2.6 Application Framework Entry Points (Classic Avkon, Qt, POSIX, WRT)](#26-application-framework-entry-points-classic-avkon-qt-posix-wrt)
   - [2.7 Build System & Tooling Entry Points](#27-build-system--tooling-entry-points)
3. [Master Repository Index Mapping](#3-master-repository-index-mapping)
   - [3.1 Operating System (OS) (27 packages)](#31-operating-system-os)
   - [3.2 Adaptation & BSP (10 packages)](#32-adaptation--bsp)
   - [3.3 Middleware (MW) (64 packages)](#33-middleware-mw)
   - [3.4 Applications (APP) (48 packages)](#34-applications-app)
   - [3.5 Development Tools & Infrastructure (46 packages)](#35-development-tools--infrastructure)
   - [3.6 Incubator & Experimental (10 packages)](#36-incubator--experimental)
   - [3.7 Examples & SDK Reference (3 packages)](#37-examples--sdk-reference)
   - [3.8 Interim & Contrib (6 packages)](#38-interim--contrib)
   - [3.9 Public API & SHAI Reference (2 packages)](#39-public-api--shai-reference)
4. [Build Tree Directory Mount Topology](#4-build-tree-directory-mount-topology)

---

## 1. Architectural Overview & Boot Execution Flow

Symbian OS employs the **EKA2** (Epoc Kernel Architecture 2) real-time pre-emptive nanokernel and microkernel. Execution proceeds through strictly staged phases from hardware reset to user space and graphical interface readiness.

```mermaid
flowchart TD
    subgraph Phase 1: Hardware & Bootstrap
        HW[Power-On / Reset Vector] --> BOOT[Bootloader / U-Boot: ubootldr]
        BOOT --> BOOTSTRAP[BSP Bootstrap: arm/k_entry.cia / nk_entry.cia]
        BOOTSTRAP --> KMAIN[KernelMain in kernel/sinit.cpp]
    end

    subgraph "Phase 2: Kernel Initialization (EKA2)"
        KMAIN --> KINIT0[NKern::Init0 - Nanokernel Core]
        KMAIN --> KMICRO[K::InitialiseMicrokernel]
        KMICRO --> SUPERV[SupervisorThread: K::Init3]
        SUPERV --> KEXT[P::StartExtensions - Load Kernel Extensions]
        SUPERV --> KSERV[K::StartKernelServer]
    end

    subgraph Phase 3: User Space Handover
        KEXT --> EXSTART[DECLARE_STANDARD_EXTENSION in exstart.cpp]
        EXSTART --> SEC[StartSecondary: Launch Secondary Process]
        SEC --> EFILE[z:\sys\bin\efile.exe - File Server f32]
        EFILE --> ESTART[z:\sys\bin\estart.exe - EStart Bootstrap]
    end

    subgraph Phase 4: System State Management & Servers
        ESTART --> SYSSTART[z:\sys\bin\SYSSTART.EXE / SysStateMgr.exe]
        SYSSTART --> WSERV[Window Server: ewsrv.exe]
        SYSSTART --> C32[Comms Root Server: c32exe.exe]
        SYSSTART --> ETEL[Telephony Server: etel.exe]
        SYSSTART --> MEDIASRV[Multimedia Server: mediaserver.exe]
        SYSSTART --> APPSERV[Application Server: apserv.exe]
    end

    subgraph Phase 5: UI & Application Runtimes
        SYSSTART --> HOMESCR[Homescreen / Shell: homescreen.exe]
        HOMESCR --> AVKON[Classic UI / Avkon: EikStart::RunApplication]
        HOMESCR --> QT[Qt Runtime: main -> QApplication]
        HOMESCR --> PIPS[POSIX / P.I.P.S. C Apps: main]
        HOMESCR --> WRT[Web Runtime Widgets: index.html]
    end
```

## 2. System Entry Points Reference

### 2.1 Bootloader & Hardware Reset

| Component | Entry Symbol / Function | Location / Source File | Description |
| :--- | :--- | :--- | :--- |
| **U-Boot Bootloader** | `_start` / `board_init_f` | [ubootldr](../repos/oss.FCL.sf.os.kernelhwsrv/brdbootldr/ubootldr) | Open-source bootloader entry point initializing DRAM, clocks, and loading the Symbian ROM image. |
| **ARM Reset Vector** | `_Reset` / `VectorTable` | [template_variant](../repos/oss.FCL.sf.os.kernelhwsrv/bsptemplate/asspandvariant/template_variant) | Primary hardware reset vector execution point when CPU leaves reset state. |
| **Nanokernel Bootstrap** | `_E32Startup` | [nk_entry.cia](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/nkern/arm/nk_entry.cia#L49) | ARM assembly routine entered from the ROM bootstrap to initialize processor modes, caches, and MMU. |
| **EKA2 Entry Stub** | `_E32Startup` | [k_entry.cia](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/arm/k_entry.cia#L41) | Kernel entry stub branching into `_E32Startup_Body` and calling `KernelMain()`. |

### 2.2 EKA2 Kernel & Microkernel Initialization

| Sequence Step | Function Signature | Location / Source File | Execution Purpose |
| :--- | :--- | :--- | :--- |
| **1. Kernel Main Entry** | `extern "C" void KernelMain()` | [sinit.cpp:492](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/sinit.cpp#L492) | Primary C++ kernel initialization entry point invoked by bootstrap. Initiates nanokernel and microkernel. |
| **2. Nanokernel Core Init** | `NKern::Init0(TAny* aVal)` | [nk_entry.cpp](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/nkern/arm) | Sets up CPU control structures, idle thread, interrupt dispatcher, and CPU lock state. |
| **3. Microkernel Init** | `K::InitialiseMicrokernel()` | [sinit.cpp:502](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/sinit.cpp#L502) | Spawns supervisor thread, sets up MMU Phase 1/2, memory heaps, and timer queues. |
| **4. Supervisor Phase 3** | `TInt K::Init3()` | [sinit.cpp:415](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/sinit.cpp#L415) | Initializes HAL entry table, MMU Phase 3, Publish & Subscribe, DFC thread queues, and Secure RNG. |
| **5. Kernel Extensions** | `P::StartExtensions()` | [sinit.cpp:402](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/sinit.cpp#L402) | Invokes all registered kernel extension initializers in sequence. |
| **6. Kernel Server** | `void K::StartKernelServer()` | [server.cpp:1130](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/server.cpp#L1130) | Starts the kernel executive message pump and waits for kernel client requests. |

### 2.3 User Space Handover (Secondary Process & File Server)

| Step | Entry Point / Symbol | Location / Source File | Mechanism |
| :--- | :--- | :--- | :--- |
| **Extension Launch** | `DECLARE_STANDARD_EXTENSION()` | [exstart.cpp:132](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/exstart.cpp#L132) | Kernel extension that enqueues `StartSecondaryDfc` onto the supervisor queue. |
| **Secondary Spawner** | `void StartSecondary(TAny*)` | [exstart.cpp:99](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/kernel/exstart.cpp#L99) | Reads ROM header for secondary image (`z:\sys\bin\efile.exe`), creates system-critical process, and resumes it. |
| **File Server (F32)** | `TInt E32Main()` | [sf_main.cpp:534](../repos/oss.FCL.sf.os.kernelhwsrv/userlibandfileserver/fileserver/sfile/sf_main.cpp#L534) | Entry point of `efile.exe`. Mounts ROM, internal NAND/eMMC, mounts RAM drive (`C:`), and starts file system threads. |
| **EStart System Bootstrap** | `GLDEF_C TInt E32Main()` | [estartmain.cpp:22](../repos/oss.FCL.sf.os.kernelhwsrv/userlibandfileserver/fileserver/estart/estartmain.cpp#L22) | Entry point of `estart.exe`. Runs initial disk checks and calls `fsStart.StartSystem()`. |
| **System Starter Launch** | `TInt TFSStartup::StartSystem()` | [estart.cpp:1991](../repos/oss.FCL.sf.os.kernelhwsrv/userlibandfileserver/fileserver/estart/estart.cpp#L1991) | Locates and executes `z:\sys\bin\SYSSTART.EXE`, initiating user-mode OS services. |

### 2.4 System Startup & State Management (SSM)

| Subsystem | Process / Binary | Location | Description |
| :--- | :--- | :--- | :--- |
| **System Starter** | `sysstart.exe` | [systemstarter](../repos/oss.FCL.sf.os.devicesrv/sysstatemgmt/systemstarter) | Legacy Symbian startup coordinator processing `sysstart.rsc` to spawn servers by priority. |
| **System State Manager** | `SysStateMgr.exe` | [systemstatemgr](../repos/oss.FCL.sf.os.devicesrv/sysstatemgmt/systemstatemgr) | Next-generation state architecture managing device phases (Critical, Normal, Shutdown, Fail). |
| **Window Server** | `ewsrv.exe` / `wserv.exe` | [graphics/wserv](../repos/oss.FCL.sf.os.graphics) | Display and graphics compositor server handling window tree, touch/key input, and rendering. |
| **Comms Root Server** | `c32exe.exe` | [commsfw](../repos/oss.FCL.sf.os.commsfw) | Root server for communications stack (sockets, IP networking, telephony, Bluetooth). |
| **Telephony Server** | `etel.exe` | [cellularsrv](../repos/oss.FCL.sf.os.cellularsrv) | Core telephony subsystem managing cellular network registrations, calls, and SMS. |

### 2.5 Process Runtime & User Library Entry Points (`_E32Startup` / `E32Main`)

All user-mode executables and libraries dynamically link against `euser.dll` (`User Library`), which implements the process harness:

| Step | Function | Location / File | Role |
| :--- | :--- | :--- | :--- |
| **CRT Process Entry** | `__NAKED__ TInt _E32Startup()` | [uc_exe.cia:32](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_exe.cia#L32) | Native ARM process entry point located at offset 0 of the text segment. Verifies entry reason (`KModuleEntryReasonThreadInit`). |
| **Thread & Heap Setup** | `void RunThread(TBool aNotFirst, ...)` | [uc_exe.cpp:38](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser/epoc/arm/uc_exe.cpp#L38) | Allocates thread heap via `UserHeap::SetupThreadHeap()`, initializes TLS, and executes static constructors (`__CTOR_LIST__`). |
| **User Process Main** | `GLDEF_C TInt E32Main()` | User Application Code | Standard C++ entry point implemented by all native Symbian processes. |
| **DLL Entry Point** | `EXPORT_C TInt _E32Dll(TDllReason aReason)` | [uc_dll.cpp](../repos/oss.FCL.sf.os.kernelhwsrv/kernel/eka/euser) | Entry point for polymorphic and shared libraries called on attach/detach/thread create. |

### 2.6 Application Framework Entry Points (Classic Avkon, Qt, POSIX, WRT)

Symbian supports multiple application runtimes, each providing a specialized bootstrap adapter:

| Application Framework | Entry Point Pattern | Adapter Location | Description |
| :--- | :--- | :--- | :--- |
| **Classic UI (Avkon / S60)** | `E32Main()` calling `EikStart::RunApplication(NewApplication)` | [classicui](../repos/oss.FCL.sf.mw.classicui) | Factory function `CApaApplication* NewApplication()` returns an instance of `CAknApplication`. Launches the Uikon active scheduler and event loop. |
| **Qt on Symbian** | `int main(int argc, char *argv[])` | [qt](../repos/oss.FCL.sf.mw.qt) | Bridges standard C++ `main()` to the underlying Symbian active scheduler using `QCoreApplication` / `QApplication`. |
| **POSIX / P.I.P.S.** | `int main(int argc, char **argv)` | [ossrv/generic/posix](../repos/oss.FCL.sf.os.ossrv) | Standard POSIX C runtime environment (`libc`, `libpthread`, `libm`) hosted on Symbian native threads. |
| **Web Runtime (WRT)** | `index.html` + `Info.plist` | [webruntime](../repos/oss.FCL.sf.mw.webruntime) | Web widget entry point running on the WebKit engine with access to JavaScript device APIs. |

### 2.7 Build System & Tooling Entry Points

| Tool / Subsystem | Entry File | Type | Function |
| :--- | :--- | :--- | :--- |
| **System Definition Model** | [system_definition.xml](../repos/oss.FCL.sf.os.deviceplatformrelease/foundation_system/system_model/system_definition.xml) | XML Schema 3.0.0 | Master architectural definition file binding layers, packages, and collections for Symbian^3 / Symbian^4. |
| **FBF Bootstrap Engine** | [bootstrap.xml](../repos/oss.FCL.sftools.fbf.bootstrap/bootstrap.xml) | Apache Ant | Foundation Build Framework entry point for automated platform build configuration. |
| **Platform Build Script** | [build_platform.pl](../repos/oss.FCL.sftools.fbf.bootstrap/build_platform.pl) | Perl Script | Coordinates multi-package compilation, toolchain invocation, and system ROM image creation. |
| **Package Build Script** | [build_package.pl](../repos/oss.FCL.sftools.fbf.bootstrap/build_package.pl) | Perl Script | Compiles an individual package using its `package_definition.xml` and `bld.inf`. |
| **Release Manifests** | [S4_latestgood.csv](../repos/oss.FCL.sftools.fbf.buildmanifest/S4_latestgood.csv) | CSV Manifest | Maps repository source URLs to destination directory mount points in the target Symbian tree. |
| **Raptor / SBSv2** | `sbs` command | CLI Tool | Symbian Build System v2 orchestrator executing GNU Makefiles generated from `bld.inf`. |
| **Component Build Inf** | `bld.inf` | EPOC Build File | Declares MMP project build files and exported header interfaces for a component. |

---

## 3. Master Repository Index Mapping

Below is the complete, categorized index of all **216 repository packages** present in `repos`.

### 3.1 Operating System (OS) (27 packages)

*Core OS services, EKA2 kernel architecture, user library, fileserver, security, comms, graphics, and system servers.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.sf.os.boardsupport](../repos/oss.FCL.sf.os.boardsupport) | `boardsupport`<br>*Board Support* | `/sf/os/boardsupport` | emulator (Emulator), haitest (HAI Test Suites), boardsupport_info (Board Support Info) |
| [oss.FCL.sf.os.bt](../repos/oss.FCL.sf.os.bt) | `bt`<br>*Bluetooth* | `/sf/os/bt` | bluetooth (Bluetooth Core), bluetoothmgmt (Bluetooth Management), bluetoothcommsprofiles (Bluetooth Comms Profiles), bthci (Host Controller Interface) *(+3 more)* |
| [oss.FCL.sf.os.buildtools](../repos/oss.FCL.sf.os.buildtools) | `buildtools`<br>*Build Tools* | `/sf/os/buildtools` | bldsystemtools (Build System Tools), toolsandutils (Tools and Utils), sbsv1_os (Symbian Build System v1), imgtools_os (Image Tools) *(+2 more)* |
| [oss.FCL.sf.os.cellularsrv](../repos/oss.FCL.sf.os.cellularsrv) | `cellularsrv`<br>*Cellular Baseband Services* | `/sf/os/cellularsrv` | basebandabstraction (Baseband Abstraction), basebandadaptationplugins (Baseband Adaptation Plugins), smsprotocols (SMS Protocols), telephonyprotocols (Telephony Protocols) *(+8 more)* |
| [oss.FCL.sf.os.commsfw](../repos/oss.FCL.sf.os.commsfw) | `commsfw`<br>*Communications Framework* | `/sf/os/commsfw` | commsprocess (Comms Process), commsconfig (Comms Config), datacommsserver (Data Comms Server), serialserver (Serial Server) *(+5 more)* |
| [oss.FCL.sf.os.deviceplatformrelease](../repos/oss.FCL.sf.os.deviceplatformrelease) | `deviceplatformrelease`<br>*Device Platform Release* | `/sf/os/deviceplatformrelease` | s60extras (S60 Extras), s60locfiles (S60 Locale Files), version (Version), helps_loc2 (Helps Locale 2) *(+5 more)* |
| [oss.FCL.sf.os.devicesrv](../repos/oss.FCL.sf.os.devicesrv) | `devicesrv`<br>*Device Services* | `/sf/os/devicesrv` | devicesrv_pub (Device Services Public Interfaces), devicesrv_plat (Device Services Platform Interfaces), accessoryservices (Accessory Services), commonservices (Common Services) *(+11 more)* |
| [oss.FCL.sf.os.fshell](../repos/oss.FCL.sf.os.fshell) | `fshell`<br>*FShell Command-Line Environment* | `/sf/os/fshell` | build, commands, core, documentation *(+3 more)* |
| [oss.FCL.sf.os.graphics](../repos/oss.FCL.sf.os.graphics) | `graphics`<br>*Graphics & Window Server Subsystem* | `/sf/os/graphics` | egl, fbs, graphicsaccelaration, graphicsapitest *(+14 more)* |
| [oss.FCL.sf.os.imagingext](../repos/oss.FCL.sf.os.imagingext) | `imagingext`<br>*Imaging Extensions* | `/sf/os/imagingext` | imagingext_pub (Imaging Extensions Public Interfaces), imagingext_plat (Imaging Extensions Platform Interfaces), imagingmodules (Imaging Modules) |
| [oss.FCL.sf.os.kernelhwsrv](../repos/oss.FCL.sf.os.kernelhwsrv) | `kernelhwsrv`<br>*Kernel and Hardware Services* | `/sf/os/kernelhwsrv` | brdbootldr (Board Boot Loader), bsptemplate (Board Support Package Template), kernel (Kernel Architecture), kerneltest (Kernel Test) *(+7 more)* |
| [oss.FCL.sf.os.lbs](../repos/oss.FCL.sf.os.lbs) | `lbs`<br>*Locating Services* | `/sf/os/lbs` | datasourcemodules (Generic Positioning Plugins), datasourceadaptation (Data Source Adaptation), locationrequestmgmt (Location Request Management), lbstest (Locating Services Tests) *(+4 more)* |
| [oss.FCL.sf.os.mm](../repos/oss.FCL.sf.os.mm) | `mm`<br>*Multimedia* | `/sf/os/mm` | mm_plat (Multimedia Platform Interfaces), mdfdevvideoextensions (MDF Dev Video Extensions), imagingandcamerafws (Imaging and Camera Frameworks), mmplugins (Multimedia Plugins) *(+4 more)* |
| [oss.FCL.sf.os.mmaudio](../repos/oss.FCL.sf.os.mmaudio) | `mmaudio`<br>*Multimedia Audio/DevSound* | `/sf/os/mmaudio` | mmaudio_config (mmaudio config), devsound (Sound Device), mmlibs (Multimedia Libraries), mmaudio_pub (Multimedia Public Interfaces) *(+7 more)* |
| [oss.FCL.sf.os.mmimaging](../repos/oss.FCL.sf.os.mmimaging) | `mmimaging`<br>*Multimedia Imaging* | `/sf/os/mmimaging` | imaging (Imaging Frameworks and Plugins), imagingtestenv (Imaging Test Environment), imagingextensions (Imaging Extensions) |
| [oss.FCL.sf.os.mmvideo](../repos/oss.FCL.sf.os.mmvideo) | `mmvideo`<br>*Multimedia Video* | `/sf/os/mmvideo` | mmvideo_plat (mmvideo Platform APIs), omxilvideocomps |
| [oss.FCL.sf.os.networkingsrv](../repos/oss.FCL.sf.os.networkingsrv) | `networkingsrv`<br>*Networking Services* | `/sf/os/networkingsrv` | esockapiextensions (ESock API Extensions), tcpiputils (TCP/IP Utilities), linklayercontrol (Link Layer Control), linklayerprotocols (Link Layer Protocols) *(+7 more)* |
| [oss.FCL.sf.os.openmaxil](../repos/oss.FCL.sf.os.openmaxil) | `openmaxil`<br>*Multimedia OpenMAX IL* | `/sf/os/openmaxil` | openmaxil_plat (OpenMAX IL Platform Exports), omxil_generic (OpenMAX IL Implementation), tsrc (OpenMAX IL Test code) |
| [oss.FCL.sf.os.osrndtools](../repos/oss.FCL.sf.os.osrndtools) | `osrndtools`<br>*OS R&D Tools* | `/sf/os/osrndtools` | debugsrv (Debug Services), perfsrv (Performance Services), tracesrv (Trace Services) |
| [oss.FCL.sf.os.ossrv](../repos/oss.FCL.sf.os.ossrv) | `ossrv`<br>*Generic OS Services* | `/sf/os/ossrv` | ossrv_pub (Generic OS Services Public Interfaces), ossrv_plat (Generic OS Services Platform Interfaces), stdlibs (Standard Libraries), ssl (SSL) *(+10 more)* |
| [oss.FCL.sf.os.ostesttools](../repos/oss.FCL.sf.os.ostesttools) | `ostesttools`<br>*OS Test Tools* | `/sf/os/ostesttools` | testconns (Test Connectivity), testfws (Test Frameworks) |
| [oss.FCL.sf.os.persistentdata](../repos/oss.FCL.sf.os.persistentdata) | `persistentdata`<br>*Persistent Data Services* | `/sf/os/persistentdata` | featuremgmt (Feature Management), loggingservices (Logging Services), traceservices (Trace Services), persistentstorage (Persistent Storage) *(+1 more)* |
| [oss.FCL.sf.os.security](../repos/oss.FCL.sf.os.security) | `security`<br>*OS Security* | `/sf/os/security` | authorisation (Authorisation), contentmgmt (Content Management), crypto (Crypto Libraries), cryptomgmtlibs (Crypto Management Libraries) *(+4 more)* |
| [oss.FCL.sf.os.textandloc](../repos/oss.FCL.sf.os.textandloc) | `textandloc`<br>*Text and Localisation Services* | `/sf/os/textandloc` | charconvfw (Character Conversion), fontandtxtsrv (Font and Text Services), textlayout (Text Layout), textandlocutils (Text and Localisation Utils) *(+3 more)* |
| [oss.FCL.sf.os.usb](../repos/oss.FCL.sf.os.usb) | `usb`<br>*USB* | `/sf/os/usb` | usb_plat (USB Platform Interfaces), usbdrv (USB Device Drivers), usbmgmt (USB Management) |
| [oss.FCL.sf.os.wlan](../repos/oss.FCL.sf.os.wlan) | `wlan`<br>*WLAN* | `/sf/os/wlan` | wlan_plat (WLAN Platform Interfaces), wlan_pub (WLAN Public Interfaces), wlan_bearer (WLAN Bearer) |
| [oss.FCL.sf.os.xmlsrv](../repos/oss.FCL.sf.os.xmlsrv) | `xmlsrv`<br>*XML Services* | `/sf/os/xmlsrv` | xmlsrv_plat (XML Services Platform Interfaces), xmlsecurityengine (XML Security Engine), xml (XML), xmlsrv_info (XML Services Info) |


### 3.2 Adaptation & BSP (10 packages)

*Base porting, board support packages (BeagleBoard, QEMU, NaviEngine), drivers, and hardware adaptation stubs.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.sf.adapt.NECNaviengine](../repos/oss.FCL.sf.adapt.NECNaviengine) | `naviengine.nec`<br>*NaviEngine* | `/sf/adaptation/NECNaviengine` | navienginebsp (NaviEngine BSP) |
| [oss.FCL.sf.adapt.NokiaGraphics](../repos/oss.FCL.sf.adapt.NokiaGraphics) | `graphics.nokia`<br>*Nokia Graphics Adaptation* | `/sf/adapt/NokiaGraphics` | graphicscompositionref (Graphics Composition Reference), graphicsrenderingref (Graphics Rendering Reference) |
| [oss.FCL.sf.adapt.NokiaMMAudioReference](../repos/oss.FCL.sf.adapt.NokiaMMAudioReference) | `mmaudio.nokia.ref`<br>*Ref A3F DevSound Adaptation* | `/sf/adapt/NokiaMMAudioReference` | devsound_ref (Sound Device), mmhais_ref (Multimedia Hardware Adaptation Interfaces), mmresourcemgmt_ref (Multimedia Resource Management), mmdevicefw_ref (Multimedia Device Framework) |
| [oss.FCL.sf.adapt.NokiaOpenmaxil](../repos/oss.FCL.sf.adapt.NokiaOpenmaxil) | `openmaxil.nokia`<br>*Openmaxil Adaptation* | `/sf/adapt/openmaxil.nokia` | omxilcomp (OpenMAX IL Components) |
| [oss.FCL.sf.adapt.Qemu](../repos/oss.FCL.sf.adapt.Qemu) | `qemu`<br>*QEMU* | `/sf/adaptation/Qemu` | baseport (Baseport) |
| [oss.FCL.sf.adapt.SimulatorGraphics](../repos/oss.FCL.sf.adapt.SimulatorGraphics) | `graphics.simulator`<br>*Graphics Simulator* | `/sf/adapt/SimulatorGraphics` | guestrendering (Graphics Guest Rendering), vghwinterface (Virtual Graphics Hardware Interface), hostsupport (Graphics Host Support) |
| [oss.FCL.sf.adapt.TIWLANWL1271](../repos/oss.FCL.sf.adapt.TIWLANWL1271) | `tiwlanwl1271`<br>*Tiwlanwl1271* | `/sf/adaptation/TIWLANWL1271` | platforms, TWD, Txn, utils |
| [oss.FCL.sf.adapt.beagleboard](../repos/oss.FCL.sf.adapt.beagleboard) | `beagleboard`<br>*Beagle Board* | `/sf/adaptation/beagleboard` | omap3530 (OMAP 3530) |
| [oss.FCL.sf.adapt.codecs.aricent](../repos/oss.FCL.sf.adapt.codecs.aricent) | `aricent`<br>*Aricent* | `/sf/adaptation/codecs.aricent` | aaclc_enc, amrnb_dec, amrnb_enc, amrwb_dec *(+7 more)* |
| [oss.FCL.sf.adapt.stubs](../repos/oss.FCL.sf.adapt.stubs) | `stubs`<br>*Stubs* | `/sf/adaptation/stubs` | audiostubs, drm_stubs, ocrsrv_stub, omasuplasnconverterstubimpl *(+5 more)* |


### 3.3 Middleware (MW) (64 packages)

*Application framework, multimedia, networking, web runtime, classic UI (Avkon), Qt framework, messaging, and location.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.sf.mw.accesssec](../repos/oss.FCL.sf.mw.accesssec) | `accesssec`<br>*Access Security* | `/sf/mw/accesssec` | accesssec_plat (Access Security Platform Interfaces), securitysettings (WLAN Security Settings), eapol (EAPOL) |
| [oss.FCL.sf.mw.appinstall](../repos/oss.FCL.sf.mw.appinstall) | `appinstall`<br>*Application Installation* | `/sf/mw/appinstall` | appinstall_plat (Application Installation Platform Interfaces), appinstall_pub (Application Installation Public Interfaces), ncdengine (Nokia Content Discover), appinstaller (Application Installer) *(+5 more)* |
| [oss.FCL.sf.mw.appsupport](../repos/oss.FCL.sf.mw.appsupport) | `appsupport`<br>*Generic Application Support* | `/sf/mw/appsupport` | appsupport_pub (Generic Application Support Public Interfaces), appsupport_plat (Generic Application Support Platform Interfaces), contextframework (Context Framework), coreapplicationuis (Core Application UIs) *(+16 more)* |
| [oss.FCL.sf.mw.browser](../repos/oss.FCL.sf.mw.browser) | `browser`<br>*Browser* | `/sf/mw/browser` | bookmarksengine (Bookmarks Engine) |
| [oss.FCL.sf.mw.btservices](../repos/oss.FCL.sf.mw.btservices) | `btservices`<br>*Bluetooth Services* | `/sf/mw/btservices` | btservices_pub (BT Services Public Interfaces), btservices_plat (BT Services Platform Interfaces), bluetoothengine (Bluetooth Engine), atcommands (AT Commands) *(+3 more)* |
| [oss.FCL.sf.mw.camerasrv](../repos/oss.FCL.sf.mw.camerasrv) | `camerasrv`<br>*Camera Services* | `/sf/mw/camerasrv` | camerasrv_plat (Camera Services Platform Interfaces), camerasrv_pub (Camera Services Public Interfaces), camcordermmfplugin (Camcorder MMF Plugin), configmanagers (Config Managers) *(+1 more)* |
| [oss.FCL.sf.mw.classicui](../repos/oss.FCL.sf.mw.classicui) | `classicui`<br>*Classic UI* | `/sf/mw/classicui` | classicui_plat (Classic UI Platform Interfaces), classicui_pub (Classic UI Public Interfaces), ode (Open Dynamics Engine), uifw (UI Framework) *(+6 more)* |
| [oss.FCL.sf.mw.dlnasrv](../repos/oss.FCL.sf.mw.dlnasrv) | `dlnasrv`<br>*DLNA Services* | `/sf/mw/dlnasrv` | dlnasrv_plat (DLNA Services Platform Interfaces), upnpavcontrolpoint (UPnP A/V Control Point), upnpmediaserver (UPnP Media Server), upnpavcontroller (UPnP A/V Controller) *(+7 more)* |
| [oss.FCL.sf.mw.drm](../repos/oss.FCL.sf.mw.drm) | `drm`<br>*DRM* | `/sf/mw/drm` | drm_plat (DRM Platform Interfaces), drm_pub (DRM Public Interfaces), commondrm (Common DRM), omadrm (OMA DRM) *(+2 more)* |
| [oss.FCL.sf.mw.gsprofilesrv](../repos/oss.FCL.sf.mw.gsprofilesrv) | `gsprofilesrv`<br>*General Settings and Profiles Services* | `/sf/mw/gsprofilesrv` | gsprofilesrv_pub (GS and Profiles Services Public Interfaces), gsprofilesrv_plat (GS and Profiles Services Platform Interfaces), profilesservices (Profiles Services), gssettingsuis (Settings UIs) |
| [oss.FCL.sf.mw.gstreamer](../repos/oss.FCL.sf.mw.gstreamer) | `gstreamer`<br>*GStreamer* | `/sf/mw/gstreamer` | gstreamerfw (GStreamer Framework), gst_plugins (GStreamer Plugins), gstregistrygenerator (GStreamer Registry Generator), gstreamer_info (GStreamer Info) |
| [oss.FCL.sf.mw.hapticsservices](../repos/oss.FCL.sf.mw.hapticsservices) | `hapticsservices`<br>*Haptics Services* | `/sf/mw/hapticsservices` | hapticsservices_plat (Haptics Services Platform Interfaces), hapticsservices_pub (Haptics Services Public Interfaces), tacticonserver (Tacticon Server), tactilefeedback (Tactile Feedback) |
| [oss.FCL.sf.mw.hb](../repos/oss.FCL.sf.mw.hb) | `hb`<br>*Orbit* | `/sf/mw/hb` | platforms_symbian (Orbit Symbian Platform Configuration), hb_info (Orbit Info) |
| [oss.FCL.sf.mw.helix](../repos/oss.FCL.sf.mw.helix) | `helix`<br>*Helix* | `/sf/mw/helix` | helix_ren (Helix Engine), helix_test (Helix test) |
| [oss.FCL.sf.mw.hgwidgets](../repos/oss.FCL.sf.mw.hgwidgets) | `hgwidgets`<br>*Multimedia Widgets* | `/sf/mw/hgwidgets` | hgwidgets_pub (Multimedia Widgets Platform Interfaces), ganeswidgets (Ganes Widgets), hgcacheproxymodel (Hurriganes Cache Proxy Model) |
| [oss.FCL.sf.mw.homescreensrv](../repos/oss.FCL.sf.mw.homescreensrv) | `homescreensrv`<br>*Home Screen Services* | `/sf/mw/homescreensrv` | homescreensrv_plat (Home Screen Services Platform Interfaces), hswidgetmodel (Home Screen Widget Model), contentstorage (Content Storage), hsactivityfw (Activity Framework) *(+3 more)* |
| [oss.FCL.sf.mw.homescreensrvlegacy](../repos/oss.FCL.sf.mw.homescreensrvlegacy) | `homescreensrvlegacy`<br>*Legacy Home Screen Services* | `/sf/mw/homescreensrvlegacy` | homescreensrvlegacy_plat (Legacy Home Screen Services Platform Interfaces) |
| [oss.FCL.sf.mw.imghandling](../repos/oss.FCL.sf.mw.imghandling) | `imghandling`<br>*Image Handling* | `/sf/mw/imghandling` | imagehandling_plat (Image Handling Platform Interfaces), imagehandlinglib (Image Handling Library), imagehandlingutilities (Image Handling Utilities) |
| [oss.FCL.sf.mw.imsrv](../repos/oss.FCL.sf.mw.imsrv) | `imsrv`<br>*Imsrv* | `/sf/mw/imsrv` | brandingserver, group, imservices, imsrv_plat *(+1 more)* |
| [oss.FCL.sf.mw.inputmethods](../repos/oss.FCL.sf.mw.inputmethods) | `inputmethods`<br>*Input Methods* | `/sf/mw/inputmethods` | inputmethods_pub (Input Methods Public Interfaces), inputmethods_plat (Input Methods Platform Interfaces), textinput (Text Input), fep (FEP) |
| [oss.FCL.sf.mw.ipappprotocols](../repos/oss.FCL.sf.mw.ipappprotocols) | `ipappprotocols`<br>*IP App Protocols* | `/sf/mw/ipappprotocols` | ipappprotocols_plat (IP App Protocols Platform Interfaces), rtp (RTP), realtimenetprots (Real Time Net Protocols), sipplugins (SIP Plugins) *(+1 more)* |
| [oss.FCL.sf.mw.ipappsrv](../repos/oss.FCL.sf.mw.ipappsrv) | `ipappsrv`<br>*IP App Services* | `/sf/mw/ipappsrv` | ipappsrv_plat (IP App Services Platform Interfaces), natfw (NAT Framework), multimediacommscontroller (Multimedia Comms Controller), multimediacommsengine (Multimedia Comms Engine) *(+2 more)* |
| [oss.FCL.sf.mw.ipconnmgmt](../repos/oss.FCL.sf.mw.ipconnmgmt) | `ipconnmgmt`<br>*IP Connectivity Management* | `/sf/mw/ipconnmgmt` | ipcm_plat (IP Connectivity Management Platform Interfaces), ipcm_pub (IP Connectivity Management Public Interfaces), alwayson_net_plugin (Always Online Net Plugin), bearermanagement (Bearer Management) *(+6 more)* |
| [oss.FCL.sf.mw.legacypresence](../repos/oss.FCL.sf.mw.legacypresence) | `legacypresence`<br>*Legacy Presence Services* | `/sf/mw/legacypresence` | pressrv_plat (Legacy Presence Services Platform Interfaces), xdmengine (XDM Engine), simpleengine (SIMPLE Engine) |
| [oss.FCL.sf.mw.locationsrv](../repos/oss.FCL.sf.mw.locationsrv) | `locationsrv`<br>*Locationsrv* | `/sf/mw/locationsrv` | genericpositioningplugins, group, landmarks, locationmapnavfw *(+6 more)* |
| [oss.FCL.sf.mw.mds](../repos/oss.FCL.sf.mw.mds) | `mds`<br>*Metadata Services* | `/sf/mw/mds` | mds_plat (Metadata Services Platform Interfaces), mds_pub (Metadata Services Public Interfaces), metadataengine (Metadata Engine), locationmanager (Location Manager) *(+5 more)* |
| [oss.FCL.sf.mw.messagingmw](../repos/oss.FCL.sf.mw.messagingmw) | `messagingmw`<br>*Messagingmw* | `/sf/mw/messagingmw` | group, messagingfw, msgbranched, msgfw_plat *(+1 more)* |
| [oss.FCL.sf.mw.metadatasrv](../repos/oss.FCL.sf.mw.metadatasrv) | `metadatasrv`<br>*Legacy Metadata Services* | `/sf/mw/metadatasrv` | metadatasrv_pub (Legacy Metadata Services Public Interfaces), metadatasrv_plat (Legacy Metadata Services Platform Interfaces), mediamanagementutilities (Media Management Utilities) |
| [oss.FCL.sf.mw.mmappfw](../repos/oss.FCL.sf.mw.mmappfw) | `mmappfw`<br>*Multimedia App Framework* | `/sf/mw/mmappfw` | mmappfw_plat (Multimedia App Framework Platform Interfaces), mpx (Multimedia Player), mmappcomponents (Multimedia App Components), qtms (Qt Telephony Multimedia Services) *(+1 more)* |
| [oss.FCL.sf.mw.mmmw](../repos/oss.FCL.sf.mw.mmmw) | `mmmw`<br>*Multimedia Middleware* | `/sf/mw/mmmw` | mmmw_plat (Multimedia Middleware Platform Interfaces), khronosfws (Khronos Frameworks), mmfenh (MMF Enhancements), mmserv (Multimedia Services) *(+1 more)* |
| [oss.FCL.sf.mw.mmuifw](../repos/oss.FCL.sf.mw.mmuifw) | `mmuifw`<br>*Mmuifw* | `/sf/mw/mmuifw` | — |
| [oss.FCL.sf.mw.netprotocols](../repos/oss.FCL.sf.mw.netprotocols) | `netprotocols`<br>*High-level Internet Protocols* | `/sf/mw/netprotocols` | httpfilters (HTTP Filters), applayerprotocols (Application Layer Protocols), applayerpluginsandutils (Application Layer Plugins and Utils), netprotocols_info (High-level Internet Protocols Info) |
| [oss.FCL.sf.mw.networkingdm](../repos/oss.FCL.sf.mw.networkingdm) | `networkingdm`<br>*Networkingdm* | `/sf/mw/networkingdm` | — |
| [oss.FCL.sf.mw.opensrv](../repos/oss.FCL.sf.mw.opensrv) | `opensrv`<br>*Opensrv* | `/sf/mw/opensrv` | — |
| [oss.FCL.sf.mw.phonesrv](../repos/oss.FCL.sf.mw.phonesrv) | `phonesrv`<br>*Telephony and SIM Services* | `/sf/mw/phonesrv` | phonesrv_plat (Telephony and SIM Services Platform Interfaces), telutils (Telephony Utils), cbs (Cellular Baseband Services), cellular (Cellular) *(+7 more)* |
| [oss.FCL.sf.mw.platformthemes](../repos/oss.FCL.sf.mw.platformthemes) | `platformthemes`<br>*Platform Themes* | `/sf/mw/platformthemes` | platformthemes_info (Platform Themes Info) |
| [oss.FCL.sf.mw.platformtools](../repos/oss.FCL.sf.mw.platformtools) | `platformtools`<br>*Platform Tools* | `/sf/mw/platformtools` | gfxconversion (Graphics Conversion) |
| [oss.FCL.sf.mw.qt](../repos/oss.FCL.sf.mw.qt) | `qt`<br>*Qt* | `/sf/mw/qt` | qtconf (Qt Config), qt_info (Qt Info), qtdemos (Qt Demos), qtexamples (Qt Examples) *(+1 more)* |
| [oss.FCL.sf.mw.qtextensions](../repos/oss.FCL.sf.mw.qtextensions) | `qtextensions`<br>*Qtextensions* | `/sf/mw/qtextensions` | group, qhbstyle, qtecomplugins, qthighway *(+2 more)* |
| [oss.FCL.sf.mw.qtmobility](../repos/oss.FCL.sf.mw.qtmobility) | `qtmobility`<br>*Qt Mobility* | `/sf/mw/qtmobility` | qtmobility_info (Qt Mobility Info), qtmobility_examples (Qt Mobility Examples), tests (Qt Mobility Tests) |
| [oss.FCL.sf.mw.qttranslations](../repos/oss.FCL.sf.mw.qttranslations) | `qttranslations` | `/sf/mw/qttranslations` | cmaker, data |
| [oss.FCL.sf.mw.qtwebkit](../repos/oss.FCL.sf.mw.qtwebkit) | `qtwebkit`<br>*QtWebKit* | `/sf/mw/qtwebkit` | qtwebkit_info (QtWebKit Info) |
| [oss.FCL.sf.mw.remoteconn](../repos/oss.FCL.sf.mw.remoteconn) | `remoteconn`<br>*Remote Connectivity* | `/sf/mw/remoteconn` | remoteconn_plat (Remote Connectivity Platform Interfaces), localconnectivityservice (Local Connectivity Service), mtptransports (MTP Transports), mtpfws (MTP Frameworks) *(+2 more)* |
| [oss.FCL.sf.mw.remotemgmt](../repos/oss.FCL.sf.mw.remotemgmt) | `remotemgmt`<br>*Remote Management* | `/sf/mw/remotemgmt` | remotemgmt_pub (Remote Management Public Interfaces), remotemgmt_plat (Remote Management Platform Interfaces), policymanagement (Policy Management), syncmlfw (SyncML Framework) *(+5 more)* |
| [oss.FCL.sf.mw.remotestorage](../repos/oss.FCL.sf.mw.remotestorage) | `remotestorage`<br>*Remotestorage* | `/sf/mw/remotestorage` | — |
| [oss.FCL.sf.mw.searchsrv](../repos/oss.FCL.sf.mw.searchsrv) | `searchsrv`<br>*Search Services* | `/sf/mw/searchsrv` | searchsrv_plat (Search Services Platform Interfaces), searchengine (Search Engine), searcher (Searcher), searchsrv_harvester (Search Services Harvester) *(+4 more)* |
| [oss.FCL.sf.mw.securitysrv](../repos/oss.FCL.sf.mw.securitysrv) | `securitysrv`<br>*Security Services* | `/sf/mw/securitysrv` | secsrv_plat (Security Services Platform Interfaces), cms (Certificate Management Service), pkiutilities (PKI Utilities), wim (Wireless Identity Module) *(+7 more)* |
| [oss.FCL.sf.mw.serviceapi](../repos/oss.FCL.sf.mw.serviceapi) | `serviceapi`<br>*Serviceapi* | `/sf/mw/serviceapi` | — |
| [oss.FCL.sf.mw.serviceapifw](../repos/oss.FCL.sf.mw.serviceapifw) | `serviceapifw`<br>*Serviceapifw* | `/sf/mw/serviceapifw` | — |
| [oss.FCL.sf.mw.shortlinkconn](../repos/oss.FCL.sf.mw.shortlinkconn) | `shortlinkconn`<br>*Shortlinkconn* | `/sf/mw/shortlinkconn` | group, localconnectivityservice, shortlinkconn_plat |
| [oss.FCL.sf.mw.socialmobilefw](../repos/oss.FCL.sf.mw.socialmobilefw) | `socialmobilefw`<br>*Socialmobilefw* | `/sf/mw/socialmobilefw` | doc, example, smf, Tests |
| [oss.FCL.sf.mw.srvdiscovery](../repos/oss.FCL.sf.mw.srvdiscovery) | `srvdiscovery`<br>*Service Discovery and Usage* | `/sf/mw/srvdiscovery` | upnpstack_plat (UPnP Stack Platform Interfaces), servicediscoveryandcontrol (Service Discovery and Control), upnp (UPnP), srvdiscovery_info (Service Discovery and Usage Info) |
| [oss.FCL.sf.mw.svgt](../repos/oss.FCL.sf.mw.svgt) | `svgt`<br>*SVG Tiny* | `/sf/mw/svgt` | svgt_plat (SVG Tiny Platform Interfaces), svgtopt (SVG-T Engine) |
| [oss.FCL.sf.mw.uiaccelerator](../repos/oss.FCL.sf.mw.uiaccelerator) | `uiaccelerator`<br>*UI Accelerator* | `/sf/mw/uiaccelerator` | uiaccelerator_plat (UI Accelerator Platform Interfaces), uiacceltk (UI Accelerator Toolkit) |
| [oss.FCL.sf.mw.uiresources](../repos/oss.FCL.sf.mw.uiresources) | `uiresources`<br>*UI Resources* | `/sf/mw/uiresources` | uiresources_pub (UI Resources Public Interfaces), uiresources_plat (UI Resources Platform Interfaces), uiresources_info (UI Resources Info), uigraphics (UI Graphics) *(+7 more)* |
| [oss.FCL.sf.mw.uitools](../repos/oss.FCL.sf.mw.uitools) | `uitools`<br>*UI Tools* | `/sf/mw/uitools` | uitools_pub (UI Tools Public Interfaces), uitools_plat (UI Tools Platform Interfaces), cdlcompilertoolkit (CDL Compiler Toolkit), cdlcompiler (CDL Compiler) *(+6 more)* |
| [oss.FCL.sf.mw.usbservices](../repos/oss.FCL.sf.mw.usbservices) | `usbservices`<br>*USB Services* | `/sf/mw/usbservices` | usbservices_plat (USB Services Platform Interfaces), usbengines (USB Engines), usbclasses (USB Classes), usbuis (USB UIs) *(+1 more)* |
| [oss.FCL.sf.mw.videoutils](../repos/oss.FCL.sf.mw.videoutils) | `videoutils`<br>*Video Utils* | `/sf/mw/videoutils` | videoconnutility (videoconnutility), videoscheduler (videoscheduler), videoutils_plat (Video Utils Platform Interfaces) |
| [oss.FCL.sf.mw.vpnclient](../repos/oss.FCL.sf.mw.vpnclient) | `vpnclient`<br>*VPN Client* | `/sf/mw/vpnclient` | vpnc_plat (VPN Client Platform Interfaces), vpnapiimpl (VPN API Implementation) |
| [oss.FCL.sf.mw.web](../repos/oss.FCL.sf.mw.web) | `web`<br>*Web* | `/sf/mw/web` | web (Web Engine) |
| [oss.FCL.sf.mw.webextensions](../repos/oss.FCL.sf.mw.webextensions) | `webextensions`<br>*Webextensions* | `/sf/mw/webextensions` | framework, js, spec |
| [oss.FCL.sf.mw.webruntime](../repos/oss.FCL.sf.mw.webruntime) | `webruntime`<br>*Webruntime* | `/sf/mw/webruntime` | — |
| [oss.FCL.sf.mw.websrv](../repos/oss.FCL.sf.mw.websrv) | `websrv`<br>*Websrv* | `/sf/mw/websrv` | group, webservices, websrv_pub |
| [oss.FCL.sf.mw.wirelessacc](../repos/oss.FCL.sf.mw.wirelessacc) | `wirelessacc`<br>*Wireless Access* | `/sf/mw/wirelessacc` | hsfw_plat (HotSpot Framework Platform Interfaces), hotspotfw (HotSpot Framework), wlanutilities (WLAN Utilities) |


### 3.4 Applications (APP) (48 packages)

*Built-in user applications, phone dialer, messaging, camera, photos, calendar, browser UI, and personal management tools.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.sf.app.IM](../repos/oss.FCL.sf.app.IM) | `im`<br>*Im* | `/sf/app/IM` | — |
| [oss.FCL.sf.app.JRT](../repos/oss.FCL.sf.app.JRT) | `jrt`<br>*Java Runtime* | `/sf/app/JRT` | jrt_plat (JRT Platform Interfaces), build_nativejava (Build Native Java), javacommons (Java Commons), javaruntimes (Java Runtimes) *(+4 more)* |
| [oss.FCL.sf.app.browserui](../repos/oss.FCL.sf.app.browserui) | `browserui`<br>*Browser UI* | `/sf/app/browserui` | browserui_info (Browser UI Info) |
| [oss.FCL.sf.app.calendarwidget](../repos/oss.FCL.sf.app.calendarwidget) | `calendarwidget`<br>*Calendar Widget* | `/sf/app/calendarwidget` | calendarwidget_info (Calendar Widget Info), calendarwidgetinstaller (Calendar Widget Installer), calendarwidgetplugin (Calendar Widget Plugin) |
| [oss.FCL.sf.app.camera](../repos/oss.FCL.sf.app.camera) | `camera`<br>*Camera Apps* | `/sf/app/camera` | camerauis (Camera UIs), camera_info (Camera Application Info) |
| [oss.FCL.sf.app.commonemail](../repos/oss.FCL.sf.app.commonemail) | `commonemail`<br>*Email Apps* | `/sf/app/commonemail` | email_plat (Email Apps Platform Interfaces), emailservices (Email Services), ipsservices (IMAP/POP/SMTP Services), emailuis (Email UIs) *(+1 more)* |
| [oss.FCL.sf.app.conntools](../repos/oss.FCL.sf.app.conntools) | `conntools`<br>*Connectivity Tools* | `/sf/app/conntools` | nettools (Net Tools), emulatorlan (Emulator LAN) |
| [oss.FCL.sf.app.contacts](../repos/oss.FCL.sf.app.contacts) | `contacts`<br>*Contacts Apps* | `/sf/app/contacts` | contacts_plat (Contacts Apps Platform Interfaces), presencecache (Presence Cache), phonebookengines (Phonebook Engines), phonebookui (Phonebook UI) *(+3 more)* |
| [oss.FCL.sf.app.contentcontrol](../repos/oss.FCL.sf.app.contentcontrol) | `contentcontrol`<br>*Content Control Daemons* | `/sf/app/contentcontrol` | contentctrl_plat (Content Control Daemons Platforn Interfaces), connectivitymodules (Connectivity Modules), dsdcmoadapter (Data Sync DCMO Adapter), omads (OMA Data Sync) |
| [oss.FCL.sf.app.conversations](../repos/oss.FCL.sf.app.conversations) | `conversations`<br>*Conversation Apps* | `/sf/app/conversations` | uiservicetabsettings (UI Service Tab Settings), imstutils (IM Service Tab Utils), uiservicetab (UI Service Tab), servicewidget (Service Widget) *(+1 more)* |
| [oss.FCL.sf.app.devicecontrol](../repos/oss.FCL.sf.app.devicecontrol) | `devicecontrol`<br>*Device Control Daemons* | `/sf/app/devicecontrol` | devicemgmtdialogsplugin (Device Management Dialogs Plugin), devicemgmtindicatorsplugin (Device Management Indicators Plugin), deviceupdatesui (Device Updates UI), clientprovisioning (Client Provisioning) *(+4 more)* |
| [oss.FCL.sf.app.dictionary](../repos/oss.FCL.sf.app.dictionary) | `dictionary`<br>*Dictionary* | `/sf/app/dictionary` | — |
| [oss.FCL.sf.app.files](../repos/oss.FCL.sf.app.files) | `files`<br>*File Manager Apps* | `/sf/app/files` | files_plat (File Manager) |
| [oss.FCL.sf.app.firsttimeuse](../repos/oss.FCL.sf.app.firsttimeuse) | `firsttimeuse`<br>*Firsttimeuse* | `/sf/app/firsttimeuse` | ftuapplication, fturuntimeservices, inc, rom *(+5 more)* |
| [oss.FCL.sf.app.graphicsuis](../repos/oss.FCL.sf.app.graphicsuis) | `graphicsuis`<br>*Graphicsuis* | `/sf/app/graphicsuis` | — |
| [oss.FCL.sf.app.helps](../repos/oss.FCL.sf.app.helps) | `helps`<br>*Help Apps* | `/sf/app/helps` | userguide (User Guide) |
| [oss.FCL.sf.app.homescreen](../repos/oss.FCL.sf.app.homescreen) | `homescreen`<br>*Home Screen Apps* | `/sf/app/homescreen` | homescreen_test (Home Screen Test), homescreenapp (Home Screen Application), screensaver (Screen Saver) |
| [oss.FCL.sf.app.homescreentools](../repos/oss.FCL.sf.app.homescreentools) | `homescreentools`<br>*Homescreentools* | `/sf/app/homescreentools` | — |
| [oss.FCL.sf.app.imgeditor](../repos/oss.FCL.sf.app.imgeditor) | `imgeditor`<br>*Image Editor Apps* | `/sf/app/imgeditor` | imageeditor (Image Editor UI), imageeditorengine (Image Editor Engine), imgeditor_info (Image Editor Apps Info) |
| [oss.FCL.sf.app.internetradio](../repos/oss.FCL.sf.app.internetradio) | `internetradio`<br>*Internet Radio Apps* | `/sf/app/internetradio` | internetradio2_0 (Internet Radio 2.0), presetserver (Preset Server), qtinternetradio (Qt Internet Radio) |
| [oss.FCL.sf.app.iptelephony](../repos/oss.FCL.sf.app.iptelephony) | `iptelephony`<br>*Iptelephony* | `/sf/app/iptelephony` | — |
| [oss.FCL.sf.app.location](../repos/oss.FCL.sf.app.location) | `location`<br>*Location Apps* | `/sf/app/location` | location_plat (Location Apps Platform Interfaces), locationpickerservice (Location Picker Service), locationdataharvester (Location Data Harvester) |
| [oss.FCL.sf.app.messaging](../repos/oss.FCL.sf.app.messaging) | `messaging`<br>*Messaging* | `/sf/app/messaging` | email, group, messagingappbase, mmsengine *(+4 more)* |
| [oss.FCL.sf.app.mmsharinguis](../repos/oss.FCL.sf.app.mmsharinguis) | `mmsharinguis`<br>*Multimedia Sharing UIs* | `/sf/app/mmsharinguis` | mmsharinguis_plat (Multimedia Sharing UIs Platform Interfaces), mmsharing (Multimedia Sharing), mmshplugins (Multimedia Sharing Plugins), mmsharinguis_info (Multimedia Sharing UIs Info) |
| [oss.FCL.sf.app.musicplayer](../repos/oss.FCL.sf.app.musicplayer) | `musicplayer`<br>*Music Player Apps* | `/sf/app/musicplayer` | mpdata  (Music Player Data), mpengine  (Music Player Engine), musicplayer_utilities  (Music Player Utilities), musicservices  (Music Services) *(+4 more)* |
| [oss.FCL.sf.app.organizer](../repos/oss.FCL.sf.app.organizer) | `organizer`<br>*Organizer Application Suite* | `/sf/app/organizer` | organizer_pub (Organizer Application Suite Public Interfaces), organizer_plat (Organizer Application Suite Platform Interfaces), agendainterface (Agenda Interface), calendarui (Calendar UI) *(+7 more)* |
| [oss.FCL.sf.app.phone](../repos/oss.FCL.sf.app.phone) | `phone`<br>*Phone Apps* | `/sf/app/phone` | phoneapp (Phone Application), phoneengine (Phone Engine), phoneuis (Phone UIs), phone_plat (Phone Apps Platform Interfaces) *(+2 more)* |
| [oss.FCL.sf.app.photos](../repos/oss.FCL.sf.app.photos) | `photos`<br>*Photos* | `/sf/app/photos` | photos_group (Photos Group), photos_loggers (Photos Loggers), photos_commonutilities (Photos Common Utilities), photos_ui (Photos UI) *(+4 more)* |
| [oss.FCL.sf.app.podcatcher](../repos/oss.FCL.sf.app.podcatcher) | `podcatcher`<br>*Podcatcher* | `/sf/app/podcatcher` | application, engine, group, tsrc |
| [oss.FCL.sf.app.printing](../repos/oss.FCL.sf.app.printing) | `printing`<br>*Printing* | `/sf/app/printing` | DirectPrint, group, ImagePrint |
| [oss.FCL.sf.app.profile](../repos/oss.FCL.sf.app.profile) | `profile`<br>*Profile* | `/sf/app/profile` | — |
| [oss.FCL.sf.app.profileswidgetplugin](../repos/oss.FCL.sf.app.profileswidgetplugin) | `profileswidgetplugin`<br>*Profiles Widget* | `/sf/app/profileswidgetplugin` | profileswidgetplugin_info (Profiles Widget Info), profileswidgetplugin (Profiles Widget Plugin) |
| [oss.FCL.sf.app.radio](../repos/oss.FCL.sf.app.radio) | `radio`<br>*Radio Apps* | `/sf/app/radio` | radioengine (Radio Engine), radioapp (Radio App), radiohswidget (Radio Homescreen Widget), radiopresetstorage_tsrc (vado.radiopresetstorage_qt.tsrc) *(+1 more)* |
| [oss.FCL.sf.app.recents](../repos/oss.FCL.sf.app.recents) | `recents`<br>*Recent Events* | `/sf/app/recents` | recents_test (Recents Unit Tests), recents_plat (Recent Events Platform Interfaces), logsui (Logs UI) |
| [oss.FCL.sf.app.rndtools](../repos/oss.FCL.sf.app.rndtools) | `rndtools`<br>*R&D tools* | `/sf/app/rndtools` | perfapps (Performance Applications), utilityapps (Utility Applications), debugapps (Debug Applications) |
| [oss.FCL.sf.app.screensaver](../repos/oss.FCL.sf.app.screensaver) | `screensaver`<br>*Screensaver* | `/sf/app/screensaver` | — |
| [oss.FCL.sf.app.search](../repos/oss.FCL.sf.app.search) | `search`<br>*Search Apps* | `/sf/app/search` | search_info (Search Info), search_plat (Search Platform Interfaces), onlinesearchproviders (Online Search Providers), search_browserplugin (Search Browser Plugins) *(+2 more)* |
| [oss.FCL.sf.app.settingsuis](../repos/oss.FCL.sf.app.settingsuis) | `settingsuis`<br>*Settings UIs* | `/sf/app/settingsuis` | controlpanelplugins (Control Panel Plugins), controlpanelui (Control Panel UI) |
| [oss.FCL.sf.app.silentwidgetplugin](../repos/oss.FCL.sf.app.silentwidgetplugin) | `silentwidgetplugin`<br>*Silent Widget* | `/sf/app/silentwidgetplugin` | silentwidgetplugin_info (Silent Widget Info), silentwidgetplugin (Silent Widget Plugin) |
| [oss.FCL.sf.app.speechsrv](../repos/oss.FCL.sf.app.speechsrv) | `speechsrv`<br>*Speechsrv* | `/sf/app/speechsrv` | — |
| [oss.FCL.sf.app.techview](../repos/oss.FCL.sf.app.techview) | `techview`<br>*Techview* | `/sf/app/techview` | — |
| [oss.FCL.sf.app.testtools](../repos/oss.FCL.sf.app.testtools) | `testtools`<br>*Test Tools* | `/sf/app/testtools` | testconnuis (Test Connectivity UIs), testfwuis (Test Framework UIs) |
| [oss.FCL.sf.app.utils](../repos/oss.FCL.sf.app.utils) | `utils`<br>*Utils* | `/sf/app/utils` | — |
| [oss.FCL.sf.app.videoeditor](../repos/oss.FCL.sf.app.videoeditor) | `videoeditor`<br>*Videoeditor* | `/sf/app/videoeditor` | — |
| [oss.FCL.sf.app.videoplayer](../repos/oss.FCL.sf.app.videoplayer) | `videoplayer`<br>*Video Player Apps* | `/sf/app/videoplayer` | videoplayer_plat (Video Player Apps Platform Interfaces), videofeeds (Video Feeds), videocollection (Video Collection), mediasettings (Media Settings) *(+3 more)* |
| [oss.FCL.sf.app.videotelephony](../repos/oss.FCL.sf.app.videotelephony) | `videotelephony`<br>*Video Telephony Apps* | `/sf/app/videotelephony` | videotelephony_plat (VT Apps Platform Interfaces), vtengines (Video Telephony Engines), vtuis (Video Telephony UIs), vtprotocolplugins (VT Protocol Plugins) *(+1 more)* |
| [oss.FCL.sf.app.voicerec](../repos/oss.FCL.sf.app.voicerec) | `voicerec`<br>*Voicerec* | `/sf/app/voicerec` | — |
| [oss.FCL.sf.app.webuis](../repos/oss.FCL.sf.app.webuis) | `webuis`<br>*Web UI* | `/sf/app/webuis` | webuis_info (Web UI) |


### 3.5 Development Tools & Infrastructure (46 packages)

*Foundation Build Framework (FBF), Carbide.c++ IDE, build compilers, static/dynamic analysis, and test suites.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.sf.tools.buildplatforms](../repos/oss.FCL.sf.tools.buildplatforms) | `buildplatforms`<br>*Buildplatforms* | `/sf/tools/buildplatforms` | build |
| [oss.FCL.sf.tools.homescreentools](../repos/oss.FCL.sf.tools.homescreentools) | `homescreentools`<br>*Homescreentools* | `/sf/tools/homescreentools` | — |
| [oss.FCL.sf.tools.platformtools](../repos/oss.FCL.sf.tools.platformtools) | `platformtools`<br>*Platform Tools* | `/sf/mw/platformtools` | gfxconversion (Graphics Conversion) |
| [oss.FCL.sf.tools.rndtools](../repos/oss.FCL.sf.tools.rndtools) | `rndtools`<br>*R&D tools* | `/sf/app/rndtools` | creator (Creator), filebrowser (File Browser), launcher (Launcher), screengrabber (Screen Grabber) *(+5 more)* |
| [oss.FCL.sftools.ana.compatanaapps](../repos/oss.FCL.sftools.ana.compatanaapps) | `compatanaapps`<br>*Compatanaapps* | `/sftools/ana/compatanaapps` | apicompatanaapps |
| [oss.FCL.sftools.ana.compatanamdw](../repos/oss.FCL.sftools.ana.compatanamdw) | `compatanamdw`<br>*Compatanamdw* | `/sftools/ana/compatanamdw` | apicompatanamdw |
| [oss.FCL.sftools.ana.dynaanaapps](../repos/oss.FCL.sftools.ana.dynaanaapps) | `dynaanaapps`<br>*Dynaanaapps* | `/sftools/ana/dynaanaapps` | crashanalysis, sysperfana, trace |
| [oss.FCL.sftools.ana.dynaanactrlandcptr](../repos/oss.FCL.sftools.ana.dynaanactrlandcptr) | `dynaanactrlandcptr`<br>*Dynaanactrlandcptr* | `/sftools/ana/dynaanactrlandcptr` | — |
| [oss.FCL.sftools.ana.dynaanamdw.crashmdw](../repos/oss.FCL.sftools.ana.dynaanamdw.crashmdw) | `crashmdw`<br>*Crashmdw* | `/sftools/ana/dynaanamdw/crashmdw` | crashanalysercmd |
| [oss.FCL.sftools.ana.staticanaapps](../repos/oss.FCL.sftools.ana.staticanaapps) | `staticanaapps`<br>*Staticanaapps* | `/sftools/ana/staticanaapps` | srcanaapps |
| [oss.FCL.sftools.ana.staticanamdw](../repos/oss.FCL.sftools.ana.staticanamdw) | `staticanamdw`<br>*Staticanamdw* | `/sftools/ana/staticanamdw` | srcanamdw |
| [oss.FCL.sftools.ana.testcreationandmgmt](../repos/oss.FCL.sftools.ana.testcreationandmgmt) | `testcreationandmgmt`<br>*Testcreationandmgmt* | `/sftools/ana/testcreationandmgmt` | svsguides, testdev, testmgmt |
| [oss.FCL.sftools.ana.testexec](../repos/oss.FCL.sftools.ana.testexec) | `testexec`<br>*Testexec* | `/sftools/ana/testexec` | testexecmgmt, testtoolsconn |
| [oss.FCL.sftools.ana.testfw](../repos/oss.FCL.sftools.ana.testfw) | `testfw`<br>*Testfw* | `/sftools/ana/testfw` | testexecfw, testexecmdw |
| [oss.FCL.sftools.depl.docscontent](../repos/oss.FCL.sftools.depl.docscontent) | `docscontent`<br>*Docscontent* | `/sftools/depl/docscontent` | Adaptation, Symbian3 |
| [oss.FCL.sftools.depl.doctools](../repos/oss.FCL.sftools.depl.doctools) | `doctools`<br>*Doctools* | `/sftools/depl/doctools` | DITA-OT_CXX_Plugin, mpdot, Orb |
| [oss.FCL.sftools.depl.sdkcreationmdw.packaging](../repos/oss.FCL.sftools.depl.sdkcreationmdw.packaging) | `packaging`<br>*Packaging* | `/sftools/depl/sdkcreationmdw/packaging` | sdkcreationmw |
| [oss.FCL.sftools.depl.swconfigapps.configtools](../repos/oss.FCL.sftools.depl.swconfigapps.configtools) | `configtools`<br>*Configtools* | `/sftools/depl/swconfigapps/configtools` | carbidect, carbidev, configtool |
| [oss.FCL.sftools.depl.swconfigapps.swmgnttoolsguides](../repos/oss.FCL.sftools.depl.swconfigapps.swmgnttoolsguides) | `swmgnttoolsguides`<br>*Swmgnttoolsguides* | `/sftools/depl/swconfigapps/swmgnttoolsguides` | sysmodeltoolsguide |
| [oss.FCL.sftools.depl.swconfigapps.sysmodeltools](../repos/oss.FCL.sftools.depl.swconfigapps.sysmodeltools) | `sysmodeltools`<br>*Sysmodeltools* | `/sftools/depl/swconfigapps/sysmodeltools` | sysmodelmgr |
| [oss.FCL.sftools.depl.swconfigmdw](../repos/oss.FCL.sftools.depl.swconfigmdw) | `swconfigmdw`<br>*Swconfigmdw* | `/sftools/depl/swconfigmdw` | configlib, configurationengine, settingsengines, sysmodellibs |
| [oss.FCL.sftools.dev.build](../repos/oss.FCL.sftools.dev.build) | `build`<br>*Build* | `/sftools/dev/build` | bintools (Binary Tools), srctools (Source Tools), e32tools (E32 Tools), buildtoolguides (Build Tool Guides) *(+3 more)* |
| [oss.FCL.sftools.dev.devicedbgsrvs](../repos/oss.FCL.sftools.dev.devicedbgsrvs) | `devicedbgsrvs`<br>*Devicedbgsrvs* | `/sftools/dev/devicedbgsrvs` | dbgagents, dbgguides, dbgsrv, genericunixprotocols *(+1 more)* |
| [oss.FCL.sftools.dev.eclipseenv.buildlayout34](../repos/oss.FCL.sftools.dev.eclipseenv.buildlayout34) | `buildlayout34`<br>*Buildlayout34* | `/sftools/dev/eclipseenv/buildlayout34` | carbidecpp20devenv |
| [oss.FCL.sftools.dev.eclipseenv.buildlayout35](../repos/oss.FCL.sftools.dev.eclipseenv.buildlayout35) | `buildlayout35`<br>*Buildlayout35* | `/sftools/dev/eclipseenv/buildlayout35` | — |
| [oss.FCL.sftools.dev.eclipseenv.carbideui](../repos/oss.FCL.sftools.dev.eclipseenv.carbideui) | `carbideui`<br>*Carbideui* | `/sftools/dev/eclipseenv/carbideui` | — |
| [oss.FCL.sftools.dev.eclipseenv.eclipse](../repos/oss.FCL.sftools.dev.eclipseenv.eclipse) | `eclipse`<br>*Eclipse* | `/sftools/dev/eclipseenv/eclipse` | cdt, dsdp, dsdp_debug, emf *(+4 more)* |
| [oss.FCL.sftools.dev.eclipseenv.wrttools](../repos/oss.FCL.sftools.dev.eclipseenv.wrttools) | `wrttools`<br>*Wrttools* | `/sftools/dev/eclipseenv/wrttools` | chrome-dev-tools-patches, documentation, features, plugins *(+1 more)* |
| [oss.FCL.sftools.dev.hostenv.compilationtoolchains](../repos/oss.FCL.sftools.dev.hostenv.compilationtoolchains) | `compilationtoolchains`<br>*Compilationtoolchains* | `/sftools/dev/hostenv/compilationtoolchains` | gcce-3.4.3 |
| [oss.FCL.sftools.dev.hostenv.cpptoolsplat](../repos/oss.FCL.sftools.dev.hostenv.cpptoolsplat) | `cpptoolsplat`<br>*Cpptoolsplat* | `/sftools/dev/hostenv/cpptoolsplat` | cpp-2.9-psion-98r2, mingw-gcc-3.4.5, stlport, symport |
| [oss.FCL.sftools.dev.hostenv.dist](../repos/oss.FCL.sftools.dev.hostenv.dist) | `dist`<br>*Dist* | `/sftools/dev/hostenv/dist` | bash-3.2.39, cygwin-1.5.25, mingw-5.1.4, unzip-5.40 *(+4 more)* |
| [oss.FCL.sftools.dev.hostenv.javatoolsplat](../repos/oss.FCL.sftools.dev.hostenv.javatoolsplat) | `javatoolsplat`<br>*Javatoolsplat* | `/sftools/dev/hostenv/javatoolsplat` | commons-cli-2.0, emma-2.0.5312, jmock-1.1.0, jmock-2.5.0 *(+7 more)* |
| [oss.FCL.sftools.dev.hostenv.makeng](../repos/oss.FCL.sftools.dev.hostenv.makeng) | `makeng`<br>*Makeng* | `/sftools/dev/hostenv/makeng` | make-3.81 |
| [oss.FCL.sftools.dev.hostenv.pythontoolsplat](../repos/oss.FCL.sftools.dev.hostenv.pythontoolsplat) | `pythontoolsplat`<br>*Pythontoolsplat* | `/sftools/dev/hostenv/pythontoolsplat` | python-2.5.2 |
| [oss.FCL.sftools.dev.ide.carbidecpp](../repos/oss.FCL.sftools.dev.ide.carbidecpp) | `carbidecpp`<br>*Carbidecpp* | `/sftools/dev/ide/carbidecpp` | automation, builder, carbidesdk, connectivity *(+6 more)* |
| [oss.FCL.sftools.dev.ide.carbidecppplugins](../repos/oss.FCL.sftools.dev.ide.carbidecppplugins) | `carbidecppplugins`<br>*Carbidecppplugins* | `/sftools/dev/ide/carbidecppplugins` | creatorextension, frameworkplugins, htiextension, imakerplugin *(+3 more)* |
| [oss.FCL.sftools.dev.ui](../repos/oss.FCL.sftools.dev.ui) | `ui`<br>*Ui* | `/sftools/dev/ui` | carbideui |
| [oss.FCL.sftools.fbf.bootstrap](../repos/oss.FCL.sftools.fbf.bootstrap) | `bootstrap`<br>*Bootstrap* | `/sftools/fbf/bootstrap` | — |
| [oss.FCL.sftools.fbf.buildmanifest](../repos/oss.FCL.sftools.fbf.buildmanifest) | `buildmanifest`<br>*Buildmanifest* | `/sftools/fbf/buildmanifest` | — |
| [oss.FCL.sftools.fbf.configs.default](../repos/oss.FCL.sftools.fbf.configs.default) | `default`<br>*Default* | `/sftools/fbf/configs/default` | common, sf-package, sf-platform, sf-tools |
| [oss.FCL.sftools.fbf.configs.pkgbuild](../repos/oss.FCL.sftools.fbf.configs.pkgbuild) | `pkgbuild`<br>*Pkgbuild* | `/sftools/fbf/configs/pkgbuild` | common, sf-package, sf-platform |
| [oss.FCL.sftools.fbf.hudson](../repos/oss.FCL.sftools.fbf.hudson) | `hudson`<br>*Hudson* | `/sftools/fbf/hudson` | DownloadKit, Download_Updates, FBF_BuildPackage, FBF_PrepareEnvironment *(+2 more)* |
| [oss.FCL.sftools.fbf.projects.packages](../repos/oss.FCL.sftools.fbf.projects.packages) | `packages`<br>*Packages* | `/sftools/fbf/projects/packages` | CompilerCompatibility, RCL_3, symbian3, symbian4 *(+2 more)* |
| [oss.FCL.sftools.fbf.projects.platforms](../repos/oss.FCL.sftools.fbf.projects.platforms) | `platforms`<br>*Platforms* | `/sftools/fbf/projects/platforms` | RCL_3, symbian3, symbian4, tip_pbc |
| [oss.FCL.sftools.fbf.projects.tools](../repos/oss.FCL.sftools.fbf.projects.tools) | `tools`<br>*Tools* | `/sftools/fbf/projects/tools` | prebuilt |
| [oss.FCL.sftools.fbf.utilities](../repos/oss.FCL.sftools.fbf.utilities) | `utilities`<br>*Utilities* | `/utilities` | bc_tools, bin, bzcsv2mw, checktools *(+13 more)* |


### 3.6 Incubator & Experimental (10 packages)

*Experimental and incubation components including Python for S3/S4, widget builder, and mobile social frameworks.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [FCL.sf.incubator.modemadaptation](./FCL.sf.incubator.modemadaptation) | `modemadaptation`<br>*Modem Adaptation Incubator* | `/sf/sf/incubator/modemadaptation` | adaptationlayer, config, connectivitylayer, doc *(+2 more)* |
| [oss.FCL.sf.incubator.freedomfighters](../repos/oss.FCL.sf.incubator.freedomfighters) | `freedomfighters`<br>*Freedomfighters* | `/sf/incubator/freedomfighters` | examples, tools |
| [oss.FCL.sf.incubator.openmar](../repos/oss.FCL.sf.incubator.openmar) | `openmar`<br>*Openmar* | `/sf/incubator/openmar` | browser, build, common, interface *(+2 more)* |
| [oss.FCL.sf.incubator.photobrowser](../repos/oss.FCL.sf.incubator.photobrowser) | `photobrowser`<br>*Photobrowser* | `/sf/incubator/photobrowser` | AppInc, AppSrc, Common, data *(+6 more)* |
| [oss.FCL.sf.incubator.python](../repos/oss.FCL.sf.incubator.python) | `python`<br>*Python for Symbian (PyS60)* | `/sf/incubator/python` | dependency_sis_files, doc, misc, src *(+1 more)* |
| [oss.FCL.sf.incubator.rcschat](../repos/oss.FCL.sf.incubator.rcschat) | `rcschat`<br>*Rcschat* | `/sf/incubator/rcschat` | commonimlib, rcsimengine |
| [oss.FCL.sf.incubator.socialmobilefw](../repos/oss.FCL.sf.incubator.socialmobilefw) | `socialmobilefw`<br>*Socialmobilefw* | `/sf/incubator/socialmobilefw` | — |
| [oss.FCL.sf.incubator.stemkit](../repos/oss.FCL.sf.incubator.stemkit) | `stemkit`<br>*Stemkit* | `/sf/incubator/stemkit` | analysis, breakdeps, commdb, eabi *(+8 more)* |
| [oss.FCL.sf.incubator.widgetbuilder](../repos/oss.FCL.sf.incubator.widgetbuilder) | `widgetbuilder`<br>*Widgetbuilder* | `/sf/incubator/widgetbuilder` | data, images, releases |
| [oss.FCL.sf.incubator.wildducks](../repos/oss.FCL.sf.incubator.wildducks) | `wildducks`<br>*Wildducks* | `/sf/incubator/wildducks` | epoc32 |


### 3.7 Examples & SDK Reference (3 packages)

*Demonstration applications, Qt reference examples, and Web Runtime (WRT) widgets.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.examples.QT](../repos/oss.FCL.examples.QT) | `qt_examples`<br>*Qt Reference Examples* | `/examples/QT` | cards, MixedView, Mywebwidget3 |
| [oss.FCL.examples.WebRT](../repos/oss.FCL.examples.WebRT) | `webrt_examples`<br>*Web Runtime (WRT) Widget Examples* | `/examples/WebRT` | Eggtimer, Orientation Wallpapers |
| [oss.FCL.examples.app.NPR](../repos/oss.FCL.examples.app.NPR) | `app_npr`<br>*NPR News Reference Application* | `/examples/app.NPR` | data, gfx, group, help *(+5 more)* |


### 3.8 Interim & Contrib (6 packages)

*External open-source contributions, QEMU host binaries, Linux build scripts, and test suites.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.FCL.interim.QEMU](../repos/oss.FCL.interim.QEMU) | `qemu`<br>*QEMU* | `/interim/QEMU` | baseport (Baseport) |
| [oss.FCL.interim.SFTest.SmokeTest](../repos/oss.FCL.interim.SFTest.SmokeTest) | `smoketest`<br>*Symbian Foundation Smoke Test Suite* | `/interim/SFTest.SmokeTest` | agenda, appinstall, apploader, browser *(+19 more)* |
| [oss.FCL.interim.SFTools.LinuxBuild](../repos/oss.FCL.interim.SFTools.LinuxBuild) | `build`<br>*Build* | `/interim/SFTools.LinuxBuild` | bintools (Binary Tools), srctools (Source Tools), e32tools (E32 Tools), buildtoolguides (Build Tool Guides) *(+3 more)* |
| [oss.FCL.interim.auxiliary_tools.AgileBrowser](../repos/oss.FCL.interim.auxiliary_tools.AgileBrowser) | `agilebrowser`<br>*Agile Browser Tool* | `/interim/auxiliary_tools.AgileBrowser` | — |
| [oss.FCL.interim.contrib.QtExamples](../repos/oss.FCL.interim.contrib.QtExamples) | `contrib_qtexamples`<br>*Contributed Qt Examples* | `/interim/contrib.QtExamples` | contactengine, ListElements, Seafood |
| [oss.FCL.interim.contrib.WidgetExamples](../repos/oss.FCL.interim.contrib.WidgetExamples) | `contrib_widgets`<br>*Contributed WRT Widgets* | `/interim/contrib.WidgetExamples` | OSCON, See09, Symbian.org, Wikipedia |


### 3.9 Public API & SHAI Reference (2 packages)

*Symbian Public API references and Symbian Hardware Abstraction Interface (SHAI) specifications.*

| Package Directory | System ID / Name | Target Mount Path (`dst`) | Collections / Subsystems |
| :--- | :--- | :--- | :--- |
| [oss.API_REF.Public_API](../repos/oss.API_REF.Public_API) | `public_api`<br>*Symbian Public API Reference* | `/api_ref/Public_API` | epoc32 |
| [oss.API_REF.SHAI](../repos/oss.API_REF.SHAI) | `shai`<br>*Symbian Hardware Abstraction Interface* | `/api_ref/SHAI` | ASSP Variant, Audio HW Control, Audio Signal Processing, Audio Telephony *(+22 more)* |


---

## 4. Build Tree Directory Mount Topology

When preparing a local Symbian build environment (e.g. on drive `M:` or `\sf`), the 216 package repositories map into the canonical Symbian Foundation hierarchy as follows:

```text
/sf
├── /adaptation                 # Hardware abstraction, BSPs, and device drivers
│   ├── /beagleboard            # Texas Instruments OMAP3530 BeagleBoard BSP
│   ├── /qemu                   # QEMU ARM virtual platform adaptation
│   ├── /naviengine.nec         # NEC NaviEngine platform adaptation
│   └── /stubs                  # Hardware driver stubs for headless builds
├── /os                         # Core operating system layer
│   ├── /kernelhwsrv            # Kernel (EKA2), user library (euser), and fileserver (f32)
│   ├── /devicesrv              # Device services, sensors, and system state manager (SSM)
│   ├── /graphics               # Window server (wserv), OpenVG, BitGDI, font rendering
│   ├── /commsfw                # Communications framework, socket server, root server
│   ├── /networkingsrv          # TCP/IP network stack and DHCP
│   ├── /cellularsrv            # Cellular telephony server (ETel) and SMS
│   ├── /bt                     # Bluetooth stack and HCI
│   ├── /usb                    # USB client stack and mass storage
│   ├── /security               # Cryptography engine, PKI, and certificate store
│   ├── /persistentdata         # DBMS, Central Repository (CentRep), and SQL engine
│   └── /ossrv                  # POSIX runtime layer (P.I.P.S.), libc, and OpenSSL
├── /mw                         # Middleware layer
│   ├── /classicui              # Avkon UI framework, dialogs, forms, skins
│   ├── /qt                     # Qt 4.6 / 4.7 for Symbian runtime
│   ├── /web                    # WebKit browser engine and web runtime
│   ├── /mmmw                   # Multimedia framework (MMF), audio/video controllers
│   └── /locationsrv            # Location-based services and GPS provider
├── /app                        # Applications layer
│   ├── /phone                  # Phone dialer and call handling UI
│   ├── /messaging              # SMS/MMS unified messaging UI
│   ├── /camera                 # Camera imaging application
│   ├── /musicplayer            # Audio playback application
│   └── /contacts               # Address book and contacts store UI
/sftools                        # Development tools and build automation
├── /fbf                        # Foundation Build Framework (bootstrap, manifests)
└── /dev                        # Compiler toolchains, Carbide.c++ IDE, and MakeNG
```

### Build Invocation Summary

- **SBSv2 (Raptor) build command**:

  ```bash
  sbs -s /sf/os/deviceplatformrelease/foundation_system/system_model/system_definition.xml -c armv5_urel
  ```

- **Per-component build command**:

  ```bash
  cd /sf/os/kernelhwsrv/kernel/eka
  bldmake bldfiles
  abld build armv5 urel
  ```
