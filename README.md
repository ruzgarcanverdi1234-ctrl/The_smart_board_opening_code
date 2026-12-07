# Tahta-Boot USB — Hands-free Windows boot stick for the EmkoTech smart board

**Problem:** On the EmkoTech smart board (Windows 10 / OPS module) the front
key panel is locked, and the board shuts down right after powering on; until
the technical service arrives, the only way to start it is holding the power
button with a helper USB, and there is only a **short window** to act. Since
the students locked the buttons, choosing anything from a menu is impossible.

**Solution:** This repo helps you prepare a USB stick that makes the board
boot straight into its internal Windows (the OPS) **the moment it powers on,
without pressing a single key**. No waiting, no menu, no buttons:
`set timeout=0`.

> The USB only fixes the **boot sequence**. If the board "powers on and
> immediately shuts off" that is a hardware/power issue and this will not fix
> it — keep using your existing "power USB" + hold-the-power-button trick;
> just leave this USB plugged in as well.

---

## Quick start (any Windows 10/11 computer)

**How big does the USB need to be?** The content is only a few MB, so **any
USB stick larger than 1 GB is enough** (4–8 GB is ideal). There is no need
for 32 GB; if you use a larger stick, the script automatically creates a
32 GB partition (because of the Windows FAT32 limit).

1. Download this repo (green `Code` → `Download ZIP`) or `git clone` it.
2. Plug in the USB stick.
3. Right-click `scripts/usb-hazirla-windows.bat` → **Run as administrator**.
4. Pick the USB disk number and confirm. The script does everything:
   format → install signed GRUB (if there is internet) → auto-boot setup.
5. Plug the USB into the board, power on while holding the power button,
   and **do not press any key**. Windows starts by itself.

If there is no internet (or the GRUB download fails), the script
automatically falls back to the **BCD method** (downloads nothing, uses only
Microsoft files). To force it:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\usb-hazirla-windows.ps1 -Yontem BCD
```

## Methods

| Method | Where it runs | Internet | Secure Boot | Notes |
|---|---|---|---|---|
| **Script (Automatic)** `usb-hazirla-windows.bat` | Windows 10/11 PC | GRUB if available, else BCD | Works with it on or off | **Recommended** |
| **Script (Linux)** `scripts/usb-hazirla-linux.sh` | Any Linux machine | No (if packages installed) | Turn it off if GRUB is unsigned | Covers UEFI + BIOS at once |
| **Copy-Ready** `usb-kopyala/` | Anywhere | No | **Secure Boot must be off** | Just copy the folder |
| `-Yontem BCD` | Windows 10/11 PC | No | Works with it on or off | Microsoft bootmgfw + `locate` BCD |

### How each method works (summary)

* **GRUB:** The (signed) GRUB on the USB boots and, with `timeout=0`, immediately
  finds and **chainloads** the internal disk's
  `\EFI\Microsoft\Boot\bootmgfw.efi`. Windows reads its own BCD and starts
  normally. No Windows files are carried on the USB — the board's own
  installation is what boots.
* **BCD (`locate`):** The Microsoft `bootmgfw.efi` is copied onto the USB along
  with a BCD configured with `device locate=custom:12000002` and
  `osdevice locate=custom:22000002`. This is the "locate the device"
  feature that has existed since Windows 7: at boot it scans all disks until
  it finds `\Windows\system32\winload.efi` — i.e. the board's own Windows.
  It is the proven technique used for "universal Windows images" in schools.
* **Copy-Ready:** `usb-kopyala/EFI/BOOT/BOOTX64.EFI` is a small UEFI
  application we wrote (`loader/chainload.c`): at boot it finds the internal
  disk and starts the Windows Boot Manager. It is **unsigned**, so **Secure
  Boot must be disabled**.

## Using it on the board

1. Plug the USB into the board's USB port.
2. Power on the board by **holding the power button** (as usual).
3. **Do not press any key** — the USB starts Windows by itself.
4. Once Windows is up you can remove the USB whenever you like.

**Practical notes**

* If the board has only one USB port and your existing "power USB" must stay
  plugged in: power on with it first, then swap in this USB the moment it
  comes on — or plug both in if there are two ports.
* If the USB does not start by itself: press the **Boot Menu** key during
  startup (usually F7 / F11 / F12 / ESC; on emkotech often F7 or ESC) and
  select the `UEFI: <USB name>` entry.
* Enter the BIOS (F2 or Del) and check:
  * `Secure Boot` → **Disabled** (required for the Copy-Ready method;
    the signed GRUB method works even with it on)
  * `Boot Order` / `Boot Priority`: USB/Removable **first**
  * Boot Mode **UEFI** is the healthiest option.

## Technical details

```
usb-hazirla-windows.ps1   Windows script: FAT32 + GRUB (signed, Ubuntu packages)
                          or bootmgfw.efi + locate-BCD setup
usb-hazirla-linux.sh      Linux script: grub-install (hybrid UEFI + BIOS USB)
grub/grub.cfg             GRUB configuration (timeout=0, chainload)
loader/chainload.c        Minimal UEFI chainloader source code
loader/Makefile           How to build it (Linux + gnu-efi)
usb-kopyala/              Copy-ready USB contents (BOOTX64.EFI + guide)
```

Boot chain (GRUB method):

```
Board powers on → firmware boots the USB (EFI/BOOT/BOOTX64.EFI = shim)
→ shim starts the signed grubx64.efi → grub.cfg (timeout=0)
→ finds the internal disk's bootmgfw.efi → Windows Boot Manager
→ the board's own BCD → winload.efi → Windows 10 (OPS)
```

## Troubleshooting

| Symptom | Likely cause | What to do |
|---|---|---|
| USB never boots | Boot order / Secure Boot | Move USB up in BIOS boot order; disable Secure Boot |
| GRUB starts, "Windows not found" | No bootmgfw on the internal disk (very rare) | The board is Legacy BIOS: rerun the script with `-Legacy`, or use `usb-hazirla-linux.sh` |
| "A security policy was encountered" / signature error | Secure Boot on + unsigned bootloader | Disable Secure Boot **or** install signed GRUB with `-Yontem Grub` |
| Windows starts but shuts down immediately | Hardware/power fault (needs service) | This USB is for booting only; keep using the power-USB method |
| Script says "FAT32 format failed" | USB is too large | Use a smaller USB or let the script create its 32 GB partition |
| Script's bcdedit rejects "locate" | Old Windows | Try `-Yontem Grub` or the Linux script |
| Fear of wiping the wrong disk | — | The script makes you **retype the disk number**; read carefully |

## Security and liability

* The script **erases all data on the USB disk you select.** The confirmation
  step is deliberately strict.
* Every bootloader file we use (shim, GRUB, bootmgfw.efi) comes from official
  distribution packages or from your own Windows installation; there are no
  backdoors or modified binaries. The `loader/` source is auditable.
* The repo is MIT licensed (see `LICENSE`).
