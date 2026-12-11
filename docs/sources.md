# Sources

These guides are compiled from public material. Where a guide and a source disagree, trust the source, and open an issue so the guide can be fixed.

| Topic | Source |
|---|---|
| Reading, editing and inserting UEFI files | [LongSoft/UEFITool](https://github.com/LongSoft/UEFITool) (README and release notes) |
| Finding setup options and offsets | [LongSoft/IFRExtractor-RS](https://github.com/LongSoft/IFRExtractor-RS) |
| NVMe driver | [EDK2 `NvmExpressDxe`](https://github.com/tianocore/edk2/tree/master/MdeModulePkg/Bus/Pci/NvmExpressDxe) |
| NVMe mod, UBU, microcode and OROM updates for Aptio IV | [Win-Raid forum](https://winraid.level1techs.com/) (BIOS modding section) |
| Intel microcode files | [intel/Intel-Linux-Processor-Microcode-Data-Files](https://github.com/intel/Intel-Linux-Processor-Microcode-Data-Files) |
| SPI flash reading and writing | [flashrom](https://www.flashrom.org/) |
| Official NVMe BIOS versions | Asus BIOS release notes, `asus.com/supportonly/<board>/helpdesk_bios/` |
| coreboot board support | [coreboot `src/mainboard/asus`](https://github.com/coreboot/coreboot/tree/main/src/mainboard/asus) (each board's `Kconfig` and `board_info.txt`) |
| Intel flash descriptor layout | Intel PCH datasheets for the 8-series and 9-series (public) |
| Intel ME tools and firmware | Win-Raid forum, Intel ME thread; [me_cleaner](https://github.com/corna/me_cleaner) |
| Microcode header layout | Intel SDM vol. 3, "Microcode Update Facilities" |
| GbE NVM checksum (0xBABA) | Intel Ethernet controller datasheets (I217/I218) |
| Flashback, EZ Flash and board specifics | Asus product manuals and support pages for each board |
