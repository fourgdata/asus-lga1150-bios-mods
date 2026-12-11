# FAQ

**Can I brick my board?**
Yes. Every mod here can leave a board that won't post. A CH341A (a few dollars) can always bring it back, as long as you have a good dump. Get one before you start.

**Why are there no modded BIOS files to download?**
Asus BIOS images are Asus's copyright, and a modded image made for one board revision can brick another. You build your own from your board's stock file, which is safer anyway.

**Do I need this NVMe mod on a Z97 board?**
Usually not. Several Z97/H97 boards got official NVMe support. See [compatibility.md](compatibility.md).

**Will it boot from NVMe in legacy (CSM) mode?**
No. The driver is UEFI only. Windows has to be installed in UEFI mode.

**Does the microcode update make my CPU faster?**
No. Microcode fixes bugs and security issues. Newer ones can even be a bit slower because of mitigations.

**Can I run a Xeon E3 v3 on a consumer board?**
Many 8/9-series boards run them with a stock BIOS, since they share CPUID 306C3. Check your board's CPU support list.

**Is coreboot better than the stock BIOS?**
It boots faster and is open source, but only 10 Asus boards are supported and some features (like overclocking menus) are missing. See [coreboot.md](coreboot.md).

**My board isn't listed. Will it work?**
Probably, if it's an Asus 8/9-series board with Aptio IV. Nobody has confirmed it yet. Please report it ([boards/_template.md](../boards/_template.md)).

**Has any of this been tested on real hardware?**
Not by the author yet. The scripts are tested on generated images and real Intel microcode files. Board reports are welcome.
