# lrs NAS · 一台 N100 小主机的全能家庭 NAS

> 基于 **Proxmox VE 9.3**（内核 7.0.14 / QEMU 11.1）的单机家庭 NAS：飞牛 fnOS 负责日常文件/相册/影视，群晖 SA6400 负责两块 12T 大容量存储与 NFS，Win10Pro 跑 **Sunshine + QSV 硬编（核显直通已修通）** 供 Moonlight 串流；公网入口全部走 **Cloudflare Tunnel + 自有域名**，配有 **Beszel 轻量监控（含 MCP AI 接口）** 与 **restic 加密备份**。
>
> 最后更新：2027-01-01（换回 16GB DDR4 实测通过：15733MB、压测 0 错、healthcheck PASS 41/WARN 1、公网入口 73/0） ｜ 硬件：Intel N100 · **16GB DDR4-3200** · 512GB NVMe + 2×12TB HDD

---

## 为什么是这套架构

| 需求 | 方案 |
|---|---|
| 日常用（相册备份、影视墙、文件共享、手机 App） | **VM118 fnOS 飞牛**（原生 fnOS 应用生态：影视 / 相册 / 网盘 / Docker） |
| 大容量与冗余（两块 12T 机械盘、NFS 共享） | **VM117 群晖 SA6400 (DSM 7.2.1)**，两块 12T 直通，NFS 导出给飞牛做远程挂载 |
| 公网访问（无需公网 IP / 不开入站端口） | **Cloudflare Tunnel** 命名隧道 + 自有域名 `nas.example.com` 的 8 个子域名（见下表） |
| 串流游戏 / 远程桌面（Moonlight） | **VM101 Win10Pro**，N100 核显（`8086:46D1`）经 `legacy-igd=1 + romfile=12-n100-q10.rom` 直通，Sunshine 使用 QuickSync `h264_qsv/hevc_qsv`，手动开机 |
| 监控与告警 | **Beszel v0.22**（hub + PVE/fnOS 两个 agent，合计约 70MB 内存），附 **MCP 只读接口** 供 AI 助手查询 |
| 配置级灾备 | **restic 0.18** 每日 03:30 把 PVE/fnOS 配置加密备份到 12T 硬盘（NFSv3） |
| 内存（2027-01-01 已换 16GB） | 16GB 下 117+118+110 同开 available ~8G、zram 自动 7.7G（zstd）+ swappiness=100；8GB 时代 117=3G 常驻、118=3G 与 101=5G **二选一**（`switch-to-101.sh` / `switch-to-118.sh` 保留）；101+118 同开与 117/118→4G 待 24h 后调优 |
| 免配置错乱 | 网络脚本 `setup_nas_network.sh` + `nas-nat.sh` + 开机兜底 `nas-net-fallback` 全固化 |

> **核显直通结论（已实测）**：PVE 8.4 / QEMU 9.2 的 `legacy-igd` 认不出 N100 核显 `0x46D1`（Win10 Code 43，Moonlight 503）。升级到 **PVE 9.3.1 / QEMU 11.1.3 / 内核 7.0.14** 后，按 `second-env §五` 给 101 配 `hostpci0: 0000:00:02,romfile=12-n100-q10.rom,legacy-igd=1` + `vga: none`，Win10 内 Intel UHD 驱动正常（无 Code 43），Sunshine 启动即找到 `h264_qsv` / `hevc_qsv` 编码器并出流。**`12-n100-q10.rom` 属第三方固件，不随本仓库分发**，请按 `second-env §五` 自行获取并放到 `/usr/share/kvm/`。118 不再直通核显（核显归 101）。

## 架构一览

```
                互联网 (Cloudflare 边缘, 无需公网 IP)
                              │  cloudflared (token 隧道)
   ┌──────────────────────────┴───────────────────────────┐
   │                PVE 9.3.1 (N100, 16G, 内核 7.0.14)     │
   │  vmbr2 192.168.1.12/24 (bond0 ← enp2s0)               │
   │  vmbr0 192.168.110.10/24 (内网桥 + dnsmasq)           │
   │                                                       │
   │  VM117 SA6400 DSM 7.2.1 (3G, 自启 order=1,up=90)      │
   │     └ sata2/sata3 直通 2×12T (volume2/volume3)        │
   │        NFS 导出 /volume2/fnos /volume3/fnos2          │
   │  VM118 fnOS (3G, 自启 order=2, 无 hostpci)             │
   │     └ /vol02/* = 远程挂载 VM117 的 NFS (影视库)        │
   │     └ 影视 5666/5667 / 相册 / Docker / vol02-automount │
   │  VM101 Win10Pro (5G, 手动; hostpci0 核显 legacy-igd   │
   │        + hostpci1 音频, vga none; Sunshine QSV)        │
   │  LXC110 Debian-Docker (lucky 3.8.1 / Sun-Panel 2.0.3  │
   │        / Portainer CE 2.45.6; :3002 / :9000)           │
   │                                                       │
   │  宿主服务: nas-autonet nas-nat nas-wol dnsmasq         │
   │           cloudflared beszel(:8090) beszel-agent       │
   │           nas-backup.timer(restic)  zramswap           │
   └───────────────────────────────────────────────────────┘
```

## 公网域名（最终版）

| 域名 | 上游 | 说明 |
|---|---|---|
| `nas.example.com` | `http://192.168.110.20:3002` | Sun-Panel 导航门户（入口汇总；V2 需 `Accept: text/html`） |
| `pve.nas.example.com` | `https://127.0.0.1:8006` | Proxmox VE 管理面板 |
| `fnos.nas.example.com` | `http://192.168.110.118:5666` | 飞牛 fnOS（HTTP 端口） |
| `fnos2.nas.example.com` | `https://192.168.110.118:5667` | 飞牛 fnOS（HTTPS） |
| `dsm.nas.example.com` | `https://192.168.110.12:5001` | 群晖 SA6400 DSM |
| `mon.nas.example.com` | `http://127.0.0.1:8090` | Beszel 监控面板 / `/mcp` AI 接口 |
| `sunshine.nas.example.com` | `https://192.168.110.101:47990` | Sunshine 管理页（VM101 手动开机才通） |
| `ssh.nas.example.com` | `tcp://127.0.0.1:22` | 公网 SSH（需本机 `cloudflared access tcp`） |

> 旧根域名 AAAA（LuckyDDNS 的 IPv6）、`ikuai`、`spice` 三个过期记录已删除；隧道兜底为 `http_status:404`。DNS 实际记录见 `configs/cloudflare/dns_records.json`。

## 目录

| 路径 | 内容 |
|---|---|
| [`docs/01_资产与架构总览.md`](docs/01_资产与架构总览.md) | 硬件/网络/虚拟化/服务/域名全景（PVE 9 最终版） |
| [`docs/02_账号与访问入口_脱敏.md`](docs/02_账号与访问入口_脱敏.md) | 入口与账号名（无密码） |
| [`docs/03_部署SOP_从零重建.md`](docs/03_部署SOP_从零重建.md) | 从裸机到可用的全流程（含 PVE 8→9 升级路径） |
| [`docs/04_体检与迭代记录.md`](docs/04_体检与迭代记录.md) | 历史问题、两轮迭代（功能优化 + PVE9/核显直通）、体检结果 |
| [`docs/05_日常运维与应急.md`](docs/05_日常运维与应急.md) | 常用命令、101/118 切换、故障对照、回滚 |
| [`docs/06_备份与恢复.md`](docs/06_备份与恢复.md) | restic 备份结构与恢复步骤 |
| [`docs/07_域名与公网入口说明.md`](docs/07_域名与公网入口说明.md) | Cloudflare 隧道、DNS、修改方法 |
| [`docs/08_GitHub开源调研与采纳报告.md`](docs/08_GitHub开源调研与采纳报告.md) | 近两年开源项目排名、采纳/不采纳理由（含 PVE-Tools-9 等） |
| [`second-env/`](second-env/README.md) | **lrs 第二环境 NAS 部署方案**（新硬件/异地复刻 + §五 核显直通实测记录） |
| [`scripts/`](scripts/) | PVE / fnOS 运行脚本与 systemd 单元、自检脚本、`switch-to-101/118.sh` |
| [`configs/`](configs/) | 脱敏后的配置样例（网络、fstab、VM 配置、apt 源、隧道 ingress 等） |

## 快速自检

```bash
# 在 PVE(192.168.1.12) 上（依赖 host 已配置好 NAS_DOMAIN 或命令行传入）
bash /root/nas_healthcheck.sh                                    # 健康检查（版本/网络/VM/SMART/备份/挂载）
NAS_DOMAIN=nas.example.com bash /root/nas_public_entry_check.sh  # 公网入口 73 项自检
```

最近一次结果（2027-01-01 01:06，**16GB DDR4-3200**，PVE 9.3.1 / QEMU 11.1.3 / 内核 7.0.14，117+118+110 running、101 stopped）：`free -m` total **15733MB** / available **8073~8532MB**；3 轮内存压测 0 错、EDAC CE/UE=0；`healthcheck` **PASS 41 / WARN 1 / FAIL 0**（唯一 WARN = 101 手动停用，内存 WARN 已消失）；`public_entry_check` **PASS=73 FAIL=0**；`systemctl --failed`（PVE）=0。fnOS 118：failed=0、qemu-guest-agent/backup_service/nmbd/winbind/exim4/trim_main active；SMB 开关在 fnOS 内默认关（需网页端打开，当前已手动 start smbd、445 监听）。

## 安全与脱敏声明

- 本仓库 **不包含任何明文密码、Token、私钥、隧道 ID、Zone ID、Account ID、邮箱、注册表 hive 或含密备份**；`docs/02` 仅列入口与账号名，全部为占位符。
- 域名统一用 `nas.example.com`，隧道/账户 ID 用 `<TUNNEL_ID>` / `<ZONE_ID>` / `<ACCOUNT_ID>` 占位；内网 IP 为 RFC1918 私网地址，保留作部署示例，复刻时请按自己网段修改。
- `12-n100-q10.rom` 为第三方修改固件，不纳入本仓库、不随附分发。
- 使用的第三方组件均为各自开源许可（MIT / GPL 等），见各项目主页；本仓库自有脚本与文档以 MIT 发布。

## License

MIT © 2026 lrs-nas contributors
