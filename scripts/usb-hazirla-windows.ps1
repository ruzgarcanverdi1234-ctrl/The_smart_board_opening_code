#Requires -RunAsAdministrator
<#
.SYNOPSIS
  EmkoTech akıllı tahta için "tuşsuz" otomatik Windows başlatan USB hazırlar.

.AÇIKLAMA
  Tahta (OPS/Windows 10) açılır açılmaz tek tuşa basmadan dahili diskteki
  Windows'u başlatan bir boot USB'si oluşturur. İki yöntem içerir:

  * Grub  : İmzalı (Secure Boot uyumlu) shim + GRUB indirilir; GRUB,
            dahili diskteki Windows Boot Manager'ı zincirleyerek başlatır.
            Güçlü/önerilen yöntemdir; internet gerektirir.
  * BCD   : Hiçbir şey indirmez; bu bilgisayardaki Microsoft
            bootmgfw.efi + "locate" özellikli BCD kurulumu yapar.
            Windows 7+ BCD'sinin "cihazı tara" (locate) özelliği sayesinde
            tahtanın kendi Windows kurulumunu bulur.

  Yöntem=Otomatik (varsayılan): önce Grub denenir, internet/indirme
  başarısız olursa BCD yöntemine düşer.

.KULLANIM
  usb-hazirla-windows.ps1                  # etkileşimli: USB seç, onayla
  usb-hazirla-windows.ps1 -DiskNo 2        # 2 numaralı diski kullan
  usb-hazirla-windows.ps1 -Yontem BCD      # indirme yapmadan sadece BCD
  usb-hazirla-windows.ps1 -Legacy          # tahta BIOS/legacy ise (winload.exe)

.UYARI
  Seçilen USB diskindeki TÜM veriler silinir! Yanlış diski seçmemek için
  script sizden disk numarasını yeniden yazmanızı ister.
#>
param(
    [int]$DiskNo = -1,
    [ValidateSet('Otomatik', 'Grub', 'BCD')]
    [string]$Yontem = 'Otomatik',
    [switch]$Legacy
)

$ErrorActionPreference = 'Stop'

function Adim  ($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Bilgi ($m) { Write-Host "    $m" }
function Uyari ($m) { Write-Host "    DİKKAT: $m" -ForegroundColor Yellow }
function Hata  ($m) { Write-Host "HATA: $m" -ForegroundColor Red }

# ---------------------------------------------------------------- USB disk seçimi
$diskler = @(Get-Disk | Where-Object { $_.BusType -eq 'USB' } | Sort-Object Number)
if ($diskler.Count -eq 0) {
    Hata "Takılı USB disk bulunamadı. USB'yi takıp tekrar deneyin."
    exit 1
}

Write-Host ""
Write-Host "Takılı USB diskler:" -ForegroundColor Green
foreach ($d in $diskler) {
    $h = ($d | Get-Partition -ErrorAction SilentlyContinue |
          Where-Object { $_.DriveLetter } | Select-Object -First 1 -ExpandProperty DriveLetter)
    $harp = if ($h) { "$h`:" } else { "-" }
    Write-Host ("  [{0}] Disk {1}  {2:N1} GB  {3}  (Harf: {4})" -f `
        $d.Number, $d.Number, ($d.Size / 1GB), $d.FriendlyName, $harp)
}

if ($DiskNo -lt 0) {
    $girdi = Read-Host "Hangi disk? (disk numarası)"
    if ($girdi -notmatch '^\d+$') { Hata "Geçersiz numara."; exit 1 }
    $DiskNo = [int]$girdi
}

$disk = $diskler | Where-Object { $_.Number -eq $DiskNo } | Select-Object -First 1
if (-not $disk) {
    Hata "Listede $DiskNo numaralı USB disk yok."
    exit 1
}

Write-Host ""
Uyari ("Disk {0} ({1:N1} GB - {2}) SİLİNECEK; üzerindeki tüm veriler kaybolur!" -f `
    $disk.Number, ($disk.Size / 1GB), $disk.FriendlyName)
$onay = Read-Host "Onaylamak için disk numarasını aynen yazın ($($disk.Number))"
if ($onay -ne "$($disk.Number)") { Hata "Onay eşleşmedi. Hiçbir işlem yapılmadı."; exit 1 }

# ---------------------------------------------------------------- biçimlendirme
Adim "USB temizlenip FAT32 olarak biçimlendiriliyor..."
try {
    Clear-Disk -Number $disk.Number -RemoveData -RemoveOEM -Confirm:$false -ErrorAction SilentlyContinue
    Initialize-Disk -Number $disk.Number -PartitionStyle MBR -ErrorAction SilentlyContinue

    # Windows'un FAT32 biçimi 32 GB'ı aşan bölümleri reddeder; disk büyükse
    # bölümü 32 GB ile sınırla.
    $boyutMB = [int64](($disk.Size / 1MB) - 2)
    if ($boyutMB -gt 32700) { $boyutMB = 32700 }
    $parca = New-Partition -DiskNumber $disk.Number -Size ($boyutMB * 1MB) `
                           -AssignDriveLetter -IsActive
    $null = $parca | Format-Volume -FileSystem FAT32 -NewFileSystemLabel 'TAHTA-BOOT' -Confirm:$false
}
catch {
    Hata "Biçimlendirme başarısız: $($_.Exception.Message)"
    exit 1
}

$usb = "$($parca.DriveLetter):"
Bilgi "USB hazır: $usb"

# ---------------------------------------------------------------- GRUB yöntemi
function Grub-Kur {
    Adim "İmzalı shim + GRUB indiriliyor (Ubuntu paketleri)..."

    $tmp = Join-Path $env:TEMP ("tahta-grub-" + (Get-Random))
    New-Item -ItemType Directory -Path $tmp | Out-Null

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $paketler = @(
        @{ Ad = 'grub-efi-amd64-signed'; Url = 'https://archive.ubuntu.com/ubuntu/pool/main/g/grub2-signed/' },
        @{ Ad = 'shim-signed';           Url = 'https://archive.ubuntu.com/ubuntu/pool/main/s/shim-signed/' }
    )

    $dosyalar = @{}
    foreach ($p in $paketler) {
        Bilgi "Liste alınıyor: $($p.Url)"
        $sayfa = (Invoke-WebRequest -UseBasicParsing -Uri $p.Url).Content
        $esler = [regex]::Matches($sayfa, ($p.Ad + '[^"''<>\s]*_amd64\.deb'))
        if ($esler.Count -eq 0) { throw "$($p.Ad) paketi bulunamadı." }
        $ad = ($esler | ForEach-Object { $_.Value } | Sort-Object | Select-Object -Last 1)
        $hedef = Join-Path $tmp $ad
        Bilgi "İndiriliyor: $ad"
        Invoke-WebRequest -UseBasicParsing -Uri ($p.Url + $ad) -OutFile $hedef
        $dosyalar[$p.Ad] = $hedef
    }

    Adim "Paketler açılıyor..."
    $cikti = Join-Path $tmp 'ext'
    New-Item -ItemType Directory -Path $cikti | Out-Null
    foreach ($deb in $dosyalar.Values) {
        $ara = Join-Path $tmp ('ara-' + [IO.Path]::GetFileNameWithoutExtension($deb))
        New-Item -ItemType Directory -Path $ara | Out-Null
        & tar.exe -xf $deb -C $ara
        if ($LASTEXITCODE -ne 0) { throw "Açılamadı: $deb" }
        $data = Get-ChildItem $ara -Filter 'data.tar.*' | Select-Object -First 1
        if (-not $data) { throw "data.tar bulunamadı: $deb" }
        & tar.exe -xf $data.FullName -C $cikti
        if ($LASTEXITCODE -ne 0) { throw "Açılamadı: $($data.FullName)" }
    }

    function Bul ($adlar) {
        $hepsi = Get-ChildItem -Path $cikti -Recurse -File | Where-Object { $adlar -contains $_.Name }
        foreach ($a in $adlar) {
            $b = $hepsi | Where-Object { $_.Name -eq $a } | Select-Object -First 1
            if ($b) { return $b }
        }
        return $null
    }

    $shim = Bul @('shimx64.efi', 'shimx64.efi.signed')
    $grub = Bul @('grubx64.efi')
    $mm   = Bul @('mmx64.efi')
    if (-not $shim -or -not $grub) { throw "shimx64.efi / grubx64.efi paketlerden çıkarılamadı." }

    Adim "GRUB dosyaları USB'ye kopyalanıyor..."
    New-Item -ItemType Directory -Force -Path "$usb\EFI\BOOT", "$usb\EFI\ubuntu", "$usb\boot\grub" | Out-Null
    Copy-Item $shim.FullName "$usb\EFI\BOOT\BOOTX64.EFI" -Force
    Copy-Item $grub.FullName "$usb\EFI\BOOT\grubx64.efi" -Force
    if ($mm) { Copy-Item $mm.FullName "$usb\EFI\BOOT\mmx64.efi" -Force }

    $cfg = @"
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
"@
    foreach ($yol in @("$usb\EFI\BOOT\grub.cfg", "$usb\EFI\ubuntu\grub.cfg", "$usb\boot\grub\grub.cfg")) {
        Set-Content -Path $yol -Value $cfg -Encoding ASCII
    }

    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Bilgi "GRUB kurulumu tamam (Secure Boot uyumlu, imzalı)."
}

# ---------------------------------------------------------------- BCD yöntemi
function Bcd-Kur {
    Adim "Microsoft bootmgfw.efi + BCD (locate) kurulumu yapılıyor..."

    $winload = if ($Legacy) { '\Windows\system32\winload.exe' }
               else         { '\Windows\system32\winload.efi' }

    $bootmgfw = Join-Path $env:SystemRoot 'Boot\EFI\bootmgfw.efi'
    if (-not (Test-Path $bootmgfw)) {
        throw "bootmgfw.efi bulunamadı: $bootmgfw (Windows 10/11 kurulu bir bilgisayar gerekir)"
    }

    New-Item -ItemType Directory -Force -Path "$usb\EFI\BOOT", "$usb\EFI\Microsoft\Boot", "$usb\Boot" | Out-Null
    Copy-Item $bootmgfw "$usb\EFI\BOOT\BOOTX64.EFI" -Force
    Copy-Item $bootmgfw "$usb\EFI\Microsoft\Boot\bootmgfw.efi" -Force

    $store = "$usb\EFI\Microsoft\Boot\BCD"

    function Bcd {
        param([Parameter(ValueFromRemainingArguments = $true)]$args2)
        & bcdedit.exe @args2 | Out-Null
        return ($LASTEXITCODE -eq 0)
    }

    if (-not (Bcd /createstore $store))        { throw "bcdedit /createstore başarısız." }
    $bootmgrOk = Bcd /store $store /create '{bootmgr}' /d 'Windows Boot Manager'
    if (-not $bootmgrOk) {
        # Bazı bcdedit sürümleri takma ad yerine açık GUID ister
        $bootmgrOk = Bcd /store $store /create '{9dea862c-5cdd-4e70-acc1-f32b344d4795}' /d 'Windows Boot Manager'
    }
    if (-not $bootmgrOk) { throw "bcdedit {bootmgr} oluşturulamadı." }
    if (-not (Bcd /store $store /set '{bootmgr}' device boot))        { throw "bootmgr device ayarlanamadı." }
    if (-not (Bcd /store $store /set '{bootmgr}' path '\EFI\Microsoft\Boot\bootmgfw.efi')) { throw "bootmgr path ayarlanamadı." }
    $null = Bcd /store $store /set '{bootmgr}' timeout 0

    # Windows girişini oluştur
    $cikti = & bcdedit.exe /store $store /create /application osloader /d 'Windows 10'
    $eslesme = [regex]::Match(($cikti -join ' '), '\{[0-9A-Fa-f\-]{36}\}')
    if (-not $eslesme.Success) { throw "OS girişi oluşturulamadı: $($cikti -join ' ')" }
    $guid = $eslesme.Value
    Bilgi "Windows girişi: $guid"

    # "locate" cihazı: boot sırasında bütün diskleri tarayıp
    # \Windows\system32\winload.efi dosyasını (yani tahtanın kendi
    # Windows kurulumunu) bulur.
    $tamam = $false
    foreach ($deneme in @('locate=custom:12000002', 'locate=custom:0x12000002')) {
        if (Bcd /store $store /set $guid device $deneme) { $tamam = $true; break }
    }
    if (-not $tamam) { throw "device locate ayarlanamadı; bu bcdedit sürümü desteklemiyor olabilir." }

    $tamam = $false
    foreach ($deneme in @('locate=custom:22000002', 'locate=custom:0x22000002')) {
        if (Bcd /store $store /set $guid osdevice $deneme) { $tamam = $true; break }
    }
    if (-not $tamam) { throw "osdevice locate ayarlanamadı." }

    if (-not (Bcd /store $store /set $guid path $winload))    { throw "path ayarlanamadı." }
    if (-not (Bcd /store $store /set $guid systemroot '\Windows')) { throw "systemroot ayarlanamadı." }
    $null = Bcd /store $store /set $guid winpe no
    $null = Bcd /store $store /set $guid detecthal yes
    $null = Bcd /store $store /set $guid inherit '{bootloadersettings}'

    if (-not (Bcd /store $store /set '{bootmgr}' default $guid)) { throw "default ayarlanamadı." }
    if (-not (Bcd /store $store /displayorder $guid /addfirst))  { throw "displayorder ayarlanamadı." }

    # Legacy/BIOS ek dosyaları (varsa)
    if ($Legacy) {
        Bilgi "Legacy BIOS ek dosyaları kopyalanıyor..."
        $pcat = Join-Path $env:SystemRoot 'Boot\PCAT\bootmgr'
        if (Test-Path $pcat) {
            Copy-Item $pcat "$usb\bootmgr" -Force
            Copy-Item $store "$usb\Boot\BCD" -Force
            $bootsect = @(
                (Join-Path $env:SystemRoot 'System32\bootsect.exe'),
                (Join-Path $PSScriptRoot 'bootsect.exe')
            ) | Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($bootsect) {
                & $bootsect /nt60 $usb /mbr /force | Out-Null
                Bilgi "bootsect ile MBR kodu yazıldı."
            }
            else {
                Uyari "bootsect.exe bulunamadı; Legacy açılış için Rufus ile MBR kodu gerekebilir."
            }
        }
    }

    Bilgi "BCD kurulumu tamam (indirme yapılmadı)."
}

# ---------------------------------------------------------------- kurulumu çalıştır
$hata = $null
if ($Yontem -eq 'BCD') {
    try { Bcd-Kur } catch { $hata = $_ }
}
else {
    if ($Yontem -eq 'Otomatik') {
        try { Grub-Kur }
        catch {
            Uyari "GRUB yöntemi başarısız: $($_.Exception.Message)"
            Bilgi "BCD yöntemine geçiliyor (indirme gerekmez)..."
            try { Bcd-Kur } catch { $hata = $_ }
        }
    }
    else {
        try { Grub-Kur } catch { $hata = $_ }
    }
}

if ($hata) {
    Hata "Kurulum tamamlanamadı: $($hata.Exception.Message)"
    Hata "Ayrıntı için README.md içindeki 'Sorun Giderme' bölümüne bakın."
    exit 1
}

# ---------------------------------------------------------------- kılavuz + kapanış
$klavuz = @"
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
"@
Set-Content -Path "$usb\USB-GUIDE.txt" -Value $klavuz -Encoding ASCII

Write-Host ""
Write-Host "HAZIR! USB: $usb" -ForegroundColor Green
Bilgi "Yapılan: $Yontem$(if ($Legacy) { ' (+Legacy)' })"
Bilgi "Şimdi USB'yi güvenle çıkarıp tahtaya takabilirsiniz."
