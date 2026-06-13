# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Realtek RTL8152/8153/8156/8157/8159 USB Ethernet driver packaged as a Synology SPK (Synology Package). Originally forked from bb-qq/r8152. The driver supports DSM 6.2 and 7.x on most NAS models released after 2017.

## Build System

This project uses Synology's `pkgscripts-ng` toolkit for cross-compilation and SPK packaging. It cannot be built with a standard host compiler — it requires the Synology kernel headers and cross-compiler for the target platform.

### Docker build (recommended)

```bash
# Build SPK for apollolake DSM 7.1 (default)
docker compose run --rm build-spk
# Output: ./output/r8152_apollolake-2.21.4-1.spk

# Build for a different platform (x86_64 platforms only)
PLATFORM=geminilake docker compose run --rm build-spk
```

The Docker pipeline downloads the Synology toolkit (~1.7GB) on first run, cached in a Docker volume for subsequent builds. No privileged mode or chroot required — it uses the container's native GCC with Synology kernel headers.

### Local module build (for testing against host kernel)

```bash
make KSRC=/lib/modules/$(uname -r)/build
```

### Makefile targets

- `make` / `make all` — builds `r8152.ko` kernel module and `spk_su` helper binary
- `make modules` — builds only the kernel module
- `make clean` — removes build artifacts
- `make install DESTDIR=<path>` — installs `r8152.ko` and `spk_su` to `<path>/r8152/`

### Cross-compilation variables (set by pkgscripts-ng)

- `KSRC` — path to Synology kernel source/headers
- `CROSS_COMPILE` — toolchain prefix (e.g., `x86_64-pc-linux-gnu-`)
- `ARCH` — target architecture (e.g., `x86_64`)

## Architecture

### Source files

- **`r8152.c`** (~40K lines) — the entire kernel module; single-file driver implementing USB Ethernet for RTL8152/8153/8156/8157/8159 chipsets
- **`compatibility.h`** — kernel version compatibility shims; provides missing macros/functions for older kernels (version-gated `#if LINUX_VERSION_CODE` blocks)
- **`spk_su.c`** — setuid helper for DSM 7; escalates to root to modify `/var/packages/r8152/conf/privilege` (changes `run-as` from `package` to `root`)

### SPK packaging structure

- **`INFO.sh`** — generates package metadata (version, arch, description, DSM version constraints); sources `pkg_util.sh` from pkgscripts-ng; also generates `conf/privilege` and `SynoBuildConf/depends` dynamically
- **`SynoBuildConf/build`** — invoked by PkgCreate to compile the module
- **`SynoBuildConf/install`** — invoked by PkgCreate to assemble the SPK (creates `package.tgz`, copies scripts/icons/conf, generates INFO, calls `pkg_make_spk`)
- **`conf/resource`** — DSM resource configuration
- **`scripts/`** — SPK lifecycle scripts:
  - `start-stop-status` — loads/unloads the kernel module via `insmod`/`rmmod`, manages network interfaces, handles USB hotplug events
  - `postinst` — elevates package privileges to root on DSM 7 (uses `spk_su`)
  - `install-udev-rules` — installs udev rules to `/usr/lib/udev/rules.d/`
  - `preinst`, `preuninst`, `postuninst`, `preupgrade`, `postupgrade` — lifecycle hooks
- **`50-usb-realtek-net.rules`** — udev rules for Realtek USB device configuration
- **`51-usb-r8152-net.rules`** — udev rules for hotplug interface management via start-stop-status

### Supported platforms

The `arch` field in INFO.sh is set dynamically via `pkg_get_platform`. Common targets: `apollolake`, `broadwell`, `geminilake`, `v1000`, `rtd1296`, `armada38x`. Each requires its own toolkit deployment and produces a platform-specific SPK.

### Version

Current version is defined in `INFO.sh` as `version="2.21.4-1"`.
