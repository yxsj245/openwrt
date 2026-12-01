# x86 EFI 镜像与服务回归核查

适用于 `x86_j6412-Specialized` 分支。这里的检查在构建产物或隔离测试机上执行，不需要修改、重启或刷写主路由。

## EFI 镜像

旧的组合镜像只有主 GPT，主表虽填写了备用头的位置，末尾却只有填充。x86 EFI 现在由 `ptgen -d 0` 同时生成主表和备用表，且不在备用头之后追加填充。含 EFI 文件的 1 号启动分区、2 号根分区和 128 号 BIOS 引导分区的起始位置、长度和类型不变。根文件系统若超出分区，镜像生成会报错，避免覆盖备用表。非 EFI 和未启用此选项的其他机型沿用原路径。

在 Linux 上解压 `ext4-combined-efi.img.gz` 到单独的临时普通文件，再执行 `sgdisk --verify <解压后的镜像>` 和 `sgdisk --print <解压后的镜像>`。应无 GPT 错误或警告，备用表在镜像最后一扇区，两个分区表的 CRC 均通过；检查 1、2、128 号分区与原规格一致。完成后删除解压的临时副本。刷到比镜像更大的实体盘时，以目标盘实际大小再次检查 GPT；镜像文件末尾的备用头并不会自动移动到实体盘末尾。

## 手工 IRQ

默认仍使用 `irqbalance`。只有显式选用手工模式且 `irqbalance` 未运行时，才会把 i226-V 收发 IRQ 轮询绑定到 CPU0 之外的在线 CPU。修复后 GNU awk 不再把序号误作内置函数 `index`；选不到 CPU 时，该 IRQ 不写入，脚本报告失败。实体网卡的配置方法和副作用见 [J6412 调优说明](j6412-hardware-tuning.md#irq-策略)。

## nlbwmon 接收缓冲

`nlbwmon-fix` 为固件安装 `/etc/sysctl.d/60-nlbwmon.conf`。启动时 sysctl 在 nlbwmon 之前应用，现将 `net.core.rmem_max` 上限设为 524288 字节，匹配 nlbwmon 的默认请求；不改变系统默认接收缓冲、发送缓冲或其他 conntrack 设置。已有 `/etc/sysctl.conf` 最后加载，仍可覆盖固件默认值。若管理员配置了更大的 `netlink_buffer_size`，应按需在用户配置中设置匹配的上限。

在测试机上复核：

```sh
sysctl net.core.rmem_max
uci -q get 'nlbwmon.@nlbwmon[0].netlink_buffer_size'
logread -e nlbwmon
```

未显式配置 `netlink_buffer_size` 时，服务使用 524288 字节。该设置修复的是启动时请求被上限截断的问题；如果上限已足够而仍出现 `Unable to dump conntrack: No buffer space available`，应作为独立问题按日志时间和实际流量排查。

## 作业 129653479 验收

昆山 `kshctest` 作业 `129653479` 使用单节点、5 核和 16 GiB，运行 24 分 11 秒后以退出码 `0` 完成。它复用了 `129622141` 的构建缓存，重新生成了 ext4 EFI、BIOS 和 rootfs 镜像；内核二进制的哈希不变，固件包清单只更新了 `nic-tuning-gaming`（`1.1.0-r3`）和 `nlbwmon-fix`（`2`）。

EFI 组合镜像为 153478832 字节，SHA-256 为 `e25bcb077b9509db543538a0e9961a8edd913358a3a24f0320c50d9e6536f41a`。远端解压后 `sgdisk --verify` 报告无 GPT 问题；下载件复核了两份 GPT 头和分区数组的 CRC，备用头位于最后一扇区（LBA 4227616），主 GPT 与旧镜像完全一致。作业同时核对了 ext4 中的 IRQ 脚本和 sysctl 文件，旧镜像未被覆盖。

GRUB 仍有历史上的 BIOS 引导分区不足 1 MiB 提示；本次保留 128 号分区的原有布局，没有为消除该提示而重分区。新镜像尚未在虚拟机或实体路由器启动验证。
