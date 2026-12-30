# lrs NAS · 一台 N100 小主机的全能家庭 NAS

> 基于 **Proxmox VE 8.4** 的单机家庭 NAS：飞牛 fnOS 负责日常文件/相册/影视，群晖 SA6400 负责两块 12T 大容量存储与 NFS，Win10 预留串流；公网入口全部走 **Cloudflare Tunnel + 自有域名**，并配有 **Beszel 轻量监控（含 MCP AI 接口）** 与 **restic 加密备份**。
>
> 最后更新：2026-12-30 ｜ 硬件：Intel N100 · 8GB RAM · 512GB NVMe + 2×12TB HDD

---

## 为什么是这套架构

| 需求 | 方案 |
|---|---|
| 日常用（相册备份、影视墙、文件共享、手机 App） | **VM118 fnOS 飞牛**（原生 fnOS 应用生态：影视 / 相册 / 网盘 / Docker） |
| 大容量与冗余（两块 12T 机械盘、NFS 共享） | **VM117 群晖 SA6400 (DSM 7.2.1)**，两块 12T 直通，NFS 导出给飞牛做远程挂载 |
| 公网访问（无需公网 IP / 不开入站端口） | **Cloudflare Tunnel `nas-pve`** + 自有域名 `lrs2350205.dpdns.org` 的多个子域名 |
| 监控与告警 | **Beszel v0.22**（hub + PVE/fnOS 两个 agent，合计约 70MB 内存），附 **MCP 只读接口** 供 AI 助手查询 |
| 配置级灾备 | **restic 0.14** 每日 03:30 把 PVE/fnOS 配置加密备份到 12T 硬盘（NFSv3） |
| 内存紧张（8GB）的调优 | 两台主力 VM 各 3GB；**zram (zstd 3.8G)** 优先压缩交换；swappiness=100 |
| 免配置错乱 | 网络脚本 `setup_nas_network.sh` + `nas-nat.sh` + 开机兜底 `nas-net-fallback` 全固化 |

> 关于 Win10 串流（Moonlight/Sunshine）：N100 核显 `0x46D1` 在 PVE 8.4 / QEMU 9.2 的 `legacy-igd` 直通下无法被 Win10 识别（Code 43），串流返回 503。修复需升级到 **PVE 9.x / QEMU 11.x** 并配合 N100 GOP ROM（`12-n100-q10.rom`），已写入 [第二环境部署方案](second-env/README.md)。

## 架构一览

```
                互联网 (Cloudflare 边缘, 无需公网 IP)
                              │  cloudflared (token 隧道 nas-pve)
   ┌──────────────────────────┴───────────────────────────┐
   │                     PVE 8.4.21 (N100, 8G)            │
   │  vmbr2 192.168.1.12/24 (bond0 ← enp2s0)               │
   │  vmbr0 192.168.110.10/24 (内网桥 + dnsmasq)           │
   │                                                       │
   │  VM117 SA6400 DSM 7.2.1 (3G, 自启 order=1)            │
   │     └ sata2/sata3 直通 2×12T (volume2/volume3)        │
   │        NFS 导出 /volume2/fnos /volume3/fnos2          │
   │  VM118 fnOS 1.2 (3G, 自启 order=2, hostpci0 核显)      │
   │     └ /vol02/* = 远程挂载 VM117 的 NFS (影视库)        │
   │     └ 影视 5667 / 相册 / Docker / vol02-automount.timer│
   │  VM101 Win10Pro (6G, 手动; Sunshine, hostpci1 音频)    │
   │  LXC110 Debian-Docker (Sun-Panel:3002, Lucky, Portainer)│
   │                                                       │
   │  宿主服务: nas-autonet nas-nat nas-wol dnsmasq         │
   │           cloudflared beszel(:8090) beszel-agent       │
   │           nas-backup.timer(restic)  zramswap           │
   └───────────────────────────────────────────────────────┘
```

## 公网域名（最终版）

| 域名 | 上游 | 说明 |
|---|---|---|
| `lrs2350205.dpdns.org` | `http://192.168.110.20:3002` | Sun-Panel 导航门户（入口汇总） |
| `pve.lrs2350205.dpdns.org` | `https://127.0.0.1:8006` | Proxmox VE 管理面板 |
| `fnos.lrs2350205.dpdns.org` | `http://192.168.110.118:5666` | 飞牛 fnOS（HTTP 端口） |
| `fnos2.lrs2350205.dpdns.org` | `https://192.168.110.118:5667` | 飞牛 fnOS（HTTPS） |
| `dsm.lrs2350205.dpdns.org` | `https://192.168.110.12:5001` | 群晖 SA6400 DSM |
| `mon.lrs2350205.dpdns.org` | `http://127.0.0.1:8090` | Beszel 监控面板 / `/mcp` AI 接口 |
| `sunshine.lrs2350205.dpdns.org` | `https://192.168.110.101:47990` | Sunshine 管理页（VM101 手动开机才通） |
| `ssh.lrs2350205.dpdns.org` | `tcp://127.0.0.1:22` | 公网 SSH（需本机 `cloudflared access tcp`） |

> 旧根域名 AAAA（LuckyDDNS 的 IPv6）、`ikuai`、`spice` 三个过期记录已删除；隧道兜底为 `http_status:404`。

## 目录

| 路径 | 内容 |
|---|---|
| [`docs/01_资产与架构总览.md`](docs/01_资产与架构总览.md) | 硬件/网络/虚拟化/服务/域名全景（最终版） |
| [`docs/02_账号与访问入口_脱敏.md`](docs/02_账号与访问入口_脱敏.md) | 入口与账号名（无密码） |
| [`docs/03_部署SOP_从零重建.md`](docs/03_部署SOP_从零重建.md) | 从裸机到可用的全流程 |
| [`docs/04_体检与迭代记录.md`](docs/04_体检与迭代记录.md) | 历史问题、已修项、最终体检结果 |
| [`docs/05_日常运维与应急.md`](docs/05_日常运维与应急.md) | 常用命令、故障对照、回滚 |
| [`docs/06_备份与恢复.md`](docs/06_备份与恢复.md) | restic 备份结构与恢复步骤 |
| [`docs/07_域名与公网入口说明.md`](docs/07_域名与公网入口说明.md) | Cloudflare 隧道、DNS、修改方法 |
| [`docs/08_GitHub开源调研与采纳报告.md`](docs/08_GitHub开源调研与采纳报告.md) | 近两年开源项目排名、采纳/不采纳理由 |
| [`second-env/`](second-env/README.md) | **lrs 第二环境 NAS 部署方案**（新硬件/异地/升级 PVE 9 的复刻方案） |
| [`scripts/`](scripts/) | PVE / fnOS 运行脚本与 systemd 单元、自检脚本 |
| [`configs/`](configs/) | 脱敏后的配置样例（网络、dnsmasq、隧道 ingress 等） |

## 快速自检

```bash
# 在 PVE(192.168.1.12) 上
bash /root/nas_healthcheck.sh          # 健康检查（内存/VM/SMART/备份/挂载）
bash /root/nas_public_entry_check.sh   # 公网入口 70 项自检
```

最近一次结果：`healthcheck` 仅 1 条预期 WARN（VM101 手动停用未开）；`public_entry_check` **PASS=70 FAIL=0**。

## 安全与脱敏声明

- 本仓库 **不包含任何明文密码、Token、私钥、注册表 hive 或含密备份**；`docs/02` 仅列入口与账号名。
- 域名、内网 IP、主机名均为示例性保留（均为 RFC1918 内网地址）；如果你要复刻，请替换为自己的域名、隧道与凭据。
- 使用的第三方组件均为各自开源许可（MIT / GPL 等），见各项目主页；本仓库自有脚本与文档以 MIT 发布。

## License

MIT © 2026 lrs2350205
