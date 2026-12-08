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

# Give vendor drivers and trace generators access to their local headers
# without rewriting Xiaomi's C sources or changing global search paths.
add_kbuild_include() {
    local dir=$1 object=${2:-} flags=ccflags-y
    local makefile="$dir/Makefile"
    if [[ -n "$object" ]]; then
        grep -Fq "$object" "$makefile"
        flags="CFLAGS_$object"
    else
        test -f "$makefile"
    fi
    printf 'Adding local header path: %s (%s)\n' "$dir" "$flags"
    printf '\n%s += -I$(srctree)/$(src)\n' "$flags" >> "$makefile"
}

echo '=== Add Kbuild local header paths ==='
add_kbuild_include drivers/clk/mediatek clkdbg-mt6833.o
add_kbuild_include drivers/cpuidle cpuidle-mediatek.o
add_kbuild_include drivers/gpu/drm/mediatek mtk_drm_mmp.o
add_kbuild_include drivers/gpu/drm/mediatek mtk_layering_rule_base.o
# The platform's mach/mt_iommu.h re-includes a private IOMMU driver header.
add_kbuild_include drivers/iommu mtk_iommu_v2.o
add_kbuild_include drivers/misc/mediatek/cache-auditor cache_ctrl.o
add_kbuild_include drivers/misc/mediatek/perf perf_tracker.o

# Several objects in each of these MediaTek directories use sibling headers.
add_kbuild_include drivers/devfreq/helio-dvfsrc-v3
add_kbuild_include drivers/misc/mediatek/lpm/modules/debug/mt6833
add_kbuild_include drivers/misc/mediatek/lpm/modules/platform/mt6833

# Keep these paths scoped to the Kbuild directories that own the failing objects.
# Some Makefiles build objects in subdirectories without recursing into them
# (e.g. ComboA, UFS and eara_thermal), so use the owning Makefile, not the .o path.
add_kbuild_include drivers/pinctrl/mediatek pinctrl-mtk-common-v2_debug.o
add_kbuild_include drivers/misc/mediatek/base/power/slbc
add_kbuild_include drivers/misc/mediatek/cameraisp/src/mt6853
add_kbuild_include drivers/misc/mediatek/mmdvfs
add_kbuild_include drivers/misc/mediatek/twam spmtwam.o
add_kbuild_include drivers/misc/mediatek/tee_sanity tee_sanity.o
add_kbuild_include drivers/mmc/host/mediatek/ComboA
add_kbuild_include drivers/misc/mediatek/debug_latch/cache_parity cache_parity.o
add_kbuild_include drivers/misc/mediatek/debug_latch/plat_dbg_info plat_dbg_info.o
add_kbuild_include drivers/misc/mediatek/ccu/src/mt6833
add_kbuild_include drivers/misc/mediatek/dbgtop dbgtop.o
add_kbuild_include drivers/misc/mediatek/devmpu devmpu.o
add_kbuild_include drivers/misc/mediatek/lpm/modules/debug/common mtk_lpm_pwr_gs_common.o
add_kbuild_include drivers/misc/mediatek/typec/tcpc
add_kbuild_include drivers/misc/mediatek/typec/u3_switch usb_switch.o
add_kbuild_include drivers/staging/android/ion
add_kbuild_include drivers/misc/mediatek/mdp/mt6833 mdp.o
add_kbuild_include drivers/misc/mediatek/eccci
add_kbuild_include drivers/power/supply/mediatek/battery
add_kbuild_include drivers/misc/mediatek/lpm/mtk_lpm_fs mtk_lp_kernfs.o
add_kbuild_include drivers/misc/mediatek/lpm/platform
add_kbuild_include drivers/misc/mediatek/base/power/ppm_v3/src/mach/mt6853
add_kbuild_include drivers/misc/mediatek/base/power/swpm_v1/mt6833 mtk_swpm_platform.o
add_kbuild_include drivers/misc/mediatek/timer/timesync mtk_sys_timer.o
add_kbuild_include drivers/watchdog/mediatek/wdt/common/wdt_v2 mtk_wdt_v2.o
add_kbuild_include drivers/misc/mediatek/smi smi_drv.o
add_kbuild_include drivers/spmi mtk-dbg.o
add_kbuild_include drivers/spmi mtk-pmif.o
add_kbuild_include drivers/misc/mediatek/sspm/v2
add_kbuild_include drivers/misc/mediatek/performance/eara_thermal thermal_budget_platform.o
add_kbuild_include drivers/scsi/ufs
add_kbuild_include drivers/misc/mediatek/vow/v02 vow.o
add_kbuild_include drivers/misc/mediatek/vow/mt6853 vow_hw.o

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

run_logged_build() {
    local rc
    # tee reads the full stream; pipefail preserves a failed make exit status.
    if "${kmake[@]}" "$@" 2>&1 | tee "$work/compile.log"; then
        return 0
    else
        rc=$?
        echo '=== Missing include summary ==='
        python3 "$root/scripts/summarize-missing-includes.py" "$work/compile.log" ||
            echo 'Unable to summarize build log' >&2
        return "$rc"
    fi
}

# Check the device tree before the longer kernel build. Image.gz-dtb will reuse it.
boot=arch/arm64/boot
dtb="$boot/dts/mediatek/evergo.dtb"
echo '=== Build evergo device tree first ==='
run_logged_build dtbs
if [[ ! -s "$dtb" ]]; then
    echo "Missing or empty evergo DTB: $dtb" >&2
    exit 1
fi

echo '=== Build kernel and DTB (one job) ==='
if [[ ${KEEP_GOING:-false} == true ]]; then
    echo 'Collecting errors from independent build targets (make --keep-going)'
    run_logged_build --keep-going Image.gz-dtb
else
    run_logged_build Image.gz-dtb
fi
test -s "$boot/Image.gz"
test -s "$boot/Image.gz-dtb"

mkdir -p -- "$out"
install -m 0644 "$boot/Image.gz" "$boot/Image.gz-dtb" "$dtb" "$out/"
install -m 0644 .config "$out/kernel.config"
(cd "$out" && sha256sum Image.gz Image.gz-dtb evergo.dtb kernel.config > SHA256SUMS)
printf 'Build files (not flashable): %s\n' "$out"
