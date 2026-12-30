# lrs 第二环境 NAS 部署方案

> 用途：① 给 lrs 搭**第二套 NAS 环境**（异地/新家/第二台机器，与第一台并存互不干扰）；② 也是第一台**同硬件升级 PVE 9.x 修 N100 核显直通**的施工图。
> 第一台现状见 [`../docs/01_资产与架构总览.md`](../docs/01_资产与架构总览.md)，通用施工步骤见 [`../docs/03_部署SOP_从零重建.md`](../docs/03_部署SOP_从零重建.md)。本方案只写「第二环境与第一台的差异」+「额外要做的事」。

---

## 一、两种场景先分清

| 场景 | 说明 | 本文对应章节 |
|---|---|---|
| **S1 · 全新第二台 NAS** | 新买同级别硬件（N100 小主机/2.5G 网口可选），从零部署一套**独立**的 PVE+fnOS+SA6400，域名/隧道/备份仓库全部独立 | §二 §三 §四 |
| **S2 · 对第一台做「环境升级」** | 硬件不变（第一台），目标是修好 **Win10 核显直通 → Moonlight 串流**：核显 `0x46D1` 在 PVE 8.4/QEMU 9.2 的 `legacy-igd` 下不识别（Code 43） | §五 |

---

## 二、S1 硬件与网络规划（与第一台并存的避冲突规则）

### 2.1 BOM（最低配复刻）

| 件 | 建议规格 | 备注 |
|---|---|---|
| 主机 | Intel N100 4C4T，≥2 个有线口（或 USB 网卡免用） | 与第一台同级别；若选 N150/N305 需确认 QEMU 9.x/11 VMX 与核显 ID 不同 |
| 内存 | 8GB 起步（16GB 更从容，可跑 immich/备份更大） | 8GB 按第一台经验：117=3G、118=3G，101 手动，zram 3.8G |
| 系统盘 | 512GB NVMe（或 256GB） | 装 PVE 8.4（同版本便于脚本复用）；如要修核显直通按 §五 上 PVE 9.x |
| 数据盘 | 12TB HDD × 2（建议新盘或空闲盘） | 走 SA6400 直通；**不要**把第一台正在用的盘插到第二台同时跑 |
| U盘 | ≥8G 写 PVE ISO | |

### 2.2 必须避开的冲突项

| 项 | 第一台 | 第二台（建议） |
|---|---|---|
| 管理网段 | `192.168.1.0/24`，PVE `192.168.1.12` | **换网段**：`192.168.2.0/24`，PVE `192.168.2.12`（路由器/光猫不同 LAN 口，或同 LAN 下只是 IP 不同也行） |
| 内网桥 | `vmbr0 192.168.110.10/24`，VM `.12/.118/.101`，LXC `.20` | `vmbr0 192.168.120.10/24`，VM `.12/.118/.101`，LXC `.20`（整段平移 +10） |
| VMID | 117/118/101/110 | 保持同号（独立 PVE 不冲突），便于直接复用 `configs/` 与脚本 |
| 域名 | `lrs2350205.dpdns.org` 及子域 | **子域前缀**：`nas2.lrs2350205.dpdns.org` / `pve2.` / `fnos2b.`、`dsm2.`、`mon2.`；或在第二台用新域名 |
| 隧道 | `nas-pve` (`ce3c494b-…`) | **新建隧道** `nas-pve-2`（不要两台共用一条隧道，出口与本机会混） |
| 备份仓库 | `/volume2/fnos/nas-backup/restic` | 第二台自己的 NFS 仓库 `/volume2/fnos/nas-backup/restic`（在它自己的 12T 上）+ 建议再 `restic copy` 到第一台或网盘做 3-2-1 |
| restic 密码 | 第一台的 `.restic-pass` | **可沿用同一份**（方便互恢复），也可独立；沿用则务必离线备份 |
| Sonoff/DDNS/端口 | — | 第二台只走隧道，不做路由器端口映射 |

### 2.3 网络配置（第二台 `configs` 改这几行）

```diff
# /etc/network/interfaces（第二台）
- address 192.168.1.12/24
- gateway 192.168.1.1
+ address 192.168.2.12/24
+ gateway 192.168.2.1

- address 192.168.110.10/24
+ address 192.168.120.10/24
```
对应 `scripts/pve/*.sh` 里把 `192.168.110.` 全部替换成 `192.168.120.`、`192.168.1.12` → `192.168.2.12`（`sed -i` 一次改完）；`dnsmasq` 的 `dhcp-host` 与网段同步改。
自检脚本 `nas_healthcheck.sh` / `nas_public_entry_check.sh` 里的期望值（IP、DNAT 条数、域名）也要按第二台改；`nas_public_entry_check.sh` 顶部的 `D=lrs2350205.dpdns.org` 改成第二台自己的域名。

---

## 三、S1 部署步骤（照 `docs/03` 做，差异标在这里）

1. **阶段 A~D**：完全按 `docs/03` 第 1~4 节；其中网络文件用「§2.3 改过的版本」，VM 配置用 `configs/pve/vm/*.conf` 作对照（把 `vmbr0` 内网地址段、`tags` 改成第二台的）。
2. **fnOS 系统**：装好 → 设 `192.168.120.118` → 云存储远程挂载第二台 SA6400 的 NFS（`192.168.120.12:/volume2/fnos`、`/volume3/fnos2`）→ 安装 `vol02-automount.timer`（`scripts/fnos/vol02-automount.sh` 里的两个 `/vol02/...` 目录名以第二台 fnOS 实际生成为准）。
3. **公网入口**：
   - CF 新建隧道 `nas-pve-2` → token 写第二台 `/etc/cloudflared/token`；
   - 新建 `configs/cloudflare/tunnel_ingress.json` 的复制并**只保留第二台的主机名**（根域 `nas2.`、`pve2.`、`fnos2b.`、`dsm2.`、`mon2.`、`sunshine2.`、`ssh2.`），兜底 `http_status:404`；
   - DNS 加对应 CNAME（`<隧道2 ID>.cfargotunnel.com`，Proxied）；
   - 如果两个环境想共用一个入口，就在第一台隧道里加主机名指向第二台的内网 IP——但那要求两台在同一局域网；**异地部署不要这么做**，各用各的隧道。
4. **监控**：第二台 `beszel` hub `:8090`（数据独立 `/opt/beszel/data`）；agent 的 `TOKEN` 用第二台 hub 自己生成的通用令牌（`scripts/systemd/pve/beszel-agent.service` 里是占位符）；fnOS 侧 `LISTEN=45877`、`HUB_URL=http://192.168.120.10:8090`。
5. **备份**：第二台 NFS 挂载点写在它自己的 fstab（`192.168.120.12:/volume2/fnos /mnt/dsm-backup ...`）；`/root/.restic-pass` 与 `/root/.fnos-pass` 写好；`systemctl enable --now nas-backup.timer`。
6. **验收**：改好期望值后跑两条自检脚本；`nas_public_entry_check.sh` 的域名段会自动查第二台的 8 个主机名。

---

## 四、S1 上线检查清单（逐项打勾）

- [ ] `qm list`：117/118 运行、101 手动、110 运行
- [ ] `bash /root/nas_healthcheck.sh`：仅 101 一条 WARN
- [ ] `bash /root/nas_public_entry_check.sh`：FAIL=0
- [ ] `fnOS` 影视能打开 `/vol02/...` 的片（NFS 挂载非空）
- [ ] `restic snapshots` 有新快照；`restic restore latest --target /tmp/x` 成功
- [ ] `mon.<第二台域名>` 打开 Beszel，两台主机 up、SMART 正常
- [ ] `pve2.` / `fnos2b.` / `dsm2.` 公网 200；`ssh2.` 用 `cloudflared access ssh` 能登
- [ ] 根域名 `nas2.` 指向 Sun-Panel（LXC110 的 `:3002`）
- [ ] 第一台完全不受影响（两套 IP 段/隧道/仓库互不引用）

---

## 五、S2：修 N100 核显直通（Moonlight/Sunshine 503）的升级路径

### 5.1 根因（已定位）

- N100 核显 PCI ID `8086:46D1`（Alder Lake-N / UHD Graphics 24EU）。
- PVE 8.4 自带 **QEMU 9.2.0**：`igd_gen()` 的型号表不认识 `0x46D1` → `legacy-igd` 设备特性生成失败 → Win10 里 Intel UHD 报 **Code 43** → Sunshine 无可用编码器 → Moonlight 连接被拒/黑屏。
- 交给 **fnOS（118）做 console 直通（`hostpci0: 0000:00:02`，无 `legacy-igd`）是正常的**（fnOS 内核自带 i915/xe 驱动），所以当前 118 用核显、101 只留音频直通（`hostpci1: 0000:00:1f.3`）。

### 5.2 升级方案（在第二环境或第一台维护窗口做，需实测）

1. **PVE 升到 9.x（QEMU 11.x）**：`pveversion` 确认 ≥ 9；社区与上游 QEMU 11 才补上 `46D1` 的 IGD 识别。
   - 升级前：`vzdump` 或 `qm listsnapshot` 留 117/118 关键配置；记下当前 `pveversion -v`、内核版本。
   - `sed -i 's/bookworm/trixie/g' /etc/apt/sources.list`（PVE 9 基于 Debian 13）→ `apt update && apt full-upgrade`；重启进新内核；`pveversion -v` 验证。
   - 升级后先跑两条自检脚本，确认第一台功能不回退（117 DSM、118 fnOS 都能起）。
2. **给 101 配 N100 GOP ROM**（本机已有 `12-n100-q10.rom`，放在 PVE `/usr/share/kvm/` 或 `local:iso/` 并写 `romfile`）：
   ```bash
   cp 12-n100-q10.rom /usr/share/kvm/12-n100-q10.rom
   qm set 101 --hostpci0 0000:00:02,pcie=1,romfile=12-n100-q10.rom,x-vga=1 --vga none
   # 注意：101 一旦开 hostpci0 就会接管核显 → 118 必须停（或去掉 hostpci0），否则两者抢核显
   ```
3. **验证**：`qm start 101` → 设备管理器「显示适配器」应显示 Intel UHD Graphics（无 Code 43）→ Sunshine 设置页选 `intel` 编码器（QuickSync）→ Moonlight 配对测试。
4. **若仍不行（兜底）**：
   - 方案 B：101 改用 `Legacy OVMF` + `i440fx` + `romfile` + `x-vga=1`，或改用 `virtio-gpu` + 软件编码（CPU 编码，720p 能用，1080p 吃 N100）；
   - 方案 C：串流改由 **118 fnOS 内虚机/容器**或换有核显直通经验的 **PVE 9 + 新版 QEMU**；核显只给一个系统。
5. **回退**：`qm set 101 --delete hostpci0`、`qm set 101 --vga std`、`qm set 118 --hostpci0 0000:00:02`（核显还给 fnOS），重启 118/101。

### 5.3 回退与验收

- 回退顺序：`qm stop 101` → 去掉 101 的 `hostpci0`/`romfile` → 118 重新 `qm set 118 --hostpci0 0000:00:02` → `qm start 118`。
- 验收：`nas_healthcheck.sh` 与 `nas_public_entry_check.sh` 全过；118 影视正常；`mon.` 上 PVE 版本显示新内核。

---

## 六、第二环境资产清单（本目录）

| 文件 | 用途 |
|---|---|
| `second-env/README.md` | 本方案（S1 新机器 / S2 升级核显直通） |
| `../configs/pve/vm/117.conf` `118.conf` `101.conf` `110.conf` | 第二台可直接对照的 VM/LXC 配置（改内网段/tags） |
| `../scripts/pve/*.sh` | 自检、NAT、网络、备份脚本（替换 IP 段后可复用） |
| `../scripts/systemd/pve/*`、`../scripts/systemd/fnos/*` | systemd 单元（beszel agent 的 TOKEN 为占位符，需换第二台自己的） |
| `../configs/cloudflare/tunnel_ingress.json` | 隧道 ingress 模板（第二台只保留自己的主机名） |
| `12-n100-q10.rom` | N100 核显 GOP ROM（**不入库**：属第三方固件二进制，自行从主板 BIOS / 社区取得并校验；放 `lrs-nas/` 之外本地保管，S2 时拷到 PVE `/usr/share/kvm/`） |

> 注：GOP ROM 使用前请确认与你主板/BIOS 版本匹配；`12-n100-q10.rom` 为 N100 平台社区常用版本，S2 需实测生效后再固化。
