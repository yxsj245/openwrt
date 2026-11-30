# OpenWrt 定制分支

`custom` 分支已合入上游正式版 [`v25.12.6`](https://github.com/openwrt/openwrt/releases/tag/v25.12.6)，保留项目的 x86/64 配置与定制软件包。

## 在 Linux 上编译

从仓库根目录执行以下命令。已有自定义 `.config` 时，请先备份再复制配置模板。

```bash
./scripts/feeds update -a
./scripts/feeds install -a
cp config-temp .config
make defconfig
# 如需交互式调整 x86/64 编译参数
make menuconfig
# 下载依赖
make download -j"$(nproc)"
set -o pipefail
LDFLAGS="-fuse-ld=lld" make -j"$(nproc)" V=s 2>&1 | tee build.log
```

## 清理缓存

```bash
make clean
```

清理后按上面的编译步骤重新构建，并重新执行 `make defconfig`。
