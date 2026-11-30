这是一个 OpenWrt 系统源码项目，请根据用户需求修改并提出解决方案。

1. 用户不熟悉内核。涉及内核配置等需要用户决策的事项时，先说明各选项作用并通过选择弹窗询问，不擅自决定。
2. 项目不绑定固定编译机。需要编译机时，由用户届时另行指定。当前系统为 Windows 时，仅修改源码和配置并做静态检查，不执行编译、`make defconfig`、虚拟机部署或固件升级。涉及构建时提供供用户在 Linux 环境执行的命令。
3. `config-temp` 是项目维护的配置模板，OpenWrt 的 `make` 实际读取 `.config`。在 Linux 环境构建前，将 `config-temp` 复制为 `.config`，再执行 `make defconfig`。依赖下载和最终构建命令交由用户执行。
4. 软件包等相关问题先查阅相关文档，再制定方案。
5. 确保删除项目目录、重新克隆源码并清理构建缓存后，仍可安装且功能一致。
6. `custom` 是通用分支，当前分支是硬件定制分支。合并时采纳通用更新并保留本分支专属配置和设备兼容修改；遇到冲突先向用户说明并按用户决定处理。

## 专用硬件

本分支面向 Intel Elkhart Lake J6412/J6413/J6426 平台。适配时关注以下硬件特性：

- 2 个 DDR4 SO-DIMM 插槽，支持 2400MHz，兼容 2666/3200MHz，单条最大 32GB
- 2 个 PCIe 3.0 x1 M.2 NVMe 插槽
- 第十代 Intel 核芯显卡，2 个 HDMI 1.4 和 1 个 Type-C 显示接口
- 4 个 Intel i226-V 2.5G 网口
- 4 个 USB 2.0 接口和 1 个 USB 3.0 接口
- AMI BIOS，支持来电自启、GPIO、网络唤醒和 PXE
- 主板尺寸约 120mm × 123mm

---

## 服务管理规则

> 任何涉及在 OpenWrt 上部署新程序/服务（如 nginx、samba、frp 等）时，**必须**使用 IDE 弹窗询问用户是否需要将其加入 LuCI 服务管理页面统一管理。具体实现方式查阅 [docs/services.md](docs/services.md)。

---

## LuCI 应用包开发规范

> 编写新的 `luci-app-*` 包时，**必须**先阅读 [docs/luci-app-development.md](docs/luci-app-development.md)。该文档记录了导致「包不被编译系统识别」「服务始终显示已停止」「LuCI 页面无法显示配置项」等问题的常见根因及规范写法，包括：
> - Makefile 必须包含 `BuildPackage` 签名行
> - 所有关键文件必须使用 LF 换行符
> - init.d 脚本必须始终向 procd 注册实例
> - UCI section 命名必须与 LuCI JS `NamedSection` 匹配
> - init.d 脚本文件权限
