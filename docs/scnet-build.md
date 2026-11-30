# SCNet 构建

`custom` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，可从脚本目录启动：

```bash
cd /public/home/acnlmbsejg/OpenWrt/openwrt-custom/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，再执行源码同步、依赖检查与构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `custom` 分支快进到 `origin/custom`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。
