# SCNet 构建

`custom` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，可从脚本目录启动：

```bash
cd /public/home/acnlmbsejg/OpenWrt/openwrt-custom/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，再执行源码同步、依赖检查、feeds 验证与安装，并从 `config-temp` 生成 `.config` 后构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `custom` 分支快进到 `origin/custom`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。

## 计算节点联网

在 SCNet 正式编译时，必须让执行构建的计算节点联网。在同一作业内检查源码站点和依赖下载端点，探测失败就停止；登录节点、准备作业和共享缓存不能替代该检查。`http_proxy` 不会代理 Git 的 SSH 连接，使用 SSH 远端时需另行确认，优先使用经核对的 HTTPS 远端。

以下是昆山普通作业的 `plan_job.command` 示例，不保存到仓库。将入口替换为作业使用的实际路径，并补充本次构建所需端点：

```bash
set +x
if ! IFS= read -r proxy_url < "$HOME/.config/proxy-url" || [ -z "$proxy_url" ]; then
    printf '%s\n' 'Compute-node proxy is not configured; build not started.' >&2
    exit 1
fi
export http_proxy="$proxy_url" https_proxy="$proxy_url" ftp_proxy="$proxy_url"
unset proxy_url
for url in 'https://git.openwrt.org/feed/packages.git/info/refs?service=git-upload-pack' 'https://sources.openwrt.org/'; do
    if ! curl -fsL --connect-timeout 10 --max-time 30 -o /dev/null "$url" 2>/dev/null; then
        printf 'Compute-node network check failed for %s; build not started.\n' "$url" >&2
        exit 1
    fi
done
exec /bin/bash /absolute/verified/source/scripts/SCNet/run.sh
```

代理仅在当次审批的作业命令中设置，不把代理值写入预览、仓库或日志。当前托管入口不能附加代理初始化，正式构建改用联网的普通作业；如还要求同作业重试，先说明限制，不默认离线。

## 作业资源

编译并行度默认是 16，可用 `SCNET_BUILD_JOBS` 覆盖，值应为正整数并与作业申请的 CPU 核数匹配。例如，8 核作业可使用 `SCNET_BUILD_JOBS=8 bash ./run.sh`。完整编译的运行时限可参考 3 小时，不包含排队；缓存续跑或局部验证应根据改动范围、已有构建耗时和队列情况另行评估。

## 昆山环境兼容

- 在 Slurm 节点上，若未预设 `GOTMPDIR` 且 `/tmp` 为 ext4、XFS 或 Btrfs，脚本会为 Go 建立独立的临时目录，退出时清理。由于 Go feed 会取消导出 `GOTMPDIR`，脚本也通过 `make TMPDIR=…` 传入同一路径；不改 `TMP_DIR`，长期缓存和构建产物仍留在共享盘。
- 固件构建失败且日志明确命中本工作区的 `tmp/stage-*` 清理或 Go 的 `tmp/go-build*` 清理 `Device or resource busy` 错误时，脚本利用现有缓存续跑，最多三次尝试，等待分别为 5 秒和 10 秒。普通编译失败或日志写入失败不会被重试，每次尝试有独立日志。
- `custom` 默认不启用 `miniupnpd`。只有实际生成的 `.config` 选中 `miniupnpd-iptables` 或 `miniupnpd-nftables` 时才执行安装能力探针；若宿主 `install -D ... -t` 无法创建目标目录，则只在该软件包的安装步骤启用兼容处理。
- 使用 GLIBC 2.33 时，核对实际计算节点的运行库和构建模块 GCC 使用的头文件。切换宿主 GLIBC 时不要复用旧环境生成的 `build_dir`、`staging_dir` 和产物，可单独准备下载缓存。json-c 的 CMake 探针按实际使用顺序联合检测 `locale.h` 与 `xlocale.h`，不按 GLIBC 版本一律屏蔽 `xlocale.h`。

## 源码与固件权限

作业目录可设为 `0700`，但克隆、检出和解包源码前就要设置 `umask 022`。不要递归收紧源码权限，构建阶段重设 `umask` 无法修复已有文件。SCNet 入口会检查基础包两个代表性源码路径，发现异常即停止。

验收时在最终镜像核对 `/bin`、`/sbin` 为 `0755`，`/etc/passwd`、`/etc/group`、`/etc/hosts`、`/etc/ethers` 为 `0644`，`/etc/shadow` 为 `0600`。若选用 QoSmate，还应确认 `/usr/libexec/rpcd/luci.qosmate` 和 `/usr/libexec/rpcd/luci.qosmate_stats` 为 `0755`，使 `rpcd` 能执行并注册这两个后端。
