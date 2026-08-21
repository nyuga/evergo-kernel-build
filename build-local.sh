#!/bin/bash
# 本地编译脚本 - Redmi Note 11 5G (evergo) 内核
# 集成 KernelSU + Droidspaces 支持
# 需要: aarch64-linux-gnu-gcc, bc, bison, flex, libssl-dev

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
KERNEL_DIR="$SCRIPT_DIR/kernel"
JOBS=$(nproc 2>/dev/null || echo 4)

echo "========================================"
echo " EverGo Kernel Builder"
echo " KernelSU + Droidspaces"
echo "========================================"
echo ""

# Step 1: Clone kernel
if [ ! -d "$KERNEL_DIR" ]; then
    echo "[1/6] Cloning kernel source..."
    git clone --depth=1 -b evergo-r-oss \
        https://github.com/MiCode/Xiaomi_Kernel_OpenSource.git "$KERNEL_DIR"
else
    echo "[1/6] Kernel source already exists, skipping..."
fi

cd "$KERNEL_DIR"

# Step 2: Integrate KernelSU
if [ ! -d "drivers/kernelsu" ]; then
    echo "[2/6] Integrating KernelSU v0.9.5..."
    curl -LSs "https://raw.githubusercontent.com/tiann/KernelSU/v0.9.5/kernel/setup.sh" | bash -s v0.9.5
else
    echo "[2/6] KernelSU already integrated, skipping..."
fi

# Step 3: Apply config
echo "[3/6] Applying Droidspaces + KernelSU config..."
CONFIG_FILE="arch/arm64/configs/evergo_defconfig"

# Check if our configs are already appended
if ! grep -q "Droidspaces" "$CONFIG_FILE"; then
    cat >> "$CONFIG_FILE" << 'FRAGMENT'

# ===== KernelSU =====
CONFIG_KPROBES=y
CONFIG_HAVE_KPROBES=y
CONFIG_KPROBE_EVENTS=y
CONFIG_KSU=y

# ===== Droidspaces: Core namespaces =====
CONFIG_NAMESPACES=y
CONFIG_UTS_NS=y
CONFIG_IPC_NS=y
CONFIG_PID_NS=y
CONFIG_NET_NS=y
CONFIG_USER_NS=y

# ===== Droidspaces: Cgroups =====
CONFIG_CGROUPS=y
CONFIG_CGROUP_DEVICE=y
CONFIG_CGROUP_PIDS=y
CONFIG_MEMCG=y
CONFIG_MEMCG_SWAP=y
CONFIG_CGROUP_SCHED=y
CONFIG_FAIR_GROUP_SCHED=y
CONFIG_CGROUP_FREEZER=y
CONFIG_CGROUP_NET_PRIO=y

# ===== Droidspaces: Seccomp =====
CONFIG_SECCOMP=y
CONFIG_SECCOMP_FILTER=y

# ===== Droidspaces: IPC =====
CONFIG_SYSVIPC=y
CONFIG_POSIX_MQUEUE=y

# ===== Droidspaces: Device filesystem =====
CONFIG_DEVTMPFS=y
CONFIG_DEVTMPFS_MOUNT=y

# ===== Droidspaces: OverlayFS (volatile mode) =====
CONFIG_OVERLAY_FS=y

# ===== Droidspaces: tmpfs ACL/xattr =====
CONFIG_TMPFS_POSIX_ACL=y
CONFIG_TMPFS_XATTR=y

# ===== Droidspaces: Firmware loading =====
CONFIG_FW_LOADER=y
CONFIG_FW_LOADER_USER_HELPER=y
CONFIG_FW_LOADER_COMPRESS=y

# ===== Droidspaces: Network isolation (NAT mode) =====
CONFIG_VETH=y
CONFIG_BRIDGE=y
CONFIG_NETFILTER=y
CONFIG_BRIDGE_NETFILTER=y
CONFIG_NETFILTER_ADVANCED=y
CONFIG_NF_CONNTRACK=y
CONFIG_IP_NF_IPTABLES=y
CONFIG_IP_NF_FILTER=y
CONFIG_NF_NAT=y
CONFIG_NF_TABLES=y
CONFIG_IP_NF_TARGET_MASQUERADE=y
CONFIG_NETFILTER_XT_TARGET_MASQUERADE=y
CONFIG_NETFILTER_XT_TARGET_TCPMSS=y
CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y
CONFIG_NF_CONNTRACK_NETLINK=y
CONFIG_NF_NAT_REDIRECT=y
CONFIG_IP_ADVANCED_ROUTER=y
CONFIG_IP_MULTIPLE_TABLES=y

# ===== Droidspaces: Legacy compat =====
CONFIG_NF_CONNTRACK_IPV4=y
CONFIG_NF_NAT_IPV4=y
CONFIG_IP_NF_NAT=y

# ===== Droidspaces: Loop device =====
CONFIG_BLK_DEV_LOOP=y

# ===== Droidspaces: ext4 =====
CONFIG_EXT4_FS=y

# ===== Droidspaces: Networking base =====
CONFIG_INET=y
CONFIG_PACKET=y
CONFIG_UNIX=y
FRAGMENT
    echo "  Config fragment applied"
else
    echo "  Config already applied, skipping"
fi

# Step 4: Build
echo "[4/6] Building kernel..."
export ARCH=arm64
export SUBARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

make evergo_defconfig

echo ""
echo "=== Key config verification ==="
grep -E "CONFIG_KSU|CONFIG_KPROBES|CONFIG_NAMESPACES|CONFIG_PID_NS|CONFIG_NET_NS|CONFIG_CGROUPS|CONFIG_SECCOMP|CONFIG_OVERLAY_FS|CONFIG_VETH|CONFIG_DEVTMPFS|CONFIG_USER_NS|CONFIG_SYSVIPC|CONFIG_POSIX_MQUEUE" .config || true
echo ""

make -j"$JOBS" Image.gz-dtb

# Step 5: Verify
echo "[5/6] Verifying build..."
if [ -f arch/arm64/boot/Image.gz-dtb ]; then
    echo "  ✅ Image.gz-dtb built successfully!"
    ls -lh arch/arm64/boot/Image.gz-dtb
else
    echo "  ❌ Build failed!"
    exit 1
fi

# Step 6: Package
echo "[6/6] Packaging with AnyKernel3..."
cd "$SCRIPT_DIR"
if [ ! -d "AnyKernel3" ]; then
    git clone --depth=1 https://github.com/osm0sis/AnyKernel3.git
fi

cp kernel/arch/arm64/boot/Image.gz-dtb AnyKernel3/
cd AnyKernel3
sed -i 's/do\.device\.name1=.*/do.device.name1=evergo/' anykernel.sh
sed -i 's/do\.device\.name2=.*/do.device.name2=Redmi Note 11 5G/' anykernel.sh
sed -i 's/kernel\.string=.*/kernel.string=EverGo-KSU-Droidspaces/' anykernel.sh

ZIP_NAME="EverGo-Kernel-KSU-Droidspaces-$(date +%Y%m%d).zip"
zip -r9 "$SCRIPT_DIR/$ZIP_NAME" . -x '.git*' 'README.md' 'LICENSE.md'

echo ""
echo "========================================"
echo " ✅ BUILD COMPLETE!"
echo "========================================"
echo ""
echo " Output: $ZIP_NAME"
ls -lh "$SCRIPT_DIR/$ZIP_NAME"
echo ""
echo " 刷入方法:"
echo " 1. 进入 Recovery (TWRP)"
echo " 2. 刷入 $ZIP_NAME"
echo " 3. 重启后安装 ReSukiSU APK"
echo ""
echo " ReSukiSU 下载:"
echo " https://github.com/ReSukiSU/ReSukiSU/releases/tag/v4.2.0-rc1"
echo ""
