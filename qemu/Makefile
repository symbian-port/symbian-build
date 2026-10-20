# Symbian QEMU (Syborg) - reproducible build, ROM and boot.
#
#   make -C qemu all        patches + emulator + ROM + smoke test
#   make -C qemu run        boot the ROM interactively (serial on this terminal)
#   make -C qemu run-gui    boot the console GUI ROM over VNC on localhost:5900
#   make -C qemu run-system boot the full-system Avkon ROM over VNC
#   make -C qemu run-gui VNC_SCALE=3   increase integer framebuffer zoom
#
# See docs/qemu.md for the full description. All generated files go to ./out
# (git-ignored); sources are never modified except by `make patches`.

ROOT    := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
IMAGE   ?= symbian-build:latest
TIMEOUT ?= 20
VNC_PORT ?= 5900
VNC_SCALE ?= 2

# Run a command inside the build container with the workspace mounted.
# (-t only when attached to a terminal so `make` also works from CI/pipes.)
TTY     := $(shell [ -t 0 ] && echo -it)
DOCKER_RUN = docker run --rm $(TTY) -v $(ROOT):/workspace $(IMAGE)
DOCKER_RUN_VNC = docker run --rm $(TTY) -p 127.0.0.1:$(VNC_PORT):5900 -v $(ROOT):/workspace $(IMAGE)

.PHONY: all patches patches-check image qemu rom rom-gui rom-system run run-gui run-system test test-gui test-system latency-system shell clean distclean help

help:
	@sed -n '1,/^$$/p' $(firstword $(MAKEFILE_LIST)) | sed 's/^# \{0,1\}//'
	@echo "Targets: patches patches-check image qemu rom rom-gui rom-system run run-gui run-system test test-gui test-system latency-system shell clean distclean all"

all: patches qemu rom test

## Apply qemu/patches/* to the repos/* submodules (idempotent, host side).
patches:
	$(ROOT)/qemu/scripts/apply-patches.sh apply

patches-check:
	$(ROOT)/qemu/scripts/apply-patches.sh check

TOOLCHAIN := $(ROOT)/docker/gcce-toolchain.tar.bz2

$(TOOLCHAIN):
	@bash $(ROOT)/docker/download_toolchain.sh $(ROOT)

## Build the container image if it does not exist yet.
image: $(TOOLCHAIN)
	@docker image inspect $(IMAGE) >/dev/null 2>&1 || docker build -t $(IMAGE) $(ROOT)

## Patched QEMU 0.9.1 + libpng12 + libnvmemmory -> out/host/
qemu: image patches-check
	$(DOCKER_RUN) bash /workspace/qemu/scripts/build-qemu.sh

## EABI stubs, baseport, ROM -> out/rom/syborg.img
rom: image patches-check
	$(DOCKER_RUN) env DRT_TRACE="$(DRT_TRACE)" bash /workspace/qemu/scripts/build-rom.sh

## Build the framebuffer-console ROM -> out/rom/syborg-gui.img
rom-gui: image patches-check
	$(DOCKER_RUN) env ROM_MODE=gui DRT_TRACE="$(DRT_TRACE)" bash /workspace/qemu/scripts/build-rom.sh

## Build the reduced full-system Avkon/Qt ROM -> out/rom/syborg-system.img
## DRT_TRACE=2 restores the per-leave unwind trace (default 1 here, 2 elsewhere).
rom-system: image patches-check
	$(DOCKER_RUN) env ROM_MODE=system DRT_TRACE="$(DRT_TRACE)" bash /workspace/qemu/scripts/build-rom.sh

## Boot interactively. Extra flags: make -C qemu run QEMU_ARGS="-S -s"
run: image
	$(DOCKER_RUN) env QEMU_ARGS="$(QEMU_ARGS)" bash /workspace/qemu/scripts/run-qemu.sh

## Boot the GUI ROM and publish VNC only on 127.0.0.1:$(VNC_PORT).
run-gui: image
	@echo "VNC viewer: 127.0.0.1:$(VNC_PORT) ($(VNC_SCALE)x nearest-neighbor zoom)"
	$(DOCKER_RUN_VNC) env DISPLAY_MODE=vnc VNC_DISPLAY=:0 VNC_SCALE=$(VNC_SCALE) QEMU_ARGS="$(QEMU_ARGS)" bash /workspace/qemu/scripts/run-qemu.sh

## Boot the full-system ROM. Its writable C: drive is isolated under out/run/system/.
run-system: image
	@echo "VNC viewer: 127.0.0.1:$(VNC_PORT) ($(VNC_SCALE)x nearest-neighbor zoom)"
	$(DOCKER_RUN_VNC) env DISPLAY_MODE=system VNC_DISPLAY=:0 VNC_SCALE=$(VNC_SCALE) QEMU_ARGS="$(QEMU_ARGS)" bash /workspace/qemu/scripts/run-qemu.sh

## Headless boot for $(TIMEOUT)s and check the log for the expected milestones.
test: image
	$(DOCKER_RUN) env TIMEOUT=$(TIMEOUT) bash /workspace/qemu/scripts/smoke-test.sh

## Boot the GUI ROM and verify VNC framebuffer and keyboard input.
test-gui: image
	$(DOCKER_RUN) env TIMEOUT=$(TIMEOUT) VNC_SCALE=$(VNC_SCALE) bash /workspace/qemu/scripts/gui-smoke-test.sh

## Cold-boot the full system and launch, check and exit every application through VNC.
## TIMEOUT applies to each boot, and to each application in the launch sequence.
test-system: TIMEOUT = 180
test-system: image
	$(DOCKER_RUN) env TIMEOUT=$(TIMEOUT) VNC_SCALE=$(VNC_SCALE) bash /workspace/qemu/scripts/system-smoke-test.sh

## Cold-boot the full system and measure input-to-redraw latency over VNC.
## Results: out/run/latency/$(LABEL).json; PROFILE=1 adds a guest PC profile.
## Compare two runs: python3 qemu/tools/system-latency.py --compare A.json B.json
latency-system: VNC_SCALE = 1
latency-system: image
	$(DOCKER_RUN) env LABEL="$(LABEL)" REPS="$(REPS)" MENU_REPS="$(MENU_REPS)" PROFILE="$(PROFILE)" \
		VNC_SCALE=$(VNC_SCALE) QEMU_GUI_REFRESH_MS="$(QEMU_GUI_REFRESH_MS)" \
		QEMU_VNC_REFRESH_MS="$(QEMU_VNC_REFRESH_MS)" bash /workspace/qemu/scripts/system-latency.sh

## Interactive shell in the build environment.
shell: image
	$(DOCKER_RUN) bash

## Remove generated output (done in the container: files there may be root-owned).
clean:
	docker run --rm -v $(ROOT):/workspace $(IMAGE) bash -c 'rm -rf /workspace/out/rom /workspace/out/run /workspace/out/stubs'
	@rm -f $(ROOT)/os $(ROOT)/adaptation $(ROOT)/sftools

distclean:
	docker run --rm -v $(ROOT):/workspace $(IMAGE) bash -c 'rm -rf /workspace/out'
	@rm -f $(ROOT)/os $(ROOT)/adaptation $(ROOT)/sftools
