# SCNet 构建

`x86_j6412-Specialized` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，从该分支的源码工作区启动：

```bash
cd /path/to/x86_j6412-Specialized/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，同步源码、检查依赖、验证固定版本的 feeds 并安装 feed 软件包链接，然后从 `config-temp` 生成 `.config` 并构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `x86_j6412-Specialized` 分支快进到 `origin/x86_j6412-Specialized`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。

## 按需使用网络代理

脚本不再读取代理配置文件，也不会设置或清除代理环境变量。无需代理时直接运行；需要代理时，在作业命令中临时传入环境变量。从脚本目录运行，例如：

```bash
proxy_url='http://proxy.example.com:7890'
http_proxy="$proxy_url" https_proxy="$proxy_url" ftp_proxy="$proxy_url" bash ./run.sh
```

将示例地址替换为作业节点可访问的代理地址。这些变量只传给本次脚本及其子进程，供 Git、feeds 和下载工具使用。不要将代理凭据写入仓库或作业日志。

## 作业资源评估

完整编译以 3 小时为默认参考，不是每次固定的运行时限，排队也不计入其中。审批前根据任务范围（局部验证、缓存续跑或冷启动全量编译）、同类作业的分阶段耗时、CPU 与内存用量，以及队列的资源情况，比较候选方案的预计排队时间和预计运行时间，优先选预计最早完成的组合。时限要包含初始化、构建与收尾，只留必要余量。

少申请核数或缩短时限能提高匹配回填空档的机会，但不保证优先级或排队时长。读取 Slurm 的 `Elapsed`、`AllocCPUS`、`TotalCPU` 和 `MaxRSS` 时，要区分下载、串行准备和并行编译，不能把失败前的平均利用率外推到全量构建。脚本默认 `jobs=16`，并允许通过 `SCNET_BUILD_JOBS` 覆盖；该值必须与审批申请的核数匹配，并检查内存需求。缺少同类全量数据时，需要标明估算的不确定性。

## Parastor 暂存清理重试

固件阶段会在 Slurm 节点检查 `/tmp` 的文件系统类型。确认是 ext4、XFS 或 Btrfs，且没有预设 `GOTMPDIR` 时，脚本为 Go 创建独立临时目录，退出时清理；否则沿用原设置。只隔离 Go 的短期工作文件，OpenWrt 的暂存目录、Go 构建缓存和固件输出仍留在共享盘。

固件阶段最多执行三次。只有单次 `make` 失败、日志完整写入，且明确报告本工作区 `tmp/stage-*` 的 `rm` 或 `tmp/go-build*` 的 Go `unlinkat` 返回 `Device or resource busy` 时，脚本才分别等待 5 秒和 10 秒后利用现有缓存续跑。每次尝试单独记日志并追加到主构建日志。单独出现的编译失败、其他路径的错误、日志写入失败或达到重试上限都不会被当作成功。

## miniupnpd 安装兼容

本分支默认启用 `miniupnpd-nftables`。只有实际生成的 `.config` 启用了 `miniupnpd-iptables` 或 `miniupnpd-nftables`，脚本才检测宿主 `install -D -t` 能否创建缺失的目标目录。如果不能，但分别建目录再安装能通过，脚本只在 miniupnpd 构建目录内为对应安装命令补建目录。兼容处理随作业结束清理，不更改系统 `install`、feeds 源码或 OpenWrt 软件包配置。

## 从成功构建增量重打镜像

仅修改不影响 ABI 的包内容或镜像规则时，可以在同一源码树和模块环境复用上一次成功的构建。先校验源码版本、`.config`、feeds 提交和旧产物校验和，保留旧固件，确认没有其他作业同时写入该源码树。此模式只适用于已配置且缓存完整的工作区；更改了内核、工具链、包依赖或配置时，仍使用完整构建入口。

本次 x86 EFI 回归修复的顺序是：给已核验的源码应用补丁，仅重打 `nic-tuning-gaming` 和 `nlbwmon-fix`，再依次执行 `package/install` 和 x86 的 `image/install`，最后生成软件包索引、镜像清单和 `sha256sums`。镜像阶段必须重新执行：只编出 APK 不代表生成了新固件。不删除 `dl`、`build_dir`、`staging_dir` 或 `.ccache`，不重新拉取 feeds。验收步骤见 [EFI 与服务回归核查](x86-efi-regressions.md)。

## 内核补丁基线

当前基线为 OpenWrt `v25.12.7` 的 Linux `6.12.122`。从 `custom` 合并内核更新时，应同时核对[内核版本和源码校验和](../target/linux/generic/kernel-6.12)与[通用补丁栈](../target/linux/generic/PATCHES.md)，不能混用旧版内核源码和新版补丁。内核更新后应走完整构建入口，不使用增量重打镜像流程。
