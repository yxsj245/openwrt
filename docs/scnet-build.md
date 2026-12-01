# SCNet 构建

`x86_j6412-Specialized` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，从该分支的源码工作区启动：

```bash
cd /path/to/x86_j6412-Specialized/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，再同步源码、验证固定版本的 feeds、安装 feed 软件包链接、检查依赖并构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `x86_j6412-Specialized` 分支快进到 `origin/x86_j6412-Specialized`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。

## 作业资源评估

完整编译以 3 小时为默认参考，不是每次固定的运行时限，排队也不计入其中。审批前根据任务范围（局部验证、缓存续跑或冷启动全量编译）、同类作业的分阶段耗时、CPU 与内存用量，以及队列的资源情况，比较候选方案的预计排队时间和预计运行时间，优先选预计最早完成的组合。时限要包含初始化、构建与收尾，只留必要余量。

少申请核数或缩短时限能提高匹配回填空档的机会，但不保证优先级或排队时长。读取 Slurm 的 `Elapsed`、`AllocCPUS`、`TotalCPU` 和 `MaxRSS` 时，要区分下载、串行准备和并行编译，不能把失败前的平均利用率外推到全量构建。当前脚本的 `jobs` 为 16；选择更少核数前必须同步调整实际 `make` 并行度，并检查内存需求。缺少同类全量数据时，需要标明估算的不确定性。

## 内核补丁基线

从 `custom` 合并内核更新时，应同时核对[内核版本和源码校验和](../target/linux/generic/kernel-6.12)与[通用补丁栈](../target/linux/generic/PATCHES.md)。当前基线为 OpenWrt `v25.12.6` 的 Linux `6.12.112`。只保留旧版 `6.12.103` 的版本与校验和，会使已经按新版源码目录调整的补丁无法应用，例如工具链准备时找不到 `drivers/net/phy/mediatek/mtk-ge-soc.c`。这是源码版本不一致，无需修改 SCNet 脚本或跳过补丁。
