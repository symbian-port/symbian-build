# Symbian OS Networking on QEMU EKA2 (Syborg)

This document describes the networking subsystem, configuration, and end-to-end HTTP integration on the **Symbian OS EKA2 Syborg platform** under QEMU 0.9.1. It covers the full protocol stack from virtual hardware emulation (VirtIO-Net / SLIRP) through the kernel drivers, Root Server, Comms Framework (CommsFW / ESOCK), TCP/IP stack, CommsDat configuration, and the Qt Mobility **WeatherInfo** application.

---

## 1. Subsystem Status

| Subsystem / Metric | Status | Implementation Details |
| :--- | :--- | :--- |
| **QEMU Network Emulation** | Working | User-mode SLIRP (`192.168.0.0/24`) with guest static IP (`192.168.0.3`) and host gateway (`192.168.0.1`). No host root privileges or TAP interfaces required. |
| **VirtIO-Net Device** | Working | Syborg VirtIO transport (`syborg,virtio-net` @ `0xc000c000`, IRQ 9) attached to QEMU user VLAN. Safe buffer handling prevents emulator termination on full MTU frames. |
| **Ethernet Baseport PDD/LDD** | Working | `_syborg_ethernet.pdd` and `enet.ldd` loaded at boot. Sized to 1536 bytes to accommodate full 1514-byte Ethernet frames with dynamic packet length reporting. |
| **Comms Infrastructure** | Working | Root Server (`c32exe.exe`), Comms Configurator (`c32start.exe`), and Sockets Server (`esocksvr.dll`) active with multi-thread worker configuration (`c32start.ini`, `esock.cmi`). |
| **TCP/IP Protocol Stack** | Working | Dual-stack TCP/IPv4/v6 PRT (`tcpip6.prt`), `inhook6.dll`, `insock.dll`, and `iptransport.dll` initialized via `ip.tcpip.esk`. |
| **Network Interface & Agent** | Working | Link layer drivers `ethint.nif`, `ether802.dll`, packet driver `etherpkt.drv`, and connection agent `nullagt.agt` loaded dynamically by NIFMAN. |
| **CommsDat / CenRep Schema** | Working | Central Repository CommsDat store (`private/10202be9/cccccc00.cre`) configured for Syborg Ethernet. Runtime fallback resolves legacy CED missing `TierImplUid` (`0x10281DD8`). |
| **Qt Mobility Weather Demo** | Working | Qt 4.7 / Qt Mobility `weatherinfo.exe` establishes `RSocketServ`/`RConnection`, queries `http://192.168.0.1:8080/weather`, parses XML, and renders forecast graphics. |
| **Automated Verification** | Working | `make -C qemu test-system` boots the system, launches `weatherinfo`, verifies live HTTP retrieval (`[WEATHERINFO] READY online=1`), and tests menu interactions. |

---

## 2. End-to-End Architecture

```mermaid
flowchart TD
    subgraph Host ["Linux Host / Build Container"]
        WSRV["Host Weather Server\n(qemu/tools/weather-server.py)\n127.0.0.1:8080 / 192.168.0.1:8080"]
        QEMU["QEMU 0.9.1 (syborg)\nSLIRP Network Engine\nSubnet: 192.168.0.0/24\nGateway / Alias: 192.168.0.1"]
        WSRV <-->|Loopback TCP Socket| QEMU
    end

    subgraph Hardware ["Virtual Hardware (QEMU Emulated)"]
        VNET["Syborg VirtIO-Net Peripheral\nMMIO: 0xc000c000 | IRQ: 9\nDescriptor Ring Buffers"]
        QEMU <-->|MMIO / Virtqueue| VNET
    end

    subgraph GuestKernel ["Symbian Kernel Space (Privileged)"]
        PDD["Syborg Ethernet PDD\n(_syborg_ethernet.pdd)\nPayload Buffer: 1536B"]
        LDD["Ethernet LDD\n(enet.ldd)\nRBusLogicalChannel"]
        VNET <-->|Interrupt / DMA| PDD
        PDD <--> LDD
    end

    subgraph GuestComms ["Symbian Comms Infrastructure (CommsFW)"]
        ROOT["Root Server & Configurator\n(c32exe.exe / c32start.exe)"]
        ESOCK["Sockets Server\n(esocksvr.dll / procroot.dll)"]
        CDB["CommsDat Central Repository\n(private/10202be9/cccccc00.cre)\nIAP: Syborg Ethernet Static IP"]
        NIF["Link Layer & NIFMAN\n(ethint.nif, ether802.dll, etherpkt.drv)"]
        AGT["Connection Agent\n(nullagt.agt / agentpr.dll)"]
        TCPIP["TCP/IP Protocol Stack\n(tcpip6.prt / inhook6.dll / iptransport.dll)"]

        LDD <--> NIF
        NIF <--> TCPIP
        AGT <--> NIF
        CDB -.-> ESOCK
        ROOT --> ESOCK
        TCPIP <--> ESOCK
    end

    subgraph GuestApp ["User Space Applications"]
        QTNET["Qt Network & Sockets Layer\n(QtNetwork.dll / esock.dll / insock.dll)"]
        APP["Qt Mobility WeatherInfo\n(weatherinfo.exe)\nOnline Google Weather XML Parser"]
        
        ESOCK <--> QTNET
        QTNET <--> APP
    end
```

---

## 3. Host Network Emulation (QEMU SLIRP)

### Zero-Privilege Design

Symbian networking in this repository uses QEMU's built-in **SLIRP user-mode network stack**. Unlike TUN/TAP network setups:
- No host `root` or `sudo` permissions are required.
- No virtual bridges (`br0`) or routing tables need to be created on the development machine.
- Works deterministically inside unprivileged Docker containers and CI environments.
- Guest TCP/UDP connections are transparently translated to host user-space sockets by SLIRP.

### Addressing and Subnet Topology

The network layout matches the Syborg CommDb configuration built into the Symbian ROM:

| Role | IP Address | Subnet Mask | Description |
| :--- | :--- | :--- | :--- |
| **Network Subnet** | `192.168.0.0` | `255.255.255.0` (`/24`) | QEMU virtual local network. |
| **Host Gateway / Alias** | `192.168.0.1` | `255.255.255.0` | Host alias (`CTL_ALIAS`). Accessible by guest as default route. |
| **DNS Server** | `192.168.0.1` | `255.255.255.0` | SLIRP DNS proxy forwarding to host's `/etc/resolv.conf`. |
| **Syborg Guest OS** | `192.168.0.3` | `255.255.255.0` | Static IP assigned to guest interface in `cccccc00.cre`. |
| **Mock Weather Server** | `192.168.0.1:8080` | — | HTTP daemon running on host, reached over gateway IP. |

### QEMU SLIRP Patch (`0014-qemu-slirp-syborg-network.patch`)

The vanilla QEMU 0.9.1 SLIRP implementation defaults to `10.0.2.0/24`. The patch updates `symbian-qemu-0.9.1-12/qemu-symbian-svp`:

1. **Subnet Definitions (`slirp/ctl.h`):**
   ```c
   #define CTL_CMD     0
   #define CTL_ALIAS   1
   #define CTL_DNS     2
   #define CTL_EXEC    3

   #define CTL_SPECIAL "192.168.0.0"
   #define CTL_LOCAL   "192.168.0.3"
   ```

2. **Alias and DNS Redirection (`slirp/socket.c`):**
   ```c
   if ((so->so_faddr.s_addr & htonl(0xffffff00)) == special_addr.s_addr) {
       /* It's an alias */
       if ((ntohl(so->so_faddr.s_addr) & 0xff) == CTL_DNS || ntohs(so->so_fport) == 53) {
           addr.sin_addr = dns_addr;
       } else {
           addr.sin_addr = loopback_addr;
       }
   }
   ```
   All connections to `192.168.0.1` on non-DNS ports (such as HTTP port 8080) automatically loop back to the host machine's loopback interface (`127.0.0.1`).

3. **VirtIO Net Creation (`hw/syborg_virtio.c`):**
   Attaches the Syborg VirtIO peripheral to the default QEMU network client interface (`nd_table[0]`).

4. **VirtIO Packet Truncation Protection (`hw/virtio-net.c`):**
   When receiving incoming TCP packets, vanilla QEMU executed `exit(1)` if a frame exceeded the guest buffer descriptor length. The patch changes this to `break;`, avoiding emulator crashes if packet boundaries exceed allocated descriptors.

---

## 4. Ethernet Baseport Driver (`_syborg_ethernet.pdd`)

The Syborg platform includes a physical device driver (PDD) interfacing Symbian's logical device driver (`enet.ldd`) with the VirtIO network hardware.

### The 1500-Byte Payload Bug & Resolution

Standard Ethernet frames with maximum transmission unit (MTU) 1500 have an on-the-wire length of **1514 bytes**:
- 14 bytes: Ethernet header (6-byte destination MAC + 6-byte source MAC + 2-byte EtherType)
- 1500 bytes: IP payload (IP header + TCP header + data)
- (4 bytes FCS frame check sequence, typically handled by hardware)

In the original CodeSourcery driver (`baseport/syborg/ethernet/pdd/ethernet_device.h`):
```c
// BUGGY: 1500 bytes is not enough for an Ethernet frame with header!
#define ETHERNET_PAYLOAD_SIZE 1500
```
When QEMU's SLIRP stack delivered a full-sized 1514-byte TCP packet from the HTTP weather server, QEMU wrote 1500 bytes into the VirtIO RX descriptor, found 14 bytes remaining without mergeable buffer support, emitted `virtio-net truncating packet`, and terminated.

### Solution

In `qemu/patches/oss.FCL.sf.adapt.Qemu/0014-qemu-slirp-syborg-network.patch`:

1. **Buffer Size Adjusted to 1536 Bytes:**
   ```c
   #define ETHERNET_PAYLOAD_SIZE 1536
   ```
   This safely fits standard 1514-byte and 802.1Q tagged 1518-byte frames while staying within the allocated buffer array `TBuf8<KMaxEthernetPacket + 32>` (1550 bytes).

2. **Accurate Frame Length Reporting:**
   In `EthernetDevice::ReceiveFrame` (`ethernet_device.cpp`), the exact received length is extracted from the VirtIO used ring rather than assuming a static size:
   ```cpp
   TInt slot = (rx_last_used - 1) & (rx_ring_size - 1);
   TInt frameLen = iRxUsed->ring[slot].len - sizeof(rx_header);
   if (frameLen <= 0 || frameLen > ETHERNET_PAYLOAD_SIZE)
   {
       frameLen = ETHERNET_PAYLOAD_SIZE;
   }
   aBuffer.Copy(iRxBuffer.Ptr(), frameLen);
   AddRx();
   ```

---

## 5. Comms Architecture & CommsDat Schema Fallback

Symbian OS Comms Architecture (TB9.2 / Symbian^3) uses a node-based three-tier state machine architecture:
- **Tier 1 (Application/Tier Level):** Managed by Tier Managers (`TIpTierManager`, UID `0x10281DD8`).
- **Tier 2 (Meta Connection Provider / MCpr Level):** Manages connection life cycle (`IpMCpr`, UID `0x10281DD9`).
- **Tier 3 (Connection Provider / Cpr Level):** Manages flow and data monitoring (`IpCpr`, `IpSubCpr`).

```mermaid
graph LR
    APP["RConnection::Start"] --> TM["IpTierManager\n(UID: 0x10281DD8)"]
    TM --> MCPR["IpMetaConnectionProvider\n(UID: 0x10281DD9)"]
    MCPR --> CPR["IpConnectionProvider\n(ethint.nif / nullagt)"]
    CPR --> SUBCPR["IpSubConnectionProvider\n(tcpip6.prt flow)"]
```

### The `KErrArgument` (`-6`) Root Cause

When starting a connection via `RConnection::Start()`, ESOCK loads the corresponding Tier Record from CommsDat via `TierManagerUtils::LoadTierRecordL(aTierId, aSession)`:
```cpp
tierRec->iTierImplUid
```
In mid-2009 Symbian OS, the precompiled CommsDat generator utility (`cedv9_5`) was released before `TierImplUid` was introduced into `CCDTierRecord`. Consequently:
1. `ced` ignored the `TierImplUid` attribute in configuration files (`meshpreface1.cfg`, `ethernetced.xml`).
2. The generated binary database (`cccccc00.cre`) had `iTierImplUid = 0x00000000`.
3. When `esocksvr` attempted to instantiate the factory via `REComSession::CreateImplementationL(TUid::Uid(0x00000000), ...)` inside `CMetaConnectionProviderFactoryBase::DoPostCreationL`, ECOM rejected UID 0 with `KErrArgument` (`-6`).
4. `RConnection::Start` failed and left with error `-6`.

### The Runtime Fallback Resolution

To allow standard precompiled CED tooling to work seamlessly with modern Symbian^3 ESOCK runtimes, fallback logic was added in `qemu/patches/oss.FCL.sf.os.commsfw/0003-comms-networking-fixes.patch`:

1. **`ss_tiermanagerutils.cpp` (`TierManagerUtils::LoadTierRecordL`):**
   ```cpp
   if (tierRec->iTierImplUid == 0)
   {
       if (aTierId == KAfInet) // Tier 2048 (0x0800)
       {
           tierRec->iTierImplUid = 0x10281DD8; // CIpTierManagerFactory
       }
       else
       {
           tierRec->iTierImplUid = aTierId.iUid;
       }
   }
   ```

2. **`ss_metaconnprov.cpp` (`CMetaConnectionProviderFactoryBase::DoPostCreationL`):**
   ```cpp
   if (tempQuery.iTierImplUid.iUid == 0 || tempQuery.iTierImplUid.iUid == 2048)
   {
       tempQuery.iTierImplUid = TUid::Uid(0x10281DD8);
   }
   ```

3. **`simpleselectorbase.cpp` (`ASimpleSelectorBase::FindOrCreateProviderL`):**
   ```cpp
   if (tierImplUid.iUid == 0 || tierImplUid.iUid == 2048)
   {
       tierImplUid = TUid::Uid(0x10281DD8);
   }
   ```

With this fallback, IP networking requests immediately bind to `CIpTierManagerFactory`, bringing up the IP connection without errors.

---

## 6. CommsDat Database Configuration

The CommsDat repository (`cccccc00.cre`) stored in `private/10202be9/` defines the network interfaces, bearer types, IP parameters, and connection rules.

### Key Table Records

In `repos/oss.FCL.sf.incubator.stemkit/commdb/ethernetced.xml` (patched via `0007-syborg-ethernet-commdb.patch`):

1. **LAN Bearer (`LANBearerTable`):**
   - **`IfName`**: `ethint`
   - **`LDDFilename`**: `enet`
   - **`LDDName`**: `Ethernet` (corrected from `=Ethernet` syntax error)
   - **`PDDFilename`**: `ethernet`
   - **`PDDName`**: `Ethernet.Syborg`
   - **`PacketDriverName`**: `EtherPkt.drv`
   - **`Agent`**: `nullagt.agt`

2. **LAN Service (`LANServiceTable`):**
   - **`IpAddr`**: `192.168.0.3`
   - **`IpNetMask`**: `255.255.255.0`
   - **`IpGateway`**: `192.168.0.1`
   - **`IpNameServer1`**: `192.168.0.1`
   - **`IpAddrFromServer`**: `FALSE` (Static IP)

3. **Internet Access Point (`IAPTable`):**
   - **`IAP Name`**: `IAP.Syborg Ethernet - Static IP`
   - **`IAP Id`**: `1`
   - **`BearerType`**: `LANBearer`
   - **`ServiceType`**: `LANService`

4. **Connection Preferences (`ConnectionPreferencesTable`):**
   - Configured with `Ranking = 1`, `BearerSet = LAN`, and `DialogPref = DONOTPROMPT`. This ensures applications calling `RConnection::Start()` connect immediately without triggering an interactive network selection dialog.

---

## 7. Qt Mobility WeatherInfo Demo & Host Service

### Host Weather Daemon (`qemu/tools/weather-server.py`)

The Google Weather API (`http://www.google.com/ig/api`) originally queried by `WeatherInfo` was shut down in 2013. To provide hermetic, deterministic testing, a standalone Python 3 HTTP daemon runs on the host gateway (`192.168.0.1:8080`):

```python
# Starts automatically during system smoke test
python3 qemu/tools/weather-server.py --host 0.0.0.0 --port 8080
```

#### Features:
- Zero external dependencies (`http.server`, `urllib`).
- Implements the exact XML schema expected by Qt Mobility `WeatherInfo`:
  ```xml
  <?xml version="1.0" encoding="utf-8"?>
  <xml_api_reply version="1">
    <weather module_id="0" tab_id="0">
      <forecast_information>
        <city data="Helsinki"/>
        <unit_system data="SI"/>
      </forecast_information>
      <current_conditions>
        <condition data="Partly Cloudy"/>
        <temp_c data="10"/>
        <temp_f data="50"/>
        <humidity data="Humidity: 75%"/>
        <icon data="/ig/images/weather/partly_cloudy.gif"/>
        <wind_condition data="Wind: NW at 5 mph"/>
      </current_conditions>
      <forecast_conditions>
        <day_of_week data="Mon"/>
        <low data="6"/>
        <high data="12"/>
        <icon data="/ig/images/weather/mostly_sunny.gif"/>
        <condition data="Mostly Sunny"/>
      </forecast_conditions>
      ...
    </weather>
  </xml_api_reply>
  ```
- Pre-populated forecasts for Helsinki, Berlin, Brisbane, Oslo, San Diego, and Syborg.
- Emits structured log markers:
  ```
  [WEATHER_SERVER] GET /weather?weather=Helsinki -> 200 OK (city='Helsinki', temp=10C)
  ```

### Guest Client Application (`weatherinfo.exe`)

Patched in `qemu/patches/oss.FCL.sf.mw.qtmobility/0001-syborg-offline-weatherinfo.patch`:

1. **Active Connection Establishment:**
   On startup, `delayedInit()` connects to `RSocketServ` and opens `RConnection` using IAP 1 with `ECommDbDialogPrefDoNotPrompt`.

2. **Live HTTP Request:**
   Dispatches `QNetworkAccessManager::get()` to `http://192.168.0.1:8080/weather?weather=Helsinki`.

3. **Readiness Marker:**
   When the XML response payload arrives, `handleNetworkData` digests the weather conditions and logs:
   ```
   [Qt Message] [WEATHERINFO] handleNetworkData: err=0 url=http://192.168.0.1:8080/weather?weather=Helsinki
   [Qt Message] [WEATHERINFO] received 1683 bytes
   [Qt Message] [WEATHERINFO] READY online=1
   ```
   The test harness listens for this exact marker to confirm that networking and UI rendering succeeded.

---

## 8. ROM Composition & System Build Manifest

The full-system ROM image (`out/rom/syborg-system.img`) incorporates the following networking components:

### Drivers & Hardware Adapters (`qemu/rom/syborg-system.oby`)
```oby
REM Syborg VirtIO Ethernet & LDD
device[0x0b0a0001]=/epoc32/release/armv5/urel/_syborg_ethernet.pdd "sys/bin/ethernet.pdd"
device[0x0b0a0001]=/epoc32/release/armv5/urel/enet.ldd "sys/bin/enet.ldd"
```

### Comms Server, Protocols & Plugins
```oby
REM Comms RootServer procroot
file=/epoc32/release/armv5/urel/procroot.dll "sys/bin/procroot.dll"

REM NIF, Agent & Transport drivers and ECOM plugins
file=/epoc32/release/armv5/urel/nullagt.agt "sys/bin/nullagt.agt"
file=/epoc32/release/armv5/urel/agentprcore.dll "sys/bin/agentprcore.dll"
file=/epoc32/release/armv5/urel/agentpr.dll "sys/bin/agentpr.dll"
data=/epoc32/data/z/resource/plugins/agentpr.rsc "resource/plugins/agentpr.rsc"
file=/epoc32/release/armv5/urel/coreprovidersecom.dll "sys/bin/coreprovidersecom.dll"
data=/epoc32/data/z/resource/plugins/coreprovidersecom.rsc "resource/plugins/coreprovidersecom.rsc"
file=/epoc32/release/armv5/urel/ethint.nif "sys/bin/ethint.nif"
file=/epoc32/release/armv5/urel/ether802.dll "sys/bin/ether802.dll"
data=/epoc32/data/z/resource/plugins/ether802.rsc "resource/plugins/ether802.rsc"
file=/epoc32/release/armv5/urel/EtherPkt.drv "sys/bin/etherpkt.drv"
file=/epoc32/release/armv5/urel/tcpip6.prt "sys/bin/tcpip6.prt"
file=/epoc32/release/armv5/urel/etelpckt.dll "sys/bin/etelpckt.dll"
file=/epoc32/release/armv5/urel/iptransport.dll "sys/bin/iptransport.dll"
data=/epoc32/data/z/resource/plugins/iptransport.rsc "resource/plugins/iptransport.rsc"
file=/epoc32/release/armv5/urel/ipaddrinfoparams.dll "sys/bin/ipaddrinfoparams.dll"
data=/epoc32/data/z/resource/plugins/ipaddrinfoparams.rsc "resource/plugins/ipaddrinfoparams.rsc"
file=/epoc32/release/armv5/urel/subconparams.dll "sys/bin/subconparams.dll"
data=/epoc32/data/z/resource/plugins/subconparams.rsc "resource/plugins/subconparams.rsc"
```

### Build Recipe Targets (`qemu/rom/system-components.conf`)
Build targets compiled via SBSv2 / Raptor inside the container:
- `esockserver` (`ESOCK.MMP`, `ESockSvr.MMP`)
- `coreproviders` (`coreproviders.mmp`, `coreprovidersecom.mmp`)
- `simpleselectorbase`
- `nullagt` (`nullagt.mmp`)
- `ethernetnif` (`ethproto.mmp`, `ether802.mmp`, `EtherPkt.mmp`)
- `tcpipv4v6prt` (`tcpip6.mmp`)
- `iptransportlayer` (`iptransport.mmp`)

---

## 9. Verification & Testing

### Running the Automated Test Suite

To run the automated smoke test, which cold boots Syborg, launches the host weather server, starts `weatherinfo.exe`, asserts online weather reception, opens the Options menu, and verifies the 11 other GUI apps:

```bash
make -C qemu test-system
```

Expected output:
```
=== [System Smoke] cold boot: weather ===
[PASS] launched tile 11 (weatherinfo); [WEATHERINFO] READY online=1 was observed and its content rendered
[PASS] weatherinfo opened its Options menu and ran its third item
...
=== [System Smoke SUCCESS] full UI boot, 12 applications launched and exited ===
```

### Running Manually with Interactive VNC

1. In one terminal, start the host mock weather service:
   ```bash
   python3 qemu/tools/weather-server.py --host 0.0.0.0 --port 8080
   ```

2. In another terminal, boot the full-system GUI:
   ```bash
   make -C qemu run-system
   ```

3. Connect your VNC viewer to `127.0.0.1:5900`:
   ```bash
   vncviewer 127.0.0.1:5900
   ```

4. Use the arrow keys to navigate to the **Weather** tile (bottom right) and press **Enter** (or tap with the mouse pointer). The screen will load current weather for Helsinki from the host daemon. Pressing **Options** (Left Softkey) displays alternative cities (Berlin, Brisbane, Oslo, San Diego, Syborg) which fetch new forecasts on demand.

### Patch Series Hygiene

Verify that all submodule patches are clean and report `applied`:
```bash
./qemu/scripts/apply-patches.sh check
```

---

## 10. Troubleshooting & Error Codes

| Error / Symptom | Code | Root Cause | Resolution |
| :--- | :--- | :--- | :--- |
| `RConnection::Start` leave | `-6` (`KErrArgument`) | `LoadTierRecordL` read `implUid = 0` due to legacy CED omitting `TierImplUid`. | Tier fallback in `ss_tiermanagerutils.cpp` maps `KAfInet` (`2048`) to `0x10281DD8`. |
| `virtio-net truncating packet` | Emulator crash (`exit 1`) | QEMU received 1514-byte Ethernet frame into a 1500-byte descriptor buffer. | Set `ETHERNET_PAYLOAD_SIZE 1536` in `ethernet_device.h` and patched `virtio-net.c`. |
| `RConnection::Start` leave | `-18` (`KErrNotReady`) | Ethernet PDD (`ethernet.pdd`) or LDD (`enet.ldd`) missing from ROM. | Ensure `device[0x0b0a0001]=...` entries exist in `syborg-system.oby`. |
| `RConnection::Start` leave | `-33` (`KErrTimedOut`) | VirtIO net peripheral not receiving interrupts or SLIRP gateway unreachable. | Verify `-net nic,model=virtio-net -net user` in QEMU startup arguments (`run-qemu.sh`). |
| `QNetworkReply` error | `HostNotFoundError` (`2`) | Domain name lookup failed because DNS proxy not configured in SLIRP. | Use numerical IP `http://192.168.0.1:8080` or verify DNS redirect in `slirp/socket.c`. |
| `weatherinfo` hangs on `Loading...` | No response | Host HTTP daemon not running on port 8080. | Start `qemu/tools/weather-server.py --host 0.0.0.0 --port 8080`. |
