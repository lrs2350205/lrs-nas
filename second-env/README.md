# lrs 第二环境 NAS 部署方案

> 用途：① 给 lrs 搭**第二套 NAS 环境**（异地/新家/第二台机器，与第一台并存互不干扰）；② 记录第一台**从 PVE 8.4 升级到 PVE 9.3（QEMU 11）+ N100 核显直通修通**的完整施工与实测结果（§五）。
> 第一台现状见 [`../docs/01_资产与架构总览.md`](../docs/01_资产与架构总览.md)，通用施工步骤见 [`../docs/03_部署SOP_从零重建.md`](../docs/03_部署SOP_从零重建.md)。本方案只写「第二环境与第一台的差异」+「额外要做的事」。
>
> 状态（2026-12-30 晚）：第一台已 **PVE 9.3.1 / QEMU 11.1.3 / 内核 7.0.14 / Debian 13**，核显直通实测通过（Sunshine QSV 出流、公网 200），110 容器已升级。第二台按本方案直接装 PVE 9 即可，不必再走 §五 的 8→9 升级。

---

## 一、两种场景先分清

| 场景 | 说明 | 本文对应章节 |
|---|---|---|
| **S1 · 全新第二台 NAS** | 新买同级别硬件（N100 小主机/2.5G 网口可选），从零部署一套**独立**的 PVE 9 + fnOS + SA6400，域名/隧道/备份仓库全部独立 | §二 §三 §四 |
| **S2 · 对第一台（或已有 PVE 8 机器）做「环境升级」** | 硬件不变，目标是修好 **Win10 核显直通 → Moonlight 串流**：核显 `0x46D1` 在 PVE 8.4/QEMU 9.2 的 `legacy-igd` 下不识别（Code 43） | §五（第一台已实测通过） |

---

## 二、S1 硬件与网络规划（与第一台并存的避冲突规则）

### 2.1 BOM（最低配复刻）

| 件 | 建议规格 | 备注 |
|---|---|---|
| 主机 | Intel N100 4C4T，≥2 个有线口 | 若选 N150/N305 需确认 QEMU 11 VMX 与核显 ID 不同（核显直通 §五 要换对应 ROM） |
| 内存 | 8GB 起步；**想要 118(fnOS) 与 101(Win10 串流) 同时在线，强烈建议 16GB** | 8GB 按第一台经验：117=3G 常驻、118=3G 与 101=5G **二选一**（`switch-to-101.sh`/`switch-to-118.sh`），zram 3.8G 兜底 |
| 系统盘 | 512GB NVMe（或 256GB） | **直接装 PVE 9.x ISO**（Debian 13 / QEMU 11 / 内核 7.0）；若装的是 8.4 再按 §五 升 |
| 数据盘 | 12TB HDD × 2（建议新盘或空闲盘） | 走 SA6400 直通；**不要**把第一台正在用的盘插到第二台同时跑 |
| U盘 | ≥8G 写 PVE ISO | |

### 2.2 必须避开的冲突项

| 项 | 第一台 | 第二台（建议） |
|---|---|---|
| 管理网段 | `192.168.1.0/24`，PVE `192.168.1.12` | **换网段**：`192.168.2.0/24`，PVE `192.168.2.12`（路由器/光猫不同 LAN 口，或同 LAN 下只是 IP 不同也行） |
| 内网桥 | `vmbr0 192.168.110.10/24`，VM `.12/.118/.101`，LXC `.20` | `vmbr0 192.168.120.10/24`，VM `.12/.118/.101`，LXC `.20`（整段平移 +10） |
| VMID | 117/118/101/110 | 保持同号（独立 PVE 不冲突），便于直接复用 `configs/` 与脚本 |
| 域名 | `nas.example.com` 及子域 | **子域前缀**：`nas2.nas.example.com` / `pve2.` / `fnos2b.`、`dsm2.`、`mon2.`；或在第二台用新域名 |
| 隧道 | `nas-pve`（`<TUNNEL_ID>`） | **新建隧道** `nas-pve-2`（不要两台共用一条隧道，出口与本机会混） |
| 备份仓库 | `/volume2/fnos/nas-backup/restic` | 第二台自己的 NFS 仓库 `/volume2/fnos/nas-backup/restic`（在它自己的 12T 上）+ 建议再 `restic copy` 到第一台或网盘做 3-2-1 |
| restic 密码 | 第一台的 `.restic-pass` | **可沿用同一份**（方便互恢复），也可独立；沿用则务必离线备份 |
| 核显归属 | 101（`legacy-igd=1 + romfile`）；118 无 hostpci | 同第一台；**核显只能归一个 VM**；8G 机型用切换脚本二选一 |
| 端口映射 | — | 第二台只走隧道，不做路由器端口映射 |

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
自检脚本 `nas_healthcheck.sh` / `nas_public_entry_check.sh` 里的期望值（IP、DNAT 条数、内核/PVE 版本）也要按第二台改；`nas_public_entry_check.sh` 的域名用 `NAS_DOMAIN=<第二台域名> bash ...` 注入。

---

## 三、S1 部署步骤（照 `docs/03` 做，差异标在这里）

1. **阶段 A~D**：按 `docs/03` 第 1~4 节；其中网络文件用「§2.3 改过的版本」，VM 配置用 `configs/pve/vm/*.conf` 作对照（把 `vmbr0` 内网地址段、`tags` 改成第二台的）。101 的 `hostpci0` 写法见 §五（**用 `legacy-igd=1`，不要用 `x-vga=1`**），ROM 自行放到 `/usr/share/kvm/12-n100-q10.rom`。
2. **fnOS 系统**：装好 → 设 `192.168.120.118` → 云存储远程挂载第二台 SA6400 的 NFS（`192.168.120.12:/volume2/fnos`、`/volume3/fnos2`）→ 安装 `vol02-automount.timer`（`scripts/fnos/vol02-automount.sh` 里的两个 `/vol02/...` 目录名以第二台 fnOS 实际生成为准）。**118 不配 hostpci**。
3. **公网入口**：
   - CF 新建隧道 `nas-pve-2` → token 写第二台 `/etc/cloudflared/token`；
   - 新建 `configs/cloudflare/tunnel_ingress.json` 的复制并**只保留第二台的主机名**（根域 `nas2.`、`pve2.`、`fnos2b.`、`dsm2.`、`mon2.`、`sunshine2.`、`ssh2.`），兜底 `http_status:404`；
   - DNS 加对应 CNAME（`<隧道2 ID>.cfargotunnel.com`，Proxied）；
   - 如果两个环境想共用一个入口，就在第一台隧道里加主机名指向第二台的内网 IP——但那要求两台在同一局域网；**异地部署不要这么做**，各用各的隧道。
4. **监控**：第二台 `beszel` hub `:8090`（数据独立 `/opt/beszel/data`）；agent 的 `TOKEN` 用第二台 hub 自己生成的通用令牌（`scripts/systemd/pve/beszel-agent.service` 里是占位符）；fnOS 侧 `LISTEN=45877`、`HUB_URL=http://192.168.120.10:8090`。
5. **备份**：第二台 NFS 挂载点写在它自己的 fstab（`192.168.120.12:/volume2/fnos /mnt/dsm-backup ...`，带 `x-systemd.automount,x-systemd.mount-timeout=20`）；`/root/.restic-pass` 与 `/root/.fnos-pass` 写好；`systemctl enable --now nas-backup.timer`。
6. **容器（LXC110）**：用当前版本镜像直接起（见 `configs/pve/vm/110.conf` 与 `docs/03 §4.4` 的 `docker run` 命令），不要用两年前的旧 tag。
7. **验收**：改好期望值后跑两条自检脚本；`nas_public_entry_check.sh` 会查第二台的 8 个主机名。

---

## 四、S1 上线检查清单（逐项打勾）

- [ ] `qm list`：117/118 运行、101 手动（若用切换脚本则 118 停/101 起）、110 运行
- [ ] `bash /root/nas_healthcheck.sh`：无 FAIL（101 停时仅 101 WARN）
- [ ] `NAS_DOMAIN=<域名> bash /root/nas_public_entry_check.sh`：FAIL=0
- [ ] `fnOS` 影视能打开 `/vol02/...` 的片（NFS 挂载非空）
- [ ] `restic snapshots` 有新快照；`restic restore latest --target /tmp/x` 成功
- [ ] `mon.<第二台域名>` 打开 Beszel，两台主机 up、SMART 正常
- [ ] `pve2.` / `fnos2b.` / `dsm2.` 公网 200；`ssh2.` 用 `cloudflared access ssh` 能登
- [ ] 根域名 `nas2.` 指向 Sun-Panel V2（LXC110 的 `:3002`，浏览器访问 200；curl 需带 `Accept: text/html`）
- [ ] 需要串流时：`switch-to-101.sh` → Sunshine 日志出现 `Found HEVC encoder: hevc_qsv [quicksync]`、`https://sunshine2.<域名>` 200
- [ ] 第一台完全不受影响（两套 IP 段/隧道/仓库互不引用）

---

## 五、S2：N100 核显直通（Moonlight/Sunshine 503）—— 已实测通过的升级路径

### 5.1 根因

- N100 核显 PCI ID `8086:46D1`（Alder Lake-N / UHD Graphics 24EU）。
- PVE 8.4 自带 **QEMU 9.2.0**：`igd_gen()` 的型号表不认识 `0x46D1` → `legacy-igd` 设备特性生成失败 → Win10 里 Intel UHD 报 **Code 43** → Sunshine 无可用编码器 → Moonlight 连接被拒/黑屏。
- 交给 **fnOS（118）做 console 直通**是正常的（fnOS 内核自带 i915/xe 驱动），但一个核显只能归一个 VM：要串流就必须把核显交给 101，118 去掉 `hostpci0`。

### 5.2 升级前预检（PVE 8.4 → 9，官方 `pve8to9`）

```bash
pve8to9 --full                 # 必须先把 FAIL 清到 0 再动手
```
第一台实际修复项：移除 `systemd-boot` 元包；`debconf-set-selections` 设 `grub-efi-amd64 grub2/force_efi_extra_removable boolean true` 并重装 `grub-efi-amd64`；把 `/etc/sysctl.conf` 里的 `net.ipv6.*` 移到 `/etc/sysctl.d/99-nas-ipv6.conf`；安装 `intel-microcode`；CT110 的 `lxc.cgroup.devices.allow`/`lxc.cap.drop` 改 `lxc.cgroup2.*`；VM 101/114/118 设 `machine: pc-i440fx-9.2`。
备份：`/root/pve9_pre_backup/`（`/etc/pve` tgz、`pveversion -v`、dpkg 列表、ROM 副本、旧 apt 源、fstab）。

### 5.3 升级步骤（第一台实测，约 40 分钟）

```bash
# 1) 换到 trixie 源（国内用 USTC 镜像）—— 样例见 configs/pve/sources.list.trixie、configs/pve/pve-no-sub.list
# 2) apt update && apt dist-upgrade      （先 dist-upgrade 拉依赖再 full-upgrade，中途 grub/内核交互选默认）
# 3) reboot → 新内核启动后：
pveversion -v                          # 期望 pve-manager 9.x / pve-qemu-kvm 11.x / 内核 7.0.x
pve8to9                                # 复检：0 FAILURES 0 WARNINGS
apt list --upgradable                  # 应为空
```
升级后修复（第一台踩到的）：
- **NFS fstab 必须加 `x-systemd.automount,x-systemd.mount-timeout=20`**：内核 7.0 下开机时 117 未就绪会让 `/mnt/dsm-backup` 挂载失败。
- **启动顺序**：117 `startup: order=1,up=90,down=60`；118 `startup: order=2,up=15`；LXC110 `startup: order=1,up=10`（`pct set 110 --startup ...`）。
- 清理旧 6.5 内核：`apt-get purge proxmox-kernel-6.5*`，保留 6.8.12-43 作回退。

### 5.4 核显直通配置（实测有效的写法）

```bash
cp 12-n100-q10.rom /usr/share/kvm/12-n100-q10.rom          # 第三方 GOP ROM，不入库，自行获取
qm set 101 --hostpci0 0000:00:02,romfile=12-n100-q10.rom,legacy-igd=1
qm set 101 --hostpci1 0000:00:1f.3                          # 音频
qm set 101 --vga none
qm set 101 --memory 5120                                     # 8G 机型：5G 比 6G 稳（见 5.6）
qm set 118 --delete hostpci0                                 # 核显只归 101
```
生成的 101 配置（节选）：`hostpci0: 0000:00:02,romfile=12-n100-q10.rom,legacy-igd=1`、`vga: none`、`machine: pc-i440fx-9.2`。

**踩坑（都已验证）**：
1. **`legacy-igd=1` 与 `x-vga=1` 互斥**：`legacy IGD assignment is not compatible with x-vga`，会直接拒绝启动；正确写法是 `legacy-igd=1`（PVE 会在该槽位放 `addr=0x2` 并设 `kvm_off`）。
2. QEMU 启动日志会有 `vfio ... Invalid PCI ROM header signature: expecting 0xaa55, got 0x708e` 的提示（该 ROM 非标准 option ROM 头），不影响：随后会出现 `info: OpRegion detected on Intel display 46d1`，Win10 内驱动正常。
3. **`vga: none` 下 Sunshine 必须显式指定输出**：服务在桌面会话就绪前启动会报 `Failed to locate an output device`；在 `C:\Program Files\Sunshine\config\sunshine.conf` 写入（GUID 用 Win10 里 `dxdiag`/Sunshine 日志查到的实际输出）：
   ```ini
   adapter_name = Intel(R) UHD Graphics
   output_name = {fa759898-290a-5d73-b211-39b076cdb95c}
   ```
4. **登录后自动重启 Sunshine**：注册计划任务 `sunshine-onlogon`（SYSTEM，触发器「任意用户登录」→ 延迟 45s → `Restart-Service SunshineService`），并保持 `HKLM\...\Winlogon` 的 `AutoAdminLogon=1`（`DefaultUserName=admin`、`ForceAutoLogon=1`）。第一台实测：冷启动后 19:49:20 服务被重新拉起并识别 QSV。
5. RDP 远程维护会改变会话显示，维护后需重启 SunshineService 或注销/重启 101。

### 5.5 验收（第一台实测结果）

- `qm start 101` 启动日志出现 `OpRegion detected on Intel display 46d1`。
- Win10：`Intel(R) UHD Graphics`（8086:46D1）驱动 31.0.101.5537，`ConfigManagerErrorCode=0`。
- Sunshine 日志：`Creating encoder [h264_qsv]`、`Creating encoder [hevc_qsv]`、`Found H.264 encoder: h264_qsv [quicksync]`、`Found HEVC encoder: hevc_qsv [quicksync]`；实测出现 `New streaming session started` / `CLIENT CONNECTED`（HEVC QSV 1920x1080 60fps）。
- 网络：`https://192.168.110.101:47990/` 200、`http://192.168.110.101:47989/` 200、公网 `https://sunshine.nas.example.com/` 200。
- 自检：`nas_public_entry_check.sh` 在 101 开机时 sunshine 入口由 SKIP 变 PASS。

### 5.6 内存约束与 101/118 切换

- 8GB 机型：117(3G) 常驻；**118(3G) 与 101(5G) 不能同时开**。101 设为 6144MB 时实测会把主机可用内存压到 ~100MB，在 `qm shutdown 101` 过程中主机失联重启（重启后服务与数据自动恢复）。已把 101 降为 **5120MB**；101 运行时主机可用 ~0.2G（借用 zram/swap）但稳定、Sunshine 正常、Win10 内可用 ~2.3G。
- 一键切换（已在第一台 `/root/`）：`bash /root/switch-to-101.sh`（停 118 → 起 101 → 等 100s 自测 Sunshine）、`bash /root/switch-to-118.sh`（停 101 → 起 118）。
- 想要两者同时在线：加内存到 16GB。

### 5.7 回退

`qm stop 101` → `qm set 101 --delete hostpci0`、`qm set 101 --vga std`；需要 fnOS 硬件转码时 `qm set 118 --hostpci0 0000:00:02`（核显还给 fnOS，118 会接管 iGPU，PVE 控制台会黑屏属正常）→ `qm start 118`。PVE 版本回退：开机选 GRUB 里的 `6.8.12-43-pve` 内核。

---

## 六、第二环境资产清单（本目录及引用）

| 文件 | 用途 |
|---|---|
| `second-env/README.md` | 本方案（S1 新机器 / S2 PVE 9 升级与核显直通实测） |
| `../configs/pve/vm/117.conf` `118.conf` `101.conf` `110.conf` | 第二台可直接对照的 VM/LXC 配置（改内网段/tags） |
| `../configs/pve/sources.list.trixie`、`pve-no-sub.list`、`99-nas-ipv6.conf` | PVE 9（trixie）apt 源与 IPv6 sysctl 样例 |
| `../configs/pve/fstab`、`zramswap`、`interfaces`、`hosts`、`98-nas-swap.conf`、`99-nas.conf`、`99-nas-net.conf` | 宿主配置样例（fstab 已含 `x-systemd.automount`） |
| `../configs/sunshine/sunshine.conf` | 101 上 Sunshine 的 adapter/output 指定样例 |
| `../scripts/pve/*.sh` | 自检、NAT、网络、备份、`switch-to-101/118.sh`（替换 IP 段后可复用） |
| `../scripts/systemd/pve/*`、`../scripts/systemd/fnos/*` | systemd 单元（beszel agent 的 TOKEN 为占位符，需换第二台自己的） |
| `../configs/cloudflare/tunnel_ingress.json`、`dns_records.json` | 隧道 ingress / DNS 模板（第二台只保留自己的主机名） |
| `12-n100-q10.rom` | N100 核显 GOP ROM（**不入库**：属第三方固件二进制，自行从主板 BIOS / 社区取得并校验；放 `lrs-nas/` 之外本地保管，S2 时拷到 PVE `/usr/share/kvm/`） |

> 注：GOP ROM 使用前请确认与你主板/BIOS 版本匹配；`12-n100-q10.rom` 为 N100 平台社区常用版本，第一台已实测生效。
