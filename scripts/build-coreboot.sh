#!/usr/bin/env bash
# Build coreboot for a supported Asus LGA1150 board, using the descriptor/ME/GbE
# regions from YOUR OWN chip dump. Run on Debian/Ubuntu or WSL.
#
#   ./build-coreboot.sh <board-dir> <path-to-your-dump.bin> [--payload seabios|edk2] [--no-menuconfig]
#
#   board-dir: h81m-c | h81m_k | b85m-e | z87-k | maximus_vi_extreme | maximus_vi_formula |
#              maximus_vi_gene | maximus_vi_hero | maximus_vi_impact | maximus_vii_series
set -euo pipefail

BOARD="${1:?board dir, e.g. h81m_k}"
DUMP="${2:?path to your original chip dump (.bin)}"
shift 2
PAYLOAD=seabios
MENUCONFIG=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --payload) PAYLOAD="$2"; shift 2 ;;
    --no-menuconfig) MENUCONFIG=0; shift ;;
    *) echo "unknown option $1"; exit 1 ;;
  esac
done

WORK="${WORK:-$HOME/coreboot-asus}"
CB="$WORK/coreboot"
BLOBS="$WORK/blobs-$BOARD"

[[ -f "$DUMP" ]] || { echo "dump not found: $DUMP"; exit 1; }

echo "==> Installing build dependencies (sudo)"
sudo apt-get update -qq
sudo apt-get install -y -qq git build-essential gnat flex bison libncurses-dev wget zlib1g-dev \
  python3 python-is-python3 uuid-dev nasm iasl imagemagick libssl-dev pkg-config

echo "==> Getting coreboot"
mkdir -p "$WORK"
if [[ ! -d "$CB" ]]; then
  git clone --recurse-submodules https://review.coreboot.org/coreboot.git "$CB"
fi
cd "$CB"
[[ -d "src/mainboard/asus/$BOARD" ]] || { echo "board '$BOARD' not found in src/mainboard/asus"; ls src/mainboard/asus; exit 1; }

if [[ ! -x util/crossgcc/xgcc/bin/i386-elf-gcc ]]; then
  echo "==> Building the cross-compiler (first time only, this takes a while)"
  make crossgcc-i386 CPUS="$(nproc)"
fi

echo "==> Splitting your dump into regions"
make -C util/ifdtool >/dev/null
mkdir -p "$BLOBS"
cp "$DUMP" "$BLOBS/original.bin"
( cd "$BLOBS" && "$CB/util/ifdtool/ifdtool" -x original.bin )
for f in flashregion_0_flashdescriptor.bin flashregion_2_intel_me.bin; do
  [[ -f "$BLOBS/$f" ]] || { echo "missing $f: is this a full 8/16 MB dump of an Intel board?"; exit 1; }
done

# Kconfig board symbols are upper-case versions of the board names (check menuconfig if this fails).
BOARD_SYM="BOARD_ASUS_$(echo "$BOARD" | tr 'a-z-' 'A-Z_')"
cat > defconfig.asus <<EOF
CONFIG_VENDOR_ASUS=y
CONFIG_${BOARD_SYM}=y
CONFIG_USE_NATIVE_RAMINIT=y
CONFIG_HAVE_IFD_BIN=y
CONFIG_IFD_BIN_PATH="$BLOBS/flashregion_0_flashdescriptor.bin"
CONFIG_HAVE_ME_BIN=y
CONFIG_ME_BIN_PATH="$BLOBS/flashregion_2_intel_me.bin"
EOF
if [[ -f "$BLOBS/flashregion_3_gbe.bin" ]]; then
  cat >> defconfig.asus <<EOF
CONFIG_HAVE_GBE_BIN=y
CONFIG_GBE_BIN_PATH="$BLOBS/flashregion_3_gbe.bin"
EOF
fi
case "$PAYLOAD" in
  seabios) echo "CONFIG_PAYLOAD_SEABIOS=y" >> defconfig.asus ;;
  edk2)    echo "CONFIG_PAYLOAD_EDK2=y"    >> defconfig.asus ;;
  *) echo "payload must be seabios or edk2"; exit 1 ;;
esac

echo "==> Configuring"
make distclean >/dev/null 2>&1 || true
make defconfig KBUILD_DEFCONFIG=defconfig.asus
grep -q "^CONFIG_${BOARD_SYM}=y" .config || echo "!! Board symbol ${BOARD_SYM} didn't stick. Pick the board by hand in menuconfig."
[[ $MENUCONFIG -eq 1 ]] && make menuconfig

echo "==> Building"
make -j"$(nproc)"

OUT="$WORK/coreboot-$BOARD-$PAYLOAD.rom"
cp build/coreboot.rom "$OUT"
echo
echo "Done: $OUT"
echo "Flash only the BIOS region from Windows:"
echo "  .\\scripts\\ch341a.ps1 write -File coreboot-$BOARD-$PAYLOAD.rom -BiosRegionOnly"
