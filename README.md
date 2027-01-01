# Offline CachyOS

This repository builds a CachyOS desktop ISO with offline installation and a
gaming-focused package set. It layers a small profile overlay on the CachyOS
Live ISO source at commit
[`8881bd4`](https://github.com/CachyOS/CachyOS-Live-ISO/commit/8881bd4bea1f00efdfc27152e2ad44307de808df)
(the latest source commit available when this profile was prepared).

## Build

Build on CachyOS or Arch Linux with internet access. Package versions are
resolved from the configured CachyOS and Arch repositories when the ISO is
built; the resulting installation does not need a network connection.

```sh
sudo pacman -S --needed archiso mkinitcpio-archiso git squashfs-tools grub curl
sudo ./build-offline-iso.sh
```

The completed ISO is placed in `out/`. It is larger than the standard ISO
because it includes the packages needed by the installed system.

## Installation

Boot the ISO and launch **Install CachyOS Offline** from the application menu.
The installer uses CachyOS Calamares' offline settings and installs the system
image already on the ISO; it does not refresh package databases or fetch
packages during installation.

Choose manual partitioning to control which partitions are used. For a
Windows dual-boot setup, select only the intended Linux partitions, and do not
format the existing Windows EFI System Partition. Limine is configured with a
separate CachyOS EFI directory and without installing a fallback EFI loader,
so it does not replace `EFI/BOOT/BOOTX64.EFI`.

## Included gaming packages

The ISO includes Steam, Lutris, Wine, Winetricks, Gamescope, MangoHud,
GameMode, Vulkan tools, 32-bit Vulkan support, and the CachyOS NVIDIA kernel
modules and NVIDIA userspace drivers (including 32-bit libraries). The driver
versions are those available from the repositories at ISO build time. Games
and game-platform content are not bundled.
