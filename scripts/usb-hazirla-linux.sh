#!/usr/bin/env bash
#
# EmkoTech akıllı tahta için "tuşsuz" otomatik Windows başlatan USB hazırlayıcı
# (Linux sürümü)
#
# Kullanım:
#   sudo ./usb-hazirla-linux.sh              # etkileşimli
#   sudo ./usb-hazirla-linux.sh /dev/sdX     # hedef disk belirtilerek
#
# Gereksinimler (Debian/Ubuntu):
#   sudo apt install grub-efi-amd64-bin grub-pc-bin dosfstools
#
# DİKKAT: Seçilen diskteki TÜM veriler silinir!

set -euo pipefail

kirmizi='\033[31m'; sari='\033[33m'; yesil='\033[32m'; sifir='\033[0m'
adim()  { echo -e "${yesil}==>${sifir} $*"; }
bilgi() { echo "    $*"; }
hata()  { echo -e "${kirmizi}HATA:${sifir} $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || hata "Bu script root yetkisiyle çalıştırılmalı: sudo $0"

command -v grub-install >/dev/null 2>&1 || \
  hata "grub-install yok. Kurun: sudo apt install grub-efi-amd64-bin grub-pc-bin"

echo
echo "Takılı diskler:"
lsblk -d -o NAME,SIZE,MODEL,TRAN,RM | sed 's/^/  /'
echo
echo "  (USB olan, tahtada kullanmayacağınız diski seçin!)"
echo

HEDEF="${1:-}"
if [ -z "$HEDEF" ]; then
  read -r -p "Hedef disk (örn: /dev/sdb): " HEDEF
fi

# "/dev/sdb" gibi tam disk yolu olmalı; bölümlü değil
[[ "$HEDEF" == /dev/sd[a-z] || "$HEDEF" == /dev/nvme[0-9]n[0-9] || "$HEDEF" == /dev/mmcblk[0-9] ]] || \
  hata "Tam disk yolu girin (bölüm değil): $HEDEF"
[ -b "$HEDEF" ] || hata "Cihaz bulunamadı: $HEDEF"

# Kök disk üzerinde çalışmayı engelle
KOKDISK=$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" 2>/dev/null || true)
if [ -n "$KOKDISK" ] && [ "/dev/$KOKDISK" = "$HEDEF" ]; then
  hata "Bu, sistem diskiniz! İşlem durduruldu."
fi

echo
echo -e "${sari}DİKKAT:${sifir} $HEDEF diskindeki TÜM veriler SİLİNECEK!"
read -r -p "Onaylamak için disk yolunu aynen yazın ($HEDEF): " ONAY
[ "$ONAY" = "$HEDEF" ] || hata "Onay eşleşmedi. Hiçbir işlem yapılmadı."

adim "Disk temizlenip bölümlendiriliyor..."
wipefs -a "$HEDEF" >/dev/null 2>&1 || true
sfdisk "$HEDEF" >/dev/null <<'EOF'
label: dos
,,c,*
EOF
sleep 1
partprobe "$HEDEF" 2>/dev/null || true
sleep 1

# Bölüm adını bul: /dev/sdb -> /dev/sdb1, /dev/mmcblk0 -> /dev/mmcblk0p1
if [ -b "${HEDEF}1" ]; then
  BOLUM="${HEDEF}1"
elif [ -b "${HEDEF}p1" ]; then
  BOLUM="${HEDEF}p1"
else
  hata "Bölüm oluşturulamadı: $HEDEF"
fi

adim "FAT32 biçimlendiriliyor: $BOLUM"
mkfs.vfat -F 32 -n TAHTA-BOOT "$BOLUM" >/dev/null

MNT=$(mktemp -d)
mount "$BOLUM" "$MNT"

adim "GRUB kuruluyor (UEFI + BIOS)..."
mkdir -p "$MNT/boot/grub" "$MNT/EFI/BOOT" "$MNT/EFI/ubuntu"

# UEFI: EFI/BOOT/BOOTX64.EFI (fallback boot yolu — firmware kendiliğinden bulur)
grub-install --target=x86_64-efi \
  --efi-directory="$MNT" --boot-directory="$MNT/boot" \
  --removable --no-nvram --recheck >/dev/null 2>&1 || \
grub-install --target=x86_64-efi \
  --efi-directory="$MNT" --boot-directory="$MNT/boot" \
  --removable --no-nvram || hata "UEFI GRUB kurulumu başarısız (grub-efi-amd64-bin kurulu mu?)"

# BIOS/Legacy: MBR önyükleme kodu (paket yoksa atla)
if ! grub-install --target=i386-pc \
    --boot-directory="$MNT/boot" --recheck "$HEDEF" >/dev/null 2>&1; then
  echo -e "    ${sari}Not:${sifir} BIOS GRUB atlandı (grub-pc-bin kurulu değil). UEFI için sorun değil."
fi

adim "grub.cfg yazılıyor..."
CFG="$MNT/boot/grub/grub.cfg"
cat > "$CFG" <<'EOF'
# EmkoTech tahta - otomatik Windows baslatma
set timeout=0
set default=0

menuentry "Windows (dahili disk)" {
    search --no-floppy --file --set=root /EFI/Microsoft/Boot/bootmgfw.efi
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}

menuentry "Windows (BIOS/Legacy)" {
    search --no-floppy --file --set=root /bootmgr
    chainloader /bootmgr
}
EOF
# Farklı GRUB derlemelerinin prefix varsayımlarına karşı üç kopya
cp "$CFG" "$MNT/EFI/BOOT/grub.cfg"
cp "$CFG" "$MNT/EFI/ubuntu/grub.cfg"

cat > "$MNT/USB-GUIDE.txt" <<'EOF'
TAHTA-USB GUIDE
===============
This USB makes the EmkoTech board start its internal Windows (the OPS)
automatically the moment it powers on - without pressing any key.

HOW TO USE: plug in the USB -> hold the power button to turn on ->
DO NOT PRESS ANY KEY. Windows starts by itself.

If the USB does not start by itself: press the Boot Menu key
(F7/F11/F12/ESC) while powering on and select the 'UEFI: <USB name>'
entry. Disabling Secure Boot (BIOS -> Secure Boot -> Disabled) makes
everything work more reliably.
EOF

sync
umount "$MNT"
rmdir "$MNT" 2>/dev/null || true

echo
echo -e "${yesil}HAZIR!${sifir} USB'yi güvenle çıkarıp tahtaya takabilirsiniz."
