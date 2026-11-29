这是一个openwrt系统源码文件，请你根据我的需求进行修改和提出解决方案。
1. 由于我不懂内核，所以当我提出需求的时候你需要充分阅读把所有涉及相关决策的地方使用IDE选择弹窗让我选择并详细描述每个选择的作用，不要擅自做主。
2. 项目不绑定固定编译机。需要使用编译机时，由用户届时另行指定。当前系统为 Windows 时，仅修改源码和配置并做静态检查，不执行编译、`make defconfig`、虚拟机部署或固件升级。涉及构建时提供供用户在 Linux 环境执行的命令。
3. `config-temp` 是项目维护的配置模板，OpenWrt 的 `make` 实际读取 `.config`。在 Linux 环境构建前，将 `config-temp` 复制为 `.config`，再执行 `make defconfig`。
4. 要擅用联网搜索，遇到软件包等相关问题时请先联网搜索相关文档，在计划方案。
5. 所有操作必须确保，我删除项目目录后续通过克隆源代码后清除构建缓存后也能安装成功并且功能一致正常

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
