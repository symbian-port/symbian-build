# Build Symbian on modern Linux with Docker

## Quick Start

### Build and run the framebuffer console over VNC
  ```bash
  make -C qemu rom-gui
  make -C qemu run-gui
  vncviewer 127.0.0.1:5900
  ```

## Screenshots

### Application Drawer

![Application drawer](screenshots/app-drawer.png)

### Qt Demo

![Qt Demo](screenshots/qt-demo.png)

### System Information

![System Information](screenshots/system-info.png)
