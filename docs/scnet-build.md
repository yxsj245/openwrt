# SCNet 构建

`custom` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，可从脚本目录启动：

```bash
cd /public/home/acnlmbsejg/OpenWrt/openwrt-custom/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，再执行源码同步、依赖检查、feeds 更新与安装，并从 `config-temp` 生成 `.config` 后构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `custom` 分支快进到 `origin/custom`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。

## 按需使用网络代理

脚本不再读取代理配置文件，也不会设置或清除代理环境变量。无需代理时直接运行；需要代理时，在作业命令中临时传入环境变量。从脚本目录运行，例如：

```bash
proxy_url='http://proxy.example.com:7890'
http_proxy="$proxy_url" https_proxy="$proxy_url" ftp_proxy="$proxy_url" bash ./run.sh
```

将示例地址替换为作业节点可访问的代理地址。这些变量只传给本次脚本及其子进程，供 Git、feeds 和下载工具使用。不要将代理凭据写入仓库或作业日志。

## 作业资源

编译并行度默认是 16，可用 `SCNET_BUILD_JOBS` 覆盖，值应为正整数并与作业申请的 CPU 核数匹配。例如，8 核作业可使用 `SCNET_BUILD_JOBS=8 bash ./run.sh`。完整编译的运行时限可参考 3 小时，不包含排队；缓存续跑或局部验证应根据改动范围、已有构建耗时和队列情况另行评估。

## 昆山环境兼容

- 在 Slurm 节点上，若未预设 `GOTMPDIR` 且 `/tmp` 为 ext4、XFS 或 Btrfs，脚本会为 Go 建立独立的临时目录，退出时清理。长期构建缓存仍保留在工作区。
- 固件构建失败且日志明确命中本工作区的 `tmp/stage-*` 清理或 Go 的 `tmp/go-build*` 清理 `Device or resource busy` 错误时，脚本利用现有缓存续跑，最多三次尝试，等待分别为 5 秒和 10 秒。普通编译失败或日志写入失败不会被重试，每次尝试有独立日志。
- `custom` 默认不启用 `miniupnpd`。只有实际生成的 `.config` 选中 `miniupnpd-iptables` 或 `miniupnpd-nftables` 时才执行安装能力探针；若宿主 `install -D ... -t` 无法创建目标目录，则只在该软件包的安装步骤启用兼容处理。
