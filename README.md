# Redmi Note 11 5G (evergo) Custom Kernel

基于 Xiaomi 开源内核 `evergo-r-oss` (Linux 4.14.186)，集成：

- **KernelSU v0.9.5** — 内核级 Root 方案 (非GKI最后支持版本)
- **Droidspaces-OSS** — 轻量级 LXC 容器运行时支持
- **ReSukiSU v4.2.0-rc1** — Root 管理器 APK

## 使用方法

### 1. Fork 本仓库
### 2. 进入 Actions 页面，运行 `Build Kernel` 工作流
### 3. 下载 Artifacts 中的 `boot.img` 和 `ReSukiSU.apk`
### 4. 刷入

```bash
fastboot flash boot boot.img
fastboot reboot
```

### 5. 安装 ReSukiSU 管理器

刷入内核后，安装 `ReSukiSU.apk` 来管理 Root 权限。

## 技术细节

| 项目 | 版本 |
|------|------|
| 内核版本 | 4.14.186 |
| 设备代号 | evergo |
| SoC | MediaTek MT6833 (Dimensity 700) |
| KernelSU | v0.9.5 (kprobe 模式) |
| Droidspaces | v6.5.0 配置兼容 |
| Root 管理器 | ReSukiSU v4.2.0-rc1 |
