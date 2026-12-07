/*
 * chainload.c — EmkoTech akıllı tahta için "tek tuşsuz" Windows başlatıcı
 *
 * Bu dosya küçük bir UEFI uygulamasıdır. Görevi: tahta açılınca hiç tuşa
 * basmadan, dahili diskteki Windows Boot Manager'ı
 * (\EFI\Microsoft\Boot\bootmgfw.efi) bulup doğrudan başlatmaktır.
 *
 * Mantık:
 *   1. Takılı tüm dosya sistemlerini (EFI sistem bölümleri) tara.
 *   2. Kendimizin yüklü olduğu USB'yi atla.
 *   3. bootmgfw.efi olan ilk bölüme LoadImage + StartImage ile zincirle.
 *   4. Bulunamazsa ekrana kısa bir yazar ve çıkar (firmware diğer boot
 *      seçeneğine geçebilsin diye).
 *
 * Derleme için: loader/Makefile dosyasına bakın.
 * Not: Secure Boot açıksa bu imzasız .efi engellenir; o durumda
 * README'deki "imzalı GRUB" yolunu kullanın.
 */

#include <efi.h>
#include <efilib.h>

static EFI_STATUS
try_chainload(EFI_SYSTEM_TABLE *systab, EFI_HANDLE image, EFI_HANDLE dev,
              CHAR16 *path)
{
    EFI_STATUS status;
    EFI_DEVICE_PATH *dp;
    EFI_HANDLE child = NULL;

    dp = FileDevicePath(dev, path);
    if (dp == NULL)
        return EFI_OUT_OF_RESOURCES;

    status = uefi_call_wrapper(systab->BootServices->LoadImage, 6,
                               FALSE, image, dp, NULL, 0, &child);
    FreePool(dp);
    if (EFI_ERROR(status) || child == NULL)
        return status;

    /* StartImage ancak Windows başlatılamazsa geri döner. */
    status = uefi_call_wrapper(systab->BootServices->StartImage, 3,
                               child, NULL, NULL);
    return status;
}

EFI_STATUS
efi_main(EFI_HANDLE ImageHandle, EFI_SYSTEM_TABLE *systab)
{
    EFI_STATUS status;
    EFI_LOADED_IMAGE *loaded = NULL;
    EFI_HANDLE self_dev = NULL;
    EFI_HANDLE *handles = NULL;
    UINTN count = 0, i, pass;

    /* İki hedef: önce standart Microsoft yolu, sonra OEM'in EFI\BOOT kopyası */
    CHAR16 *targets[2];
    targets[0] = L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi";
    targets[1] = L"\\EFI\\Boot\\BOOTX64.EFI";

    InitializeLib(ImageHandle, systab);

    Print(L"[USB-BOOT] EmkoTech tasima saglayici baslatiliyor...\n");

    /* Kendi yüklü olduğumuz birimi (USB) bilmemiz gerek; onu atlayacağız. */
    status = uefi_call_wrapper(systab->BootServices->HandleProtocol, 3,
                               ImageHandle, &LoadedImageProtocol,
                               (void **)&loaded);
    if (!EFI_ERROR(status) && loaded != NULL)
        self_dev = loaded->DeviceHandle;

    status = uefi_call_wrapper(systab->BootServices->LocateHandleBuffer, 5,
                               ByProtocol, &FileSystemProtocol, NULL,
                               &count, &handles);
    if (EFI_ERROR(status) || count == 0) {
        Print(L"[USB-BOOT] Hicbir dosya sistemi bulunamadi. (%r)\n", status);
        uefi_call_wrapper(systab->BootServices->Stall, 1, 5000000);
        return EFI_NOT_FOUND;
    }

    /*
     * İki geçiş yap: önce "sabit disk" gibi davranan birimler (dahili disk),
     * sonra hepsi. Böylece başka bir USB'deki bootmgfw yerine tahtanın kendi
     * Windows'u tercih edilir.
     */
    for (pass = 0; pass < 2; pass++) {
        for (i = 0; i < count; i++) {
            EFI_BLOCK_IO *bio = NULL;
            EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *fs = NULL;
            EFI_FILE_HANDLE root = NULL, file = NULL;
            int t;

            if (handles[i] == self_dev)
                continue;

            if (pass == 0) {
                /* İlk geçiş: yalnızca çıkarılabilir olmayan medya */
                status = uefi_call_wrapper(systab->BootServices->HandleProtocol,
                                           3, handles[i], &BlockIoProtocol,
                                           (void **)&bio);
                if (EFI_ERROR(status) || bio == NULL || bio->Media == NULL)
                    continue;
                if (bio->Media->RemovableMedia)
                    continue;
            }

            status = uefi_call_wrapper(systab->BootServices->HandleProtocol, 3,
                                       handles[i], &FileSystemProtocol,
                                       (void **)&fs);
            if (EFI_ERROR(status) || fs == NULL)
                continue;

            status = uefi_call_wrapper(fs->OpenVolume, 2, fs, &root);
            if (EFI_ERROR(status) || root == NULL)
                continue;

            for (t = 0; t < 2; t++) {
                status = uefi_call_wrapper(root->Open, 5, root, &file,
                                           targets[t], EFI_FILE_MODE_READ, 0);
                if (EFI_ERROR(status) || file == NULL)
                    continue;
                uefi_call_wrapper(file->Close, 1, file);
                file = NULL;

                Print(L"[USB-BOOT] Windows bulundu: %s\n", targets[t]);
                /*
                 * StartImage ancak Windows başlatılamazsa geri döner;
                 * dönerse bir sonraki adayı deneriz.
                 */
                (void)try_chainload(systab, ImageHandle, handles[i],
                                    targets[t]);
            }
            uefi_call_wrapper(root->Close, 1, root);
        }
    }

    {
        Print(L"[USB-BOOT] Dahili Windows bulunamadi veya baslatilamadi.\n");
        Print(L"[USB-BOOT] Beklenen dosya: \\EFI\\Microsoft\\Boot\\bootmgfw.efi\n");
        Print(L"[USB-BOOT] 5 saniye sonra cikilacak; USB'yi cikarip tekrar deneyin.\n");
        uefi_call_wrapper(systab->BootServices->Stall, 1, 5000000);
        return EFI_NOT_FOUND;
    }

    return EFI_SUCCESS;
}
