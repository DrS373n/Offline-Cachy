# Offline CachyOS

An unofficial, x86-64 CachyOS live ISO builder for a **fully offline KDE Plasma
installation**, with CachyOS gaming packages and the latest NVIDIA open kernel
module available from CachyOS when the image is built. The build needs internet;
installation does not. No ISO or package binaries are committed to this repo.

## Build

On a **disposable Arch Linux or CachyOS x86-64 machine/VM** (not Ubuntu), with
at least 30 GB free disk space and 8 GB RAM (16 GB recommended):

```bash
sudo pacman -Syu --needed git acl archlinux-keyring archiso mkinitcpio-archiso squashfs-tools \
  grub syslinux edk2-shell dosfstools mtools xorriso python
git clone https://github.com/DrS373n/Offline-Cachy.git
cd Offline-Cachy
sudo ./build.sh
```

The build fetches the pinned [CachyOS live profile](https://github.com/CachyOS/CachyOS-Live-ISO)
and downloads signed package archives plus their dependency closure. It builds
an offline repository, verifies archive hashes, and outputs
`out/offline-cachyos-YYYYMMDD-x86_64.iso` and a SHA-256 file. The build also
writes `out/offline-cachyos-YYYYMMDD-packages.txt`. The upstream profile is
used as a base; the stock online Calamares installer is not used. The package
versions are whatever the configured CachyOS/Arch mirrors serve at build time;
rebuild to refresh NVIDIA or gaming packages. The `cachyos-keyring` master
fingerprint is pinned in [build.sh](build.sh); check it against CachyOS's
[official repository instructions](https://github.com/CachyOS/cachyos-repo)
before trusting a build. The default CPU ABI is generic x86-64 for compatibility;
it is not a v3/v4-optimized image.

GitHub Actions also provides a manually triggered **Build offline ISO** workflow
that uploads the ISO, checksum and package list as an artifact. The workflow
uses a privileged Arch container and `/mnt` on the GitHub runner for build space.

For a host without Arch Linux, a privileged Arch container can be used as an
alternative (the container must support loop mounts, `mount --bind`, and
`chroot`). The repository must be mounted at `/src` and the output persisted:

```bash
docker run --rm -it --privileged -v "$PWD:/src" -w /src \
  archlinux:latest bash -lc \
  'pacman -Syu --noconfirm --needed git acl archlinux-keyring archiso mkinitcpio-archiso squashfs-tools grub syslinux edk2-shell dosfstools mtools xorriso python && ./build.sh'
```

Do not use `sudo` inside that container. The build is not a no-network
operation. A USB drive of at least 16 GB (32 GB recommended) is recommended;
the ISO may exceed 8 GB. Write it to a dedicated USB with e.g. `dd`, Ventoy, or
GNOME Disks; do not select a Windows disk. Boot the USB in **UEFI** mode.

## Install

1. Back up Windows and your EFI System Partition (ESP), and create Windows
   recovery media. Suspend/disable BitLocker and turn off Windows Fast Startup
   and hibernation before modifying partitions. Use Windows Disk Management to
   shrink the Windows volume **before** booting Linux if you need free space.
2. Boot the USB in UEFI mode. Open **Install Offline CachyOS** on the KDE
   desktop (or run `sudo offline-cachy-install` in Konsole).
3. Choose **Manual partitioning** to open KDE Partition Manager. Create a Linux
   root partition (ext4 or Btrfs, at least 40 GB; 60+ GB recommended for games).
   The installer does not create partitions, format disks automatically, or
   shrink/format Windows. An existing FAT32 ESP is reused without formatting.
4. Return to the installer and select the disk/partition for `/`; select an
   existing ESP (usually the Windows ESP) to reuse. It must have at least
   64 MiB free space and must not be formatted. You can choose to format only
   the explicitly selected Linux root partition; an existing root must be empty
   if formatting is declined. No swap is required.
5. Choose the NVIDIA open driver (default) or **no proprietary NVIDIA driver**.
   The open driver supports supported Turing/RTX 20-series and newer hardware;
   older NVIDIA GPUs need a separate legacy driver and are not covered by this
   ISO. The non-NVIDIA option installs Mesa and Intel/AMD Vulkan drivers.
6. Enter hostname, username and password, then confirm the exact disk targets.
   Installation uses only the local repository. Disconnect networking or boot
   with it disabled to verify; there is no fallback to online mirrors.
7. Reboot. Windows remains the default when it was already the default. Select
   **Offline CachyOS** from the firmware's UEFI/F12 boot menu (or boot from
   `\EFI\OfflineCachy\grubx64.efi`). The Linux menu also has a Windows entry
   when Windows Boot Manager was detected. The installer never overwrites
   `EFI/BOOT/BOOTX64.EFI`, `EFI/Microsoft`, or Windows partitions. It adds a
   separate `Offline CachyOS` NVRAM entry **after** existing firmware boot
   entries, without reordering them, provided NVRAM is writable.

### Windows boot menu distinction

On UEFI systems, the firmware boot menu (also shown by `bcdedit /enum firmware`
in Windows) is distinct from the graphical Windows **OS-selection** menu shown
by `bootmgfw.efi`. This project adds a **firmware** entry, not an entry inside
the Windows BCD OS-selection menu; it does not replace, edit or redirect Windows
Boot Manager or BCD. Native UEFI Windows BCD does not provide a supported,
reliable Linux-chainload entry equivalent to a firmware entry. If you need
Linux to appear specifically in the Windows OS-selection menu, this image does
not claim to implement that; use a separately verified Windows-side chainloader
or choose the firmware entry. The Windows bootloader stays in place in either
case. BIOS/MBR Windows boot is deliberately unsupported; do not use this image
to install alongside that configuration.

## What is included

- CachyOS `linux-cachyos` kernel, CachyOS settings/hooks/keyring, KDE Plasma
  with Plasma Login Manager, Dolphin, Konsole, Kate and Firefox.
- CachyOS `cachyos-gaming-meta` and `cachyos-gaming-applications` (Steam, Wine,
  Proton-CachyOS, Lutris, Heroic, Faugus, MangoHud, Gamescope, GOverlay and
  their declared dependencies). Steam account access, store downloads, game
  installs and updates still require internet; those are not bundled.
- NVIDIA `linux-cachyos-nvidia-open`, `nvidia-utils`, `nvidia-settings` and
  `lib32-nvidia-utils` for supported hardware; Mesa/Intel/AMD Vulkan remain
  available for the non-NVIDIA option. NVIDIA is not a promise of compatibility
  with every old GPU or a promise of Secure Boot compatibility.
- NetworkManager, audio/PipeWire, firmware, UEFI/GRUB tools and offline
  dependency closure. This is not an offline copy of every Arch package or AUR.
  The installed system can use normal CachyOS/Arch mirrors after installation.

## Verify

```bash
python3 -m unittest discover -s tests -v
bash -n build.sh
sha256sum -c out/offline-cachyos-YYYYMMDD-x86_64.iso.sha256
```

For a real end-to-end check, boot the ISO in UEFI mode (QEMU/OVMF or bare metal),
disconnect networking, and install to a disposable GPT disk with a FAT32 ESP
and an ext4 root. A separate manual Windows dual-boot check is required on real
hardware: verify Windows still boots by default and `Offline CachyOS` appears
in the firmware menu. QEMU can use `-m 4096 -bios /usr/share/OVMF/OVMF_CODE.fd`;
the live desktop and offline ISO are large.

The `20270101` image was built and tested here with QEMU/OVMF, `-nic none`, a
50 GiB disposable GPT disk, and a 512 MiB FAT32 ESP. The Mesa installation
completed with 930 packages, rebooted through the `Offline CachyOS` UEFI entry,
and logged into KDE Plasma without network access. The NVIDIA package closure
was verified separately (940 packages); physical NVIDIA hardware and Windows
dual boot were not tested. The live console is available through noVNC at
`http://localhost:6080/vnc.html?autoconnect=true&resize=scale` while the VM is
running.
