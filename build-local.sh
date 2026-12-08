#!/usr/bin/env bash
# Shared by GitHub Actions and optional Linux builds. Produces raw kernel files only.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out="$root/dist"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Xiaomi evergo-r-oss, KernelSU v0.9.5, and the AOSP toolchain for build.config.mtk.aarch64.
kernel_commit=e5c8a6a68fa0a90a7f4b748c7e6e6d2abf5ce47e
ksu_commit=b766b98513b5a7eb33bc1c4a76b5702bf1288f07
clang_commit=252aba16f513a857bc923172f67b0e55e23de35f
gcc_commit=606f80986096476912e04e5c2913685a8f2c3b65

fetch() {
    curl --fail --location --silent --show-error --retry 3 "$1" --output "$2"
}

fetch_toolchain() {
    local url=$1 dest=$2
    mkdir -p -- "$dest"
    fetch "$url" "$work/toolchain.tar.gz"
    tar -xzf "$work/toolchain.tar.gz" -C "$dest"
    rm -- "$work/toolchain.tar.gz"
}

echo '=== Fetch evergo kernel and KernelSU ==='
git init -q "$work/kernel"
cd "$work/kernel"
git fetch --depth=1 https://github.com/MiCode/Xiaomi_Kernel_OpenSource.git "$kernel_commit"
git checkout -q --detach FETCH_HEAD

# Xiaomi's MT6833 clock driver includes a sibling header with angle brackets.
# Apply the source fix on every clean checkout, before building.
echo '=== Fix MT6833 clock driver include ==='
test -f drivers/clk/mediatek/clk-mux.h
grep -Fx '#include <clk-mux.h>' drivers/clk/mediatek/clkdbg-mt6833.c
sed -i 's/^#include <clk-mux\.h>$/#include "clk-mux.h"/' drivers/clk/mediatek/clkdbg-mt6833.c
grep -Fx '#include "clk-mux.h"' drivers/clk/mediatek/clkdbg-mt6833.c

# KernelSU computes its version with git rev-list; keep history, not a shallow clone.
git clone --branch v0.9.5 --single-branch --filter=blob:none https://github.com/tiann/KernelSU.git KernelSU
if [[ $(git -C KernelSU rev-parse HEAD) != "$ksu_commit" ]]; then
    echo 'KernelSU v0.9.5 does not match the pinned commit' >&2
    exit 1
fi
ln -s ../KernelSU/kernel drivers/kernelsu
printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
printf '\nsource "drivers/kernelsu/Kconfig"\n' >> drivers/Kconfig

echo '=== Install toolchain ==='
aosp=https://android.googlesource.com/platform/prebuilts
fetch_toolchain "$aosp/clang/host/linux-x86/+archive/$clang_commit/clang-r383902.tar.gz" "$work/clang"
fetch_toolchain "$aosp/gcc/linux-x86/aarch64/aarch64-linux-android-4.9/+archive/$gcc_commit.tar.gz" "$work/gcc"
export PATH="$work/clang/bin:$work/gcc/bin:$PATH"
export LD_LIBRARY_PATH="$work/clang/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
clang --version
aarch64-linux-androidkernel-as --version

kmake=(make ARCH=arm64 CC=clang LD=ld.lld NM=llvm-nm OBJCOPY=llvm-objcopy
    CROSS_COMPILE=aarch64-linux-androidkernel- CLANG_TRIPLE=aarch64-linux-gnu-)

echo '=== Generate and verify kernel configuration ==='
"${kmake[@]}" evergo_defconfig
cp .config "$work/base.config"
fragment="$work/required.config"
# Also handle older Windows checkouts of the fragment.
tr -d '\r' < "$root/droidspaces-kernelsu.config" > "$fragment"
sh scripts/kconfig/merge_config.sh -m "$work/base.config" "$fragment"
"${kmake[@]}" olddefconfig

missing=0
while IFS= read -r setting; do
    case "$setting" in
        CONFIG_*=*)
            if ! grep -Fxq -- "$setting" .config; then
                echo "Required setting not in final .config: $setting" >&2
                missing=1
            fi
            ;;
    esac
done < "$fragment"
(( missing == 0 ))
grep -Fx 'CONFIG_BUILD_ARM64_APPENDED_DTB_IMAGE_NAMES="mediatek/evergo"' .config

echo '=== Build kernel and DTB ==='
"${kmake[@]}" -j"${JOBS:-$(nproc)}" Image.gz-dtb
boot=arch/arm64/boot
dtb="$boot/dts/mediatek/evergo.dtb"
test -s "$boot/Image.gz"
test -s "$boot/Image.gz-dtb"
test -s "$dtb"

echo '=== Download matching KernelSU manager ==='
apk=KernelSU_v0.9.5_11872-release.apk
fetch "https://github.com/tiann/KernelSU/releases/download/v0.9.5/$apk" "$work/$apk"
printf '%s  %s\n' 8384b08fb8c4cf1314fa87aff80839faf284d22eeff41a8319e8eaa1336f1e7b "$work/$apk" | sha256sum -c -

mkdir -p -- "$out"
install -m 0644 "$boot/Image.gz" "$boot/Image.gz-dtb" "$dtb" "$work/$apk" "$out/"
install -m 0644 .config "$out/kernel.config"
(cd "$out" && sha256sum Image.gz Image.gz-dtb evergo.dtb kernel.config "$apk" > SHA256SUMS)
printf 'Build files (not flashable): %s\n' "$out"
