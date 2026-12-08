# Redmi Note 11 5G（evergo）内核构建

**目标设备是 Redmi Note 11 5G，代号 `evergo`。不适用于 Redmi Note 11 4G。**

以 Xiaomi 的 `evergo-r-oss`（Android R 源码，Linux 4.14.186）为基线，集成非 GKI 的 KernelSU v0.9.5（kprobe 模式），并合入 [Droidspaces-OSS v6.5.0](https://github.com/ravindu644/Droidspaces-OSS/tree/v6.5.0) 所需的内核配置。Droidspaces 运行时需单独安装，当前未验证真机兼容性。

## 在 GitHub Actions 构建

1. Fork 仓库，确认 GitHub Actions 已启用。
2. 进入 **Actions → Build Kernel → Run workflow**，选择包含最新改动的分支。
3. 构建成功后，在该次运行的 **Artifacts** 下载 `evergo-kernel-kernelsu-droidspaces`。

| 文件 | 用途 |
| --- | --- |
| `Image.gz` | 压缩后的内核，不含附加 DTB |
| `Image.gz-dtb` | 压缩后的内核，末尾附加 evergo DTB |
| `evergo.dtb` | 单独的设备树二进制 |
| `kernel.config` | Kconfig 处理后的实际编译配置 |
| `SHA256SUMS` | 解压后可用 `sha256sum -c SHA256SUMS` 核对文件 |

Actions 不下载或打包管理器 APK。如需使用，可从 [KernelSU v0.9.5 官方发布页](https://github.com/tiann/KernelSU/releases/tag/v0.9.5) 手动下载 `KernelSU_v0.9.5_11872-release.apk`。

`actions/checkout@v5` 和 `actions/upload-artifact@v6` 直接使用 Node.js 24。构建入口为 `build-local.sh`，由 Actions 自动调用，无需在本地执行。脚本参照 Xiaomi 的 `build.config.mtk.aarch64` 选用 Android Clang r383902 和 AOSP 交叉工具链，并校验配置片段的设置确实进入最终 `.config`。内核构建使用 `make -j1`，链接器和 ThinLTO 也限制为单线程；因此构建会比并行模式慢。

## 刷机前必读

**Actions 下载的 ZIP 不是刷机包，`Image.gz-dtb` 也不是 `boot.img`。不要将它改名后用 `fastboot flash boot`，也不要刷旧版工作流生成的 AnyKernel3 ZIP。** 旧 ZIP 使用的是 AnyKernel3 的示例设备分区配置，现已移除。新工作流不生成可直接刷入的镜像。

如果要在真机使用，先确认设备代号为 `evergo`，备份当前 ROM 对应的原厂 `boot.img` 和重要数据，并准备好恢复路径。制作启动镜像时，应根据该 ROM 原始镜像的内核压缩、DTB 位置、boot header 和 AVB 布局决定如何重打包；A/B 设备也要确认目标槽位。仅凭本仓库的源码分支无法判断其他 ROM 版本是否兼容，也不能保证厂商模块可以加载。

首次启动后，再用手动安装的 KernelSU 管理器确认内核接入正常，并用 Droidspaces 的 **Settings → Requirements → Check Requirements** 检查容器功能。当前只合并配置，未合入 Droidspaces 文档的非 GKI 补丁，不能据此保证 NAT 或 cgroup 功能正常。Linux 4.14 和 KernelSU 0.9.5 都较旧，建议只在能恢复的设备上测试。
