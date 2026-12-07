# EmkoTech tahta USB başlatıcı — UEFI zincirleyici (chainloader)
#
# Derleme gereksinimleri (Linux):
#   sudo apt install build-essential gnu-efi        (Debian/Ubuntu)
# veya gnu-efi kaynak ağacı:
#   make GNUEFI_ROOT=../build/gnu-efi-3.0.15
#
# Çıktı: BOOTX64.EFI  (USB kökünde EFI\BOOT\ altına kopyalanır)

ARCH        := x86_64
TARGET      := BOOTX64.EFI
SRC         := chainload.c

GNUEFI_ROOT ?= /usr

# gnu-efi kaynak ağacında mı, kurulu paket mi? Otomatik algıla.
ifneq ($(wildcard $(GNUEFI_ROOT)/inc/efi.h),)
EFIINC      := $(GNUEFI_ROOT)/inc
CRT0        := $(GNUEFI_ROOT)/$(ARCH)/gnuefi/crt0-efi-$(ARCH).o
LDSCRIPT    := $(GNUEFI_ROOT)/gnuefi/elf_$(ARCH)_efi.lds
EXTRALIBS   := -L$(GNUEFI_ROOT)/$(ARCH)/gnuefi -L$(GNUEFI_ROOT)/$(ARCH)/lib
else
EFIINC      := $(GNUEFI_ROOT)/include/efi
CRT0        := $(GNUEFI_ROOT)/lib/crt0-efi-$(ARCH).o
LDSCRIPT    := $(GNUEFI_ROOT)/lib/elf_$(ARCH)_efi.lds
EXTRALIBS   := -L$(GNUEFI_ROOT)/lib
endif

EFIINCS     := -I$(EFIINC) -I$(EFIINC)/$(ARCH) -I$(EFIINC)/protocol

CC          := gcc
LD          := ld
OBJCOPY     := objcopy

CFLAGS      := $(EFIINCS) -fpic -ffreestanding -fno-stack-protector \
               -fno-stack-check -fshort-wchar -mno-red-zone \
               -maccumulate-outgoing-args -Wall -Wextra
LDFLAGS     := -nostdlib -znocombreloc -T $(LDSCRIPT) -shared -Bsymbolic \
               $(CRT0)
LIBS        := $(EXTRALIBS) -lefi -lgnuefi

.PHONY: all clean

all: $(TARGET)

chainload.so: $(SRC)
	$(CC) $(CFLAGS) -c -o chainload.o $(SRC)
	$(LD) $(LDFLAGS) -o $@ chainload.o $(LIBS)

$(TARGET): chainload.so
	$(OBJCOPY) -j .text -j .sdata -j .data -j .dynamic -j .dynsym \
	           -j .rel -j .rela -j .reloc \
	           --target=efi-app-$(ARCH) $< $@

clean:
	rm -f chainload.o chainload.so $(TARGET)
