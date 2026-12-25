# SCNet 构建

`x86_j6412-Specialized` 分支的 SCNet 构建入口在 [`scripts/SCNet/run.sh`](../scripts/SCNet/run.sh)。在 SCNet 作业环境中，从该分支的源码工作区启动：

```bash
cd /path/to/x86_j6412-Specialized/scripts/SCNet && bash ./run.sh
```

脚本根据自身位置进入 OpenWrt 源码根目录，同步源码、检查依赖、验证固定版本的 feeds 并安装 feed 软件包链接，然后从 `config-temp` 生成 `.config` 并构建。不要在登录节点直接运行完整编译。

源码同步只允许将当前 `x86_j6412-Specialized` 分支快进到 `origin/x86_j6412-Specialized`。如果本地提交领先或分叉，或者更新会覆盖工作区改动，构建会停止。请先检查 Git 状态并处理改动，不要为了继续构建而丢弃修改。

构建日志仍写入 `/public/home/acnlmbsejg/OpenWrt/log`，x86-64 固件仍输出到源码根目录下的 `bin/targets/x86/64/`。

## 计算节点联网

在 SCNet 正式编译时，必须让**执行构建的计算节点**联网。即使已经在登录节点或准备作业下载过源码，也要在正式作业的命令中配置目标区域的代理，并在同一作业内先检查源码站点和依赖下载端点。探测失败就停止，不消耗剩余机时继续离线编译。共享缓存只用于加速，不能替代联网。源码仓库的 `origin` 若使用 SSH，需另行确认该传输方式通过获批网络可用；可用 HTTPS 的仓库优先在作业检出目录使用经核对的 HTTPS 远端，`http_proxy` 不会自动代理 SSH。

昆山普通作业从独立作业目录运行。下例是提交给 `plan_job.command` 的命令，不是要保存到仓库的脚本；将入口替换为作业目录中经核对的实际路径，并按本次构建补充需要检查的依赖端点。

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

代理仅由本次获批的作业命令设置，由探测和构建进程继承。不把代理初始化写入构建脚本，不把代理值写入审批预览、仓库或日志。当前昆山托管重试入口只接受固定命令，不能附加代理初始化；正式构建默认选能联网的普通作业。若同时要求保留 allocation 并在同一作业内重试，先说明当前入口的限制，不静默退回离线，也不在审批后补写代理。

## 作业资源评估

完整编译以 3 小时为默认参考，不是每次固定的运行时限，排队也不计入其中。审批前根据任务范围（局部验证、缓存续跑或冷启动全量编译）、同类作业的分阶段耗时、CPU 与内存用量，以及队列的资源情况，比较候选方案的预计排队时间和预计运行时间，优先选预计最早完成的组合。时限要包含初始化、构建与收尾，只留必要余量。

少申请核数或缩短时限能提高匹配回填空档的机会，但不保证优先级或排队时长。读取 Slurm 的 `Elapsed`、`AllocCPUS`、`TotalCPU` 和 `MaxRSS` 时，要区分下载、串行准备和并行编译，不能把失败前的平均利用率外推到全量构建。脚本默认 `jobs=16`，并允许通过 `SCNET_BUILD_JOBS` 覆盖；该值必须与审批申请的核数匹配，并检查内存需求。缺少同类全量数据时，需要标明估算的不确定性。

## GLIBC 2.33 与双分支兼容

在昆山使用 GLIBC 2.33 时，先用 `whichpartition` 确认队列支持，再通过 SCNet 作业预检选择 GLIBC 2.33 和独占节点。计算节点上既要用 `getconf GNU_LIBC_VERSION` 检查运行库，也要在加载实际构建模块后，用 `gcc -dM -E -include features.h -x c /dev/null` 核对 GCC 看到的 `__GLIBC__` 和 `__GLIBC_MINOR__`。宿主 GLIBC 的选择不改变两分支固件的 musl 目标工具链。

两分支脚本的 GRUB/APK 旧宿主参数和失败配置清理已经限定为 GLIBC 2.17，2.33 不会执行，不必为了新环境删除 2.17 的支持。昆山作业 `132625592` 实测 GLIBC 运行库和 GCC 12.2.0 使用的头文件都是 2.33；fakeroot 的 `fts.h` 和 mtd-utils 的 UBIFS `__unused` 探针都通过，现有脚本会自动跳过对应补救。GNU as 2.28 仍未通过 libdeflate 的三项指令探针，coreutils 8.22 的 `install -D -t` 仍不会创建缺失的目录，工作盘仍是 Parastor（节点 `/tmp` 为 ext4）。因此保留汇编器、`install` 和共享盘补救；Dropbear/glib2 的 LTO 例外也不能仅因宿主升级而删除。

首次切换环境时，不要带入旧 GLIBC 环境生成的 `build_dir`、`staging_dir` 或输出目录；可单独准备 `dl` 输入缓存。分别用各自的 `config-temp` 生成配置，不要把 J6412 的仅 ext4 配置套给 `custom`。作业根目录可设为 `0700`；运行 feeds 或 `make defconfig` 前仍要设置 `umask 022`，不要用 `FORCE=1` 绕过检查。正式作业仍须按上文检查计算节点联网。

单独预下载时也要先做汇编器探针：`make download` 可能先构建宿主 zstd 和 libdeflate。若探针失败，按构建入口一样给 `tools/libdeflate/compile` 传入对应的 `HOST_EXTRA_CFLAGS`，构建成功后再执行 `make download`；不要将这些参数用于目标固件工具链。

`make download` 成功不代表全量构建可以完全离线。作业 `132630296` 实测还需准备 `libiconv`、`libunistring`、`gnulib-l10n`、`libxml2`、`libpcap`、`gettext` 和 Go 的源码归档，按对应 Makefile 的摘要核验后放入 `dl/`。Docker Compose 的源码不包含 vendor 目录；在联网的准备环境中，按同版源码的 `go.mod`、`go.sum` 填充 `dl/go-mod-cache/`，并用 `GOPROXY=off go mod download all` 验证缓存完整性。Rust stage0 需从 Rust 源码的 `src/stage0` 读取并验证引导归档，再放入 `dl/rustc/<日期>/`。同作业验证了 json-c 的 `xlocale.h` 修复：CMake 应按使用顺序联合检测 `locale.h` 和 `xlocale.h`，而不是按 GLIBC 版本一律屏蔽后者。

## Parastor 暂存清理重试

固件阶段会在 Slurm 节点检查 `/tmp` 的文件系统类型。确认是 ext4、XFS 或 Btrfs，且没有预设 `GOTMPDIR` 时，脚本创建独立临时目录，退出时清理。Go feed 会取消导出 `GOTMPDIR`，因此脚本同时通过 `make TMPDIR=…` 传入该路径，覆盖默认的共享盘临时目录，避免 Go 引导编译仍在共享盘清理 `go-build*`。不改 `TMP_DIR`，OpenWrt 的暂存目录、Go 构建缓存和固件输出仍留在共享盘。

固件阶段最多执行三次。只有单次 `make` 失败、日志完整写入，且明确报告本工作区 `tmp/stage-*` 的 `rm` 或 `tmp/go-build*` 的 Go `unlinkat` 返回 `Device or resource busy` 时，脚本才分别等待 5 秒和 10 秒后利用现有缓存续跑。每次尝试单独记日志并追加到主构建日志。单独出现的编译失败、其他路径的错误、日志写入失败或达到重试上限都不会被当作成功。

## miniupnpd 安装兼容

本分支默认启用 `miniupnpd-nftables`。只有实际生成的 `.config` 启用了 `miniupnpd-iptables` 或 `miniupnpd-nftables`，脚本才检测宿主 `install -D -t` 能否创建缺失的目标目录。如果不能，但分别建目录再安装能通过，脚本只在 miniupnpd 构建目录内为对应安装命令补建目录。兼容处理随作业结束清理，不更改系统 `install`、feeds 源码或 OpenWrt 软件包配置。

## 从成功构建增量重打镜像

仅修改不影响 ABI 的包内容或镜像规则时，可以在同一源码树和模块环境复用上一次成功的构建。先校验源码版本、`.config`、feeds 提交和旧产物校验和，保留旧固件，确认没有其他作业同时写入该源码树。此模式只适用于已配置且缓存完整的工作区；更改了内核、工具链、包依赖或配置时，仍使用完整构建入口。

本次 x86 EFI 回归修复的顺序是：给已核验的源码应用补丁，仅重打 `nic-tuning-gaming` 和 `nlbwmon-fix`，再依次执行 `package/install` 和 x86 的 `image/install`，最后生成软件包索引、镜像清单和 `sha256sums`。镜像阶段必须重新执行：只编出 APK 不代表生成了新固件。不删除 `dl`、`build_dir`、`staging_dir` 或 `.ccache`，不重新拉取 feeds。验收步骤见 [EFI 与服务回归核查](x86-efi-regressions.md)。

### 修复打包权限后增量出包

作业目录可设为 `0700`，但在克隆、检出、解包源码前就要设置 `umask 022`。不要递归收紧整棵源码的权限：有些包会保留输入权限，后续在 `make` 中设置 `umask 022` 不能修复已有文件。SCNet 构建入口会检查基础包的两个代表性源码路径，发现异常即停止。

已有完整构建时，按 Git 记录恢复受影响包的受版本管理文件权限，只刷新受影响的包和暂存副本；仍按各包规则保留私有文件权限。复用其他 APK、内核和工具链，重装根文件系统并重新生成 EFI、BIOS、rootfs、软件包索引和校验清单。将候选产物写到独立输出目录，不覆盖旧包。验收应直接从最终镜像检查 `/bin`、`/sbin` 为 `0755`，`/etc/passwd`、`/etc/group`、`/etc/hosts`、`/etc/ethers` 为 `0644`，`/etc/shadow` 仍为 `0600`；核对三份镜像包含同一份根文件系统，且内核和包清单与基线一致。比较时用 ext4 超级块的总块数乘以块大小确定文件系统字节数，不要用独立 rootfs 解压后的文件总长；文件系统之后的填充应单独验证为全零。刷写前应在隔离测试机启动到 `init complete`，再核验 ubus、DNS 和 LuCI，不能只看摘要。

对于由 `rpcd` 直接执行的 QoSmate 后端，还应分别检查 `/usr/libexec/rpcd/luci.qosmate` 和 `/usr/libexec/rpcd/luci.qosmate_stats` 为 `0755`。它们在源码中是普通文件，包的准备阶段应显式设置可执行位；单靠恢复 Git 权限不能修复。

## 内核补丁基线

当前基线为 OpenWrt `v25.12.7` 的 Linux `6.12.122`。从 `custom` 合并内核更新时，应同时核对[内核版本和源码校验和](../target/linux/generic/kernel-6.12)与[通用补丁栈](../target/linux/generic/PATCHES.md)，不能混用旧版内核源码和新版补丁。内核更新后应走完整构建入口，不使用增量重打镜像流程。
