# Tahta-Boot USB — EmkoTech akıllı tahta için "tuşsuz" Windows başlatıcı

**Sorun:** EmkoTech akıllı tahtada (Windows 10 / OPS) ön tuş takımı kilitlenmiş,
tahta açılır açılmaz kapanıyor; teknik servis gelene kadar eldeki USB ile
güç tuşuna basılı tutarak açmak ve **az bir süre içinde** işlem yapmak mümkün.
Öğrenciler tuşları kilitlediği için menüden seçim yapmak da imkânsız.

**Çözüm:** Bu depo, bilgisayarınıza hazırlayacağınız bir USB'nin **tahta açılır
açılmaz tek tuşa basmadan** dahili diskteki Windows'u (OPS'yi) otomatik
başlatmasını sağlar. Bekleme yok, seçim yok, tuş yok: `set timeout=0`.

> USB yalnızca **açılışı (boot)** düzeltir. Tahtanın "açılır açılmaz kapanması"
> bir donanım/güç sorunuysa bunu çözmez; mevcut "güç USB"si + güç tuşuna basılı
> tutma yönteminizi aynen kullanmaya devam edin, bu USB'yi takılı bırakın.

---

## Hızlı başlangıç (Windows 10/11 bilgisayar)

**USB ne kadar olmalı?** İçerik yalnızca birkaç MB olduğu için **1 GB'tan
büyük herhangi bir USB yeterlidir** (en ideali 4-8 GB). 32 GB'a gerek yok;
büyük USB kullanırsanız script otomatik 32 GB'lık bölüm oluşturur (Windows'un
FAT32 sınırı yüzünden).

1. Bu depoyu indirin (yeşil `Code` → `Download ZIP`) veya `git clone` edin.
2. USB belleği takın.
3. `scripts/usb-hazirla-windows.bat` dosyasına **sağ tık → Yönetici olarak
   çalıştır**.
4. USB disk numarasını seçin, onaylayın. Script her şeyi kendisi yapar:
   biçimlendirme → imzalı GRUB kurulumu (internet varsa) → otomatik
   başlatma yapılandırması.
5. USB'yi tahtaya takın, güç tuşuna basılı tutarak açın, **hiçbir tuşa
   basmayın**. Windows açılır.

İnternet yoksa veya GRUB indirme başarısız olursa script kendiliğinden
**BCD yöntemi**'ne düşer (hiçbir şey indirmez, tamamen Microsoft dosyalarıyla
çalışır). Zorlamak için:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\usb-hazirla-windows.ps1 -Yontem BCD
```

## Yöntemler

| Yöntem | Nerede çalışır | İnternet | Secure Boot | Not |
|---|---|---|---|---|
| **Script (Otomatik)** `usb-hazirla-windows.bat` | Windows 10/11 PC | Var ise GRUB, yoksa BCD | Açık kapalı fark etmez | **Önerilen** |
| **Script (Linux)** `scripts/usb-hazirla-linux.sh` | Herhangi bir Linux | Hayır (paketler kuruluysa) | GRUB imzalı değilse kapatın | UEFI + BIOS ikisi birden |
| **Kopyala-Hazır** `usb-kopyala/` | Her yerde | Hayır | **Secure Boot kapalı olmalı** | Sadece klasörü kopyala |
| `-Yontem BCD` | Windows 10/11 PC | Hayır | Açık kapalı fark etmez | Microsoft bootmgfw + `locate` BCD |

### Yöntem mantığı (özet)

* **GRUB:** USB'deki (imzalı) GRUB açılır; `timeout=0` ile hiç beklemeden
  dahili diskteki `\EFI\Microsoft\Boot\bootmgfw.efi` dosyasını bulup
  **zincirleyerek** (chainload) başlatır. Windows kendi BCD'sini okur, normal
  açılır. USB'de Windows dosyası taşınmaz; tahtanın kendi kurulumu açılır.
* **BCD (`locate`):** USB'ye Microsoft'un `bootmgfw.efi`'si kopyalanır ve içine
  `device locate=custom:12000002` / `osdevice locate=custom:22000002` ayarlı
  bir BCD yazılır. Bu, Windows 7'den beri var olan "cihazı tara" özelliğidir;
  açılışta tüm diskleri tarayıp `\Windows\system32\winload.efi` dosyasını
  (yani tahtanın kendi Windows'unu) bulur. Okullarda "evrensel Windows imajı"
  yapımında da kullanılan, kanıtlanmış bir yöntemdir.
* **Kopyala-Hazır:** `usb-kopyala/EFI/BOOT/BOOTX64.EFI`, bizim yazdığımız
  küçük bir UEFI uygulamasıdır (`loader/chainload.c`): açılışta dahili diski
  bulup Windows Boot Manager'ı başlatır. **İmzasızdır**; Secure Boot kapalı
  olmalıdır.

## Tahtada kullanım

1. USB'yi tahtanın USB portuna takın.
2. Güç tuşuna **basılı tutarak** tahtayı açın (elinizdeki mevcut açma
   yöntemiyle).
3. **Hiçbir tuşa basmayın** — USB kendiliğinden Windows'u başlatır.
4. Windows açılınca USB'yi istediğiniz zaman çıkarabilirsiniz.

**Pratik notlar**

* Tahtada tek USB portu varsa ve mevcut "güç USB"niz takılı kalmak
  zorundaysa: önce onunla tahtayı açın, açılır açılmaz bu USB'yi takın
  ya da iki port varsa ikisini birden takın.
* USB kendiliğinden başlamazsa: açılışta **Boot Menu** tuşu (genelde
  F7 / F11 / F12 / ESC; emkotech'te F7 veya ESC) ile `UEFI: <USB adı>`
  satırını seçin.
* BIOS'a girin (F2 veya Del) ve şunları yapın:
  * `Secure Boot` → **Disabled** (özellikle Kopyala-Hazır yöntem için şart;
    imzalı GRUB yöntemi açıkken de çalışır)
  * `Boot Order` / `Boot Priority` içinde USB/Removable **ilk sırada** olsun
  * Boot Mode **UEFI** ise en sağlıklısı budur.

## Teknik detaylar

```
usb-hazirla-windows.ps1   Windows scripti: FAT32 + GRUB (imzalı, Ubuntu paketleri)
                          veya bootmgfw.efi + locate-BCD kurulumu
usb-hazirla-linux.sh      Linux scripti: grub-install (UEFI + BIOS hibrit USB)
grub/grub.cfg             GRUB yapılandırması (timeout=0, zincirleme)
loader/chainload.c        Minimal UEFI zincirleyici kaynak kodu
loader/Makefile           Onu derlemek için (Linux + gnu-efi)
usb-kopyala/              Kopyala-hazır USB içeriği (BOOTX64.EFI + kılavuz)
```

Zincirleme sırası (GRUB yöntemi):

```
Tahta aç → firmware USB'den başlatır (EFI/BOOT/BOOTX64.EFI = shim)
→ shim imzalı grubx64.efi'yi başlatır → grub.cfg (timeout=0)
→ dahili diskteki bootmgfw.efi'yi bulur → Windows Boot Manager
→ tahtanın kendi BCD'si → winload.efi → Windows 10 (OPS)
```

## Sorun giderme

| Belirti | Olası neden | Yapılacak |
|---|---|---|
| USB hiç başlamıyor | Boot sırası / Secure Boot | BIOS'tan USB'yi öne alın; Secure Boot'u kapatın |
| GRUB açılıyor, "Windows bulunamadı" | Dahili diskte bootmgfw yok (çok nadir) | Tahta Legacy BIOS'tur: scripti `-Legacy` ile çalıştırın veya `usb-hazirla-linux.sh` kullanın |
| "A security policy was encountered" / imza hatası | Secure Boot açık + imzasız başlatıcı | Secure Boot'u kapatın **veya** `-Yontem Grub` ile imzalı GRUB kurun |
| Windows açılıyor ama hemen kapanıyor | Donanım/güç sorunu (servislik) | Bu USB boot içindir; mevcut güç USB'si yöntemini kullanın |
| Script "FAT32 biçimlenemedi" diyor | USB çok büyük | Daha küçük USB kullanın ya da scriptin 32 GB bölüm oluşturmasına izin verin |
| Script bcdedit "locate" reddediyor | Eski Windows | `-Yontem Grub` deneyin veya Linux scriptini kullanın |
| Yanlış disk silindi korkusu | — | Script disk numarasını **yeniden yazmanızı** ister; dikkatli okuyun |

## Güvenlik ve sorumluluk

* Script **seçtiğiniz USB diskindeki tüm verileri siler.** Onay mekanizması
  bilinçli olarak sıkıdır.
* Kullandığımız tüm önyükleme dosyaları (shim, GRUB, bootmgfw.efi) resmi
  dağıtım paketlerinden veya sizin Windows kurulumunuzdan gelir; arka kapı /
  değiştirilmiş binary yoktur. `loader/` kaynağı denetlenebilir.
* Depo MIT lisanslıdır (bkz. `LICENSE`).
