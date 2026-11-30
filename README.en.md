# radeon video driver on the 2006 iMac (32-bit EFI) — antiX Linux

[Version française](README.md)

On a 2006 iMac, Linux often boots only with `nomodeset`, which means no video
acceleration. Without it the screen stays black and the kernel reports:

```
radeon 0000:01:00.0: Invalid PCI ROM header signature
[drm:radeon_get_bios [radeon]] *ERROR* Unable to locate a BIOS ROM
radeon 0000:01:00.0: Fatal error during GPU init
```

With an EFI boot the graphics card BIOS is not available in memory.
`imac-video.sh` copies **your** card's BIOS during a legacy (BIOS mode) boot, then
adds a GRUB entry that loads it again at every boot.

The script messages are in French.

## What was tested

| Item | Configuration |
|---|---|
| Machine | iMac5,1 (Core 2 Duo, 32-bit EFI) |
| Graphics | ATI Mobility Radeon X1600 (`1002:71c5`) |
| Chipset | Intel 945 (`8086:27a0`) |
| System | antiX 26.1 64-bit, kernel `5.10.256-antix.1-amd64-smp`, GRUB 2.12 |
| Result | 1680x1050, acceleration enabled, OpenGL 2.1 (r300) |

**Only one machine was tested.** The script refuses other chipsets because the
registers it uses are specific to the Intel 945. `--force` overrides this at your
own risk.

## Before you start

- Back up your data. The script changes the boot configuration.
- Keep a `nomodeset` entry in the GRUB menu: it is your fallback.
- You need a blank CD-R or DVD-R. These Macs boot in BIOS mode from the optical drive.
- Packages (Debian / antiX):

```
sudo apt install grub-common grub-pc-bin grub-efi-ia32-bin xorriso mtools growisofs
```

Do not install `grub-pc` in place of your EFI GRUB: only the `grub-pc-bin` files
are needed.

## Usage

```
git clone https://github.com/sandwitcherz/antiX_video_imac.git
cd antiX_video_imac
sudo ./imac-video.sh check
```

1. **Build and burn the disc**: `sudo ./imac-video.sh make-cd --burn /dev/sr0`
2. **Boot in BIOS mode**: reboot with the disc, hold **Option (Alt)** from the boot
   chime, pick the disc (often labelled "Windows"). Loading is slow.
3. **Copy the video BIOS**: `sudo ./imac-video.sh dump` (saved and checked in
   `/root/vbios.bin`).
4. **Try it**: reboot normally without the disc, run `sudo ./imac-video.sh install`,
   reboot and **select the new entry** in GRUB.
5. **Make it the default**: `sudo ./imac-video.sh install --default`

## Options

| Option | Effect |
|---|---|
| `--kernel VERSION` | kernel to use (default: the running one) |
| `--title "NAME"` | menu entry name |
| `--output FILE` | image created by `make-cd` |
| `--dry-run` | with `install`: print the entry, write nothing |
| `--force` | continue on untested hardware |

The entry targets one kernel version. After changing kernels, run `install` again
with `--kernel`.

## Troubleshooting

- **Black screen with the new entry**: reboot and pick a `nomodeset` entry. If SSH
  is enabled, `dmesg | grep radeon` usually shows the cause.
- **Undo**: `sudo ./imac-video.sh uninstall`. Each install also saves a backup in
  `/root/imac-video-sauvegarde-*`.
- **Hangs at boot even with `nomodeset`**: on the tested machine kernel `6.6` hung
  during automatic boot. antiX's `5.10` kernel boots fine:
  `sudo ./imac-video.sh install --kernel 5.10.256-antix.1-amd64-smp`.

## How it works

Before starting the kernel, the GRUB entry:

1. makes memory `C0000-CFFFF` writable (chipset PAM registers);
2. copies the video BIOS there with `loadbios`, then protects it again;
3. enables VGA on the PCIe bridge and on the card with `setpci`;
4. boots the kernel without `nomodeset`.

## The video BIOS is not included

`vbios.bin` belongs to its rights holders (ATI/AMD, Apple) and is hardware specific.
Do not publish it and do not use one from another machine.

## Credits and license

The `loadbios` + `setpci` method is known among Linux-on-Mac users. This repository
packages it as a checked and reversible procedure. By **k9** and **Claude**.
[MIT](LICENSE) license, no warranty.
