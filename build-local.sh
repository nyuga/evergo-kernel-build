#!/usr/bin/env bash
# Shared by GitHub Actions and optional Linux builds. Produces raw kernel files only.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
printf 'Build script repository commit: %s\n' "$(git -C "$root" rev-parse HEAD)"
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

# Xiaomi ships evergo.dws but not the generated cust.dtsi. Use the checked-in
# DrvGen output for the same evergo.dws from the community Android R tree.
echo '=== Restore generated evergo board dtsi ==='
dws=drivers/misc/mediatek/dws/mt6853/evergo.dws
dtsi=arch/arm64/boot/dts/include/evergo/cust.dtsi
printf '%s  %s\n' 9198bbb10a08a35757f945fc0b51b25219fc89301784864deca7a4384474fcb5 "$dws" | sha256sum -c -
mkdir -p -- "${dtsi%/*}"
fetch 'https://raw.githubusercontent.com/Xiaomi-MT6833/kernel_xiaomi_evergo/99e7c12027f4bf642ee73d6b8f26139ded1ad7e6/arch/arm64/boot/dts/mediatek/evergo/cust.dtsi' "$dtsi"
printf '%s  %s\n' 7c27f124393a750fac05d1ff3d94b5e15a59b35002ee4792e6fa5fbb66810f86 "$dtsi" | sha256sum -c -

# Vendor drivers use angle brackets for headers in their own directories.
fix_sibling_include() {
    local source=$1 header=$2
    local pattern=${header//./\\.}
    echo "Fixing local header include: $source ($header)"
    test -f "${source%/*}/$header"
    grep -Fxq "#include <$header>" "$source"
    sed -i "s/^#include <$pattern>\$/#include \"$header\"/" "$source"
    grep -Fx "#include \"$header\"" "$source"
}

echo '=== Fix vendor driver local includes ==='
fix_sibling_include drivers/clk/mediatek/clkdbg-mt6833.c clk-mux.h
fix_sibling_include drivers/cpuidle/cpuidle-mediatek.c dt_idle_states.h
fix_sibling_include drivers/gpu/drm/mediatek/mtk_drm_mmp.c mtk_drm_drv.h

# The MT6833 build selects v3, whose Kbuild flags omit its own directory.
dvfsrc=drivers/devfreq/helio-dvfsrc-v3
for source in helio-dvfsrc-qos.c helio-dvfsrc-ip-v2.h helio-dvfsrc-opp-mt6833.c \
    helio-dvfsrc-opp.c helio-dvfsrc-sysfs.c; do
    fix_sibling_include "$dvfsrc/$source" helio-dvfsrc-qos.h
done
fix_sibling_include "$dvfsrc/helio-dvfsrc-ip-v2.c" helio-dvfsrc-ip-v2.h
fix_sibling_include "$dvfsrc/helio-dvfsrc-ip-v2.h" mtk_dvfsrc_reg_v2.h
fix_sibling_include "$dvfsrc/helio-dvfsrc-ip-v2.h" mtk_dvfsrc_smc_reg.h
fix_sibling_include "$dvfsrc/helio-dvfsrc-mt6833.c" helio-dvfsrc-mt6833.h
fix_sibling_include "$dvfsrc/helio-dvfsrc-opp-mt6833.c" helio-dvfsrc-mt6833.h

# MACH_MT6833 also selects the MediaTek low-power module.
lpm=drivers/misc/mediatek/lpm/modules
for source in mt6833_dbg.c mt6833_dbg_lpm_fs.c mt6833_dbg_lpm_rc_fs.c mt6833_dbg_spm_fs.c; do
    fix_sibling_include "$lpm/debug/mt6833/$source" mt6833_dbg_fs_common.h
done
fix_sibling_include "$lpm/debug/mt6833/mt6833_dbg.c" mt6833_power_gs_compare.h
fix_sibling_include "$lpm/platform/mt6833/mt6833.h" mt6833_common.h

# define_trace.h re-includes these headers; their Kbuild files lack the source path.
add_trace_include() {
    local dir=$1 object=$2
    echo "Adding local trace include path for $dir/$object"
    grep -Fq "$object" "$dir/Makefile"
    printf '\nCFLAGS_%s += -I$(srctree)/$(src)\n' "$object" >> "$dir/Makefile"
}
add_trace_include drivers/gpu/drm/mediatek mtk_layering_rule_base.o
add_trace_include drivers/misc/mediatek/cache-auditor cache_ctrl.o
add_trace_include drivers/misc/mediatek/perf perf_tracker.o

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

echo '=== Begin Clang broken-pipe diagnostic (not a build step) ==='
grep SigIgn /proc/$$/status
# Deliberately close the reader early; a broken pipe here is diagnostic only.
clang --help | head -n 1 || true
echo '=== End Clang broken-pipe diagnostic ==='

# Restrict LLD's internal workers as well as Make's job count.
lld=(ld.lld --thinlto-jobs=1)
lld_help=$(ld.lld --help)
case "$lld_help" in
    *--threads=*) lld+=(--threads=1) ;;
    *--no-threads*) lld+=(--no-threads) ;;
    *) echo 'Cannot limit LLD to one thread with this toolchain' >&2; exit 1 ;;
esac
"${lld[@]}" --version
kmake=(make -j1 ARCH=arm64 CC=clang "LD=${lld[*]}" NM=llvm-nm OBJCOPY=llvm-objcopy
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

echo '=== Verify cpuidle include immediately before build ==='
cpuidle_source=drivers/cpuidle/cpuidle-mediatek.c
if ! grep -nFx '#include "dt_idle_states.h"' "$cpuidle_source" ||
    grep -nFx '#include <dt_idle_states.h>' "$cpuidle_source"; then
    echo "Expected patched include in $cpuidle_source; refusing to compile" >&2
    exit 1
fi

# Check the device tree before the longer kernel build. Image.gz-dtb will reuse it.
boot=arch/arm64/boot
dtb="$boot/dts/mediatek/evergo.dtb"
echo '=== Build evergo device tree first ==='
"${kmake[@]}" dtbs
if [[ ! -s "$dtb" ]]; then
    echo "Missing or empty evergo DTB: $dtb" >&2
    exit 1
fi

echo '=== Build kernel and DTB (one job) ==='
"${kmake[@]}" Image.gz-dtb
test -s "$boot/Image.gz"
test -s "$boot/Image.gz-dtb"

mkdir -p -- "$out"
install -m 0644 "$boot/Image.gz" "$boot/Image.gz-dtb" "$dtb" "$out/"
install -m 0644 .config "$out/kernel.config"
(cd "$out" && sha256sum Image.gz Image.gz-dtb evergo.dtb kernel.config > SHA256SUMS)
printf 'Build files (not flashable): %s\n' "$out"
