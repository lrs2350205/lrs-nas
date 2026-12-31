# 03 · 部署 SOP：从裸机到可用（可复刻版）

> 适用：N100 类小主机（x86_64、支持 VT-x/VT-d、双有线口）＋ 8GB 内存 ＋ 1 块 NVMe 系统盘 ＋ 若干 SATA 数据盘。
> 目标：复刻出与本仓库 `docs/01` 等价的 lrs NAS（PVE + SA6400 + fnOS + Win10 + Docker LXC + 隧道 + 监控 + 备份）。
> 文中的 `192.168.1.12`、`nas.example.com`、盘符 `2AGD890Y/AAHT7ZBH` 都是**示例值**，复刻时全部替换成自己的。

---

## 0. 决策清单（动手前先定）

| 决策 | 本项目的选择 | 为什么 |
|---|---|---|
| 虚拟化底座 | Proxmox VE 8.4（9.x 见 `second-env/`） | 免费、上手快、备份/快照/直通齐全 |
| 大容量存储 | 群晖 SA6400（DSM 7.2.1）直通两块 12T | 现成 SHR/RAID 与 NFS/SMB 生态，飞牛直接 NFS 挂它 |
| 日常 NAS 系统 | 飞牛 fnOS（trim 1.2.x） | 影视/相册/Docker 开箱即用，中文友好、手机 App 全 |
| 串流 | Win10Pro + Sunshine（手动开机） | 不和自启的 117/118 抢核显（核显直通给 118 fnOS 用） |
| 公网入口 | Cloudflare 命名隧道 + 自有域名 | 无需公网 IP、不开端口、免费 TLS |
| 监控 | Beszel（hub + agent + MCP） | 单二进制 ~50MB 内存，有 SMART/容器/告警，AI 可读 |
| 配置备份 | restic → 12T NFS | 增量去重加密，恢复一条命令 |

## 1. 阶段 A：硬件与 BIOS

1. 内存 ≥8GB（本项目 **16GB DDR4-3200**，2027-01-01 实测通过；8G 时靠 zram + 控制 VM 内存也够用）。
2. BIOS：`VT-x (VMX)` = Enabled，`VT-d` = Enabled，`Above 4G decoding` = Enabled（直通大地址空间），`IOMMU` 保持默认开启，启动顺序把 NVMe 放第一。
3. 有线双口都接（或只接 enp2s0），记住 MAC（本项目 `00:03:ee:00:09:3e` / `...:3f`）。
4. 若一直用无线 USB 网卡（如早期的 wlo1），**不要依赖它做管理口**——PVE 默认内核常缺驱动/掉线，最终方案是有线 bond。

## 2. 阶段 B：安装 Proxmox VE 9.x（Debian 13 / QEMU 11 / 内核 7.0）

1. 官方 **PVE 9.x** ISO 写 U 盘 → 安装到 NVMe（文件系统 ext4 或 LVM-thin 均可，本项目 `pve-root` 461G + swap 8G）。**新机直接装 9.x**；若手上是 8.4 的机器，按 `second-env/README.md §五` 先 `pve8to9 --full` 修到 0 FAIL 再升级。
2. 安装时设置 hostname `pve`、IP 临时填 `192.168.1.12/24`、网关 `192.168.1.1`、DNS `223.5.5.5`。
3. 首次登录：浏览器 `https://192.168.1.12:8006`（root，PAM）。
4. 建议必做（一次性）：
   ```bash
   # 换 trixie 源（PVE 9 = Debian 13；国内用 USTC 镜像；样例见 configs/pve/sources.list.trixie 与 pve-no-sub.list）
   cp configs/pve/sources.list.trixie /etc/apt/sources.list
   echo 'deb http://mirrors.ustc.edu.cn/proxmox/debian/pve trixie pve-no-subscription' > /etc/apt/sources.list.d/pve-no-sub.list
   rm -f /etc/apt/sources.list.d/pve-enterprise.list
   # 关闭订阅提示（可选）
   sed -i.bak "s/Enabled: 0/Enabled: 0/" /usr/share/pve-manager/js/pvemanagerlib.js 2>/dev/null || true
   # 基础工具
   apt update && apt install -y smartmontools ethtool arping curl jq restic sshpass zram-tools dnsmasq intel-microcode
   ```

## 3. 阶段 C：网络与固定 IP（关键，一次固化）

**最终形态**（`configs/pve/interfaces`）：`enp2s0 + enp4s0` → `bond0`（active-backup）→ `vmbr2 192.168.1.12/24 gw 192.168.1.1`；内网 `vmbr0 192.168.110.10/24`；`vmbr1` 为 iKuai 备用桥（可删）。

```bash
# 1) 备份并写 /etc/network/interfaces（直接用 configs/pve/interfaces，改网卡名）
cp /etc/network/interfaces /etc/network/interfaces.bak
nano /etc/network/interfaces
# 2) 系统参数
cp configs/pve/99-nas-net.conf /etc/sysctl.d/99-nas-net.conf
sysctl --system
# 3) 放脚本并赋权
mkdir -p /root && cp scripts/pve/*.sh /root/ && chmod +x /root/*.sh
# 4) 单元
cp scripts/systemd/pve/nas-*.service scripts/systemd/pve/nas-*.timer /etc/systemd/system/
cp scripts/systemd/pve/cloudflared.service.d_override.conf /tmp/ && \
  mkdir -p /etc/systemd/system/cloudflared.service.d && \
  cp /tmp/cloudflared.service.d_override.conf /etc/systemd/system/cloudflared.service.d/override.conf
systemctl daemon-reload
for u in nas-autonet nas-nat nas-wol nas-net-fallback.timer; do systemctl enable --now $u; done
```

要点：
- `setup_nas_network.sh`（v6.1）**绝不改配置文件**，只把网卡拉 up、等 PHY、必要时 `ifup`，并写 `/var/log/nas-autonet.log`。
- `nas-nat.sh`（v3）在 `vmbr2` 上做 MASQUERADE + DNAT，并把 LXC 的 veth 挂回 `vmbr0`、`arping -U` 刷 ARP。
- `nas-net-fallback.timer`（开机 75s）兜底：若 `192.168.1.12` 没出现在任何网卡，就直接配到有载波的口上。

## 4. 阶段 D：创建虚拟机 / 容器

### 4.1 VM117 · 群晖 SA6400（先建，因为 118 的影视库挂在它的 NFS 上）

```bash
# 引导盘用 RR/ARPL 生成的 SA6400 镜像（sata0），数据盘 64G（sata1），两块 12T 直通
qm create 117 --name SA6400 --memory 3072 --cores 4 --cpu host --bios ovmf --ostype l26 \
  --scsihw virtio-scsi-single --net0 virtio,bridge=vmbr0 --agent 1 \
  --onboot 1 --startup order=1,up=300,down=60 --tags 192.168.110.12
# 配置参考 configs/pve/vm/117.conf；数据盘按 by-id 直通：
qm set 117 --sata2 /dev/disk/by-id/ata-HUH721212ALE601_2AGD890Y --sata3 /dev/disk/by-id/ata-HUH721212ALE601_AAHT7ZBH
qm start 117
```
DSM 装好后：建存储池/共享文件夹 `fnos`、`fnos2`；控制面板开 NFS（NFSv3），共享权限允许 `192.168.110.0/24` 读写（`squash: no_root_squash` 或映射到 admin）。

### 4.2 VM118 · 飞牛 fnOS（**不直通核显**，核显归 101）

```bash
qm create 118 --name fnOS --memory 3072 --cores 4 --cpu host --bios ovmf --ostype l26 \
  --machine pc-i440fx-9.2 --scsihw virtio-scsi-single --net0 virtio,bridge=vmbr0 --agent 1 \
  --onboot 1 --startup order=2,up=15 --tags 192.168.110.118
qm set 118 --scsi0 local:32 --scsi1 local:32
# 注意：不要给 118 配 hostpci0 核显——核显直通给 101 做 Sunshine QSV；118 占核显还会让 PVE 控制台黑屏
```
装 fnOS 后：
1. 设静态 IP `192.168.110.118/24` gw `192.168.110.10`（或由 PVE dnsmasq 固定租约）。
2. 云存储 → 远程挂载 → NFS：`192.168.110.12:/volume2/fnos` → `/vol02/1000-4-4f1b304e`，`/volume3/fnos2` → `/vol02/1000-4-1ebb1b29`（目录名由 fnOS 生成，以实际为准）。
3. **自愈脚本**（解决重启后 NFS 挂载为空导致影视全部打不开）：
   ```bash
   install -m755 scripts/fnos/vol02-automount.sh /usr/local/sbin/vol02-automount.sh
   cp scripts/systemd/fnos/vol02-automount.service scripts/systemd/fnos/vol02-automount.timer /etc/systemd/system/
   systemctl daemon-reload && systemctl enable --now vol02-automount.timer
   ```
4. 确认 fnOS ssh 可 root 登录（仅内网），把密码写 `/root/.fnos-pass`（PVE 侧供自检/备份用，`chmod 600`）。

### 4.3 VM101 · Win10Pro + Sunshine（手动开机）

```bash
qm create 101 --name Win10Pro --memory 5120 --cores 4 --cpu host --bios ovmf --ostype win10 \
  --machine pc-i440fx-9.2 --scsihw virtio-scsi-single --net0 virtio,bridge=vmbr0 \
  --onboot 0 --vga none --audio0 device=intel-hda,driver=none --tags 192.168.110.101
cp 12-n100-q10.rom /usr/share/kvm/12-n100-q10.rom                       # 第三方 GOP ROM（不入库），自备
qm set 101 --hostpci0 0000:00:02,romfile=12-n100-q10.rom,legacy-igd=1   # N100 核显直通（PVE 9 + QEMU 11 实测有效）
qm set 101 --hostpci1 0000:00:1f.3                                       # 音频直通
```
- 安装时加载 virtio-win ISO 驱动；装完设固定 IP `192.168.110.101`（装完可移除安装 ISO）。
- **核显直通（已实测通过）**：必须 PVE 9.x / QEMU 11.x + `legacy-igd=1` + `romfile`，**不能用 `x-vga=1`**（与 legacy-igd 互斥）。Win10 内 Intel UHD Graphics 驱动正常（无 Code 43），Sunshine 用 QSV。详细记录与踩坑见 `second-env/README.md §五`。
- Sunshine：`C:/Program Files/Sunshine/config/sunshine.conf` 加 `adapter_name = Intel(R) UHD Graphics` 与 `output_name = {输出GUID}`（见 `configs/sunshine/sunshine.conf`）。
- 自动登录：`reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v AutoAdminLogon /t REG_SZ /d 1`，密码写 `DefaultPassword`（部署时设，不入库）；再注册计划任务 `sunshine-onlogon`（SYSTEM，登录后 45s `Restart-Service SunshineService`）。
- **101 与 118 同开**：8G 机型不能同时开（用 `scripts/pve/switch-to-101.sh` / `switch-to-118.sh` 切换）；16GB 下待调优阶段实测同开（见 04 §4.5）。

### 4.4 LXC110 · Debian Docker 宿主

```bash
pveam update && pveam download local debian-12-standard_*.tar.zst
pct create 110 local:vztmpl/debian-12-standard_*.tar.zst --hostname Debian-Docker --memory 4096 --cores 4 \
  --rootfs local:64 --net0 name=eth0,bridge=vmbr0,gw=192.168.110.10,ip=192.168.110.20/24 \
  --features nesting=1,fuse=1 --mount nfs --onboot 1 --startup order=1,up=10 --tags 192.168.110.20
pct start 110 && pct exec 110 -- bash -c 'apt update && apt install -y docker.io docker-compose-plugin'
```
Docker 里跑三件套（当前版本；Docker Hub 直连不畅时用镜像加速源，如 `docker.1panel.live` / `docker.m.daocloud.io`）：
```bash
# lucky 3.x（反代/DDNS，host 网络）
docker run -d --name lucky --network host --restart unless-stopped \
  -v /storage/docker/goodluck:/goodluck docker.1panel.live/gdy666/lucky:latest -c /goodluck/lucky.conf -runInDocker
# Sun-Panel V2（导航门户 :3002；V2 会自动迁移 V1 数据，根路径需 Accept: text/html）
docker run -d --name sun-panel -p 3002:3002 --restart unless-stopped \
  -v /storage/docker/sun-panel/conf:/app/conf docker.1panel.live/hslr/sun-panel:latest
# Portainer CE 2.x（:9000 / :9443）
docker run -d --name portainer -p 9000:9000 --restart always \
  -v /storage/docker/portainer:/data -v /var/run/docker.sock:/var/run/docker.sock \
  docker.m.daocloud.io/portainer/portainer-ce:lts
```

### 4.5 内网 DHCP（dnsmasq）

```bash
cat > /etc/dnsmasq.d/nas-vmbr0.conf <<'EOF'
interface=vmbr0
dhcp-range=192.168.110.100,192.168.110.200,12h
dhcp-host=BC:24:11:28:55:F7,192.168.110.12,SA6400      # MAC 换成你 VM 的
dhcp-host=BC:24:11:1A:02:6E,192.168.110.118,fNOS   # 其余 MAC 亦为示例
dhcp-host=BC:24:11:3D:A8:6D,192.168.110.101,Win10Pro
dhcp-host=BC:24:11:57:01:24,192.168.110.20,Debian-Docker
EOF
systemctl enable --now dnsmasq
```

## 5. 阶段 E：公网入口（Cloudflare 命名隧道）

1. 域名托管到 Cloudflare（本项目 `nas.example.com`，NS 在 CF）。
2. Zero Trust → Networks → Tunnels → 建命名隧道 `nas-pve` → 记下 token → 写 `/etc/cloudflared/token`（`chmod 600`）。
3. 装 cloudflared：`dpkg -i cloudflared-linux-amd64.deb`，单元见 `scripts/systemd/pve/cloudflared.service`（`tunnel run --token-file /etc/cloudflared/token`，override 里 `After=nas-autonet.service`）。
4. 隧道 **Public Hostname**（远程配置，`configs/cloudflare/tunnel_ingress.json` 为最终版 9 条）：
   | 主机名 | Service |
   |---|---|
   | 根域名 | `http://192.168.110.20:3002` |
   | pve | `https://127.0.0.1:8006` + noTLSVerify |
   | fnos | `http://192.168.110.118:5666` |
   | fnos2 | `https://192.168.110.118:5667` + noTLSVerify |
   | dsm | `https://192.168.110.12:5001` + noTLSVerify |
   | mon | `http://127.0.0.1:8090` |
   | sunshine | `https://192.168.110.101:47990` + noTLSVerify |
   | ssh | `tcp://127.0.0.1:22` |
   | 兜底 | `http_status:404` |
5. DNS：每个主机名建一条 **CNAME → `<tunnel-id>.cfargotunnel.com`，Proxied（橙云）**。**不要**给根域名留 AAAA（会抢解析）。详见 `docs/07`。

## 6. 阶段 F：监控（Beszel v0.22）

```bash
mkdir -p /opt/beszel/{hub,agent,data}
# 下载官方 release: beszel_linux_amd64.tar.gz / beszel-agent_linux_amd64.tar.gz，校验 sha256
# hub 单元 scripts/systemd/pve/beszel.service（0.0.0.0:8090, MCP=true, APP_URL=...）
# 建超管：/opt/beszel/hub/beszel superuser upsert admin@example.com '<强密码>'
# 通用令牌：登录后在 UI / API 开 permanent（POST /api/beszel/universal-token {"enable":1,"permanent":1}）
# agent 单元 scripts/systemd/pve/beszel-agent.service（TOKEN 即通用令牌，入库前替换占位符）
# fnOS 侧 agent：/opt/beszel-agent/beszel-agent + scripts/systemd/fnos/beszel-agent.service（LISTEN=45877, HUB_URL=http://192.168.110.10:8090）
```
在 hub UI 里添加两台系统：`pve` → `127.0.0.1:45876`，`fnos` → `192.168.110.118:45877`；开启 SMART 监控。

## 7. 阶段 G：配置备份（restic）+ 内存优化（zram）

```bash
# 备份仓库（NFSv3，不能用 NFSv4）
echo '192.168.110.12:/volume2/fnos /mnt/dsm-backup nfs vers=3,nolock,soft,timeo=50,retrans=3,_netdev,nofail,noatime 0 0' >> /etc/fstab
mkdir -p /mnt/dsm-backup && mount -a
printf '强随机串' > /root/.restic-pass && chmod 600 /root/.restic-pass
printf 'fnOS root 密码' > /root/.fnos-pass && chmod 600 /root/.fnos-pass
cp scripts/pve/nas-backup.sh /root/ && chmod +x /root/nas-backup.sh
cp scripts/systemd/pve/nas-backup.service scripts/systemd/pve/nas-backup.timer /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now nas-backup.timer && systemctl start nas-backup.service

# 内存：zram + swappiness
cp configs/pve/zramswap /etc/default/zramswap && systemctl restart zramswap
cp configs/pve/98-nas-swap.conf /etc/sysctl.d/98-nas-swap.conf && sysctl --system
```
注意：`/root/.restic-pass` 丢了仓库就打不开——请另存一份到密码管理器。

## 8. 阶段 H：验收（必须全过）

```bash
bash /root/nas_healthcheck.sh                                        # 期望：无 FAIL；VM101=stopped 为预期 WARN
NAS_DOMAIN=nas.example.com bash /root/nas_public_entry_check.sh      # 期望：PASS=73 FAIL=0（VM101 未开时 sunshine 记 SKIP；sunshine 入口用 -L 跟随新版 307）
```
两条脚本都在 `scripts/pve/`，纯只读、不改配置，可放心反复跑。
