# SCNet 构建

`x86_j6412-Specialized` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，从该分支的源码工作区启动：

```bash
cd /path/to/x86_j6412-Specialized/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，再同步源码、验证固定版本的 feeds、安装 feed 软件包链接、检查依赖并构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `x86_j6412-Specialized` 分支快进到 `origin/x86_j6412-Specialized`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。
