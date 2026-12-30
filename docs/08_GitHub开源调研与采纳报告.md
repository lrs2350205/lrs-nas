# 08 · GitHub 开源调研与采纳报告（2026-12-30）

> 调研目的：在「① 硬件边界（N100 4C / 8G / 512G NVMe + 2×12T）② 方便使用 ③ 符合 NAS/飞牛 fnOS 部署 ④ 吃上这两年 AI 与工程进步」四条约束下，找出近两年与本项目相关的开源项目，按热度与契合度排名，**能落地的当轮就落，不能落地的写清原因**。
> 数据来源：`gh search repos`（GitHub 官方 API，2026-12-30 查）与各项目主页 README/Release；星数为当时快照。

## 一、结论先行（本轮实际落地 4 件）

| 落地项 | 来源项目 | 为什么选它 |
|---|---|---|
| Beszel v0.22.0 监控（hub+2 agents）+ **MCP 只读接口** | [henrygd/beszel](https://github.com/henrygd/beszel) 28.5k★ | 单二进制 Go，hub+agent 合计 ~70MB（N100 8G **关键**）；SMART 直采、容器/系统指标、告警、webhook；**MCP=true 一条环境变量即开 AI 可读工具**（10 个 tool），是「AI 进步」红利里最直接的一个 |
| restic 0.14 每日配置备份 | [restic/restic](https://github.com/restic/restic) 38.3k★ | 单二进制、去重加密、NFS 仓库、`forget --prune` 保留策略；`restore`/`check` 已实测，补上「零自动备份」的最大隐患 |
| zram (zstd) + swappiness=100 + VM118 降到 3G | 内核自带 / `zram-tools`（Debian 源） | 8G 内存跑 3 台 VM 必须靠压缩交换；零外部依赖，收益立竿见影：可用内存 0.38G→1.3G |
| fnOS 自愈 timer（vol02-automount）已保留 + 文档化 | 自研（结合 fnOS 远程挂载行为） | 解决重启后影视库打不开的高频故障；定时 2 分钟检查，恢复 `cloud_storage_dav.service` |

其余均为「调研后**不采纳**」或「仅借鉴思路」，原因见 §三。

## 二、调研总表（按 Stars 降序，带本项目评价）

### A. 通用 NAS / 自托管 / 运维基础设施

| 排名 | 项目 | Stars | 一句话 | 契合度 | 采纳 |
|---|---|---|---|---|---|
| 1 | [ollama/ollama](https://github.com/ollama/ollama) | 191.9k | 本地跑 LLM | 低（8G 内存 + N100 跑 7B 都吃力，且 117/118 已占满） | ❌ |
| 2 | [open-webui/open-webui](https://github.com/open-webui/open-webui) | 162.5k | LLM 网页前端 | 低（无本地模型可接；若接云端 API 也要 1G+ 内存） | ❌ |
| 3 | [immich-app/immich](https://github.com/immich-app/immich) | 124.8k | 自托管相册 | 低（fnOS 自带相册已够用；immich 需 PG+Redis+ML，8G 撑不住，还要转码） | ❌ |
| 4 | [louislam/uptime-kuma](https://github.com/louislam/uptime-kuma) | 96.1k | 拨测/状态页 | 中（Node 版 ~150MB；Beszel 已覆盖主机/容器指标+告警，不重复叠加） | ❌ |
| 5 | [netdata/netdata](https://github.com/netdata/netdata) | 82.1k | 全能监控 | 低（agent 常驻 200MB+，功能过剩；Beszel 足够） | ❌ |
| 6 | [jellyfin/jellyfin](https://github.com/jellyfin/jellyfin) | 61.1k | 媒体库 | 低（fnOS 影视已用 NFS 挂 SA6400 的 4T 库；jellyfin 转码吃 CPU，无核显给 118 之外的机器） | ❌ |
| 7 | [restic/restic](https://github.com/restic/restic) | 38.3k | 加密去重备份 | **高** | ✅ |
| 8 | [CasaOS](https://github.com/IceWhaleTech/CasaOS) | 37.9k | 个人云面板 | 低（fnOS 本身就是其同类更完整形态，不能叠装） | ❌ |
| 9 | [1Panel-dev/1Panel](https://github.com/1Panel-dev/1Panel) | 37.7k | 服务器/Docker 面板 | 中（已用 Portainer+lucky+Sun-Panel；1Panel 浏览器安装，占用大） | ❌ |
| 10 | [gethomepage/homepage](https://github.com/gethomepage/homepage) | 34.3k | 导航页 | 中（已用 Sun-Panel 做根域名门户；同类不重复） | ❌（备选替换 Sun-Panel） |
| 11 | [netbirdio/netbird](https://github.com/netbirdio/netbird) | 32.4k | WireGuard 组网 | 低（要自建/云管理面；目前 Cloudflare 隧道够用） | ❌（远期可选：外网访问内网全端口） |
| 12 | [karakeep-app/karakeep](https://github.com/karakeep-app/karakeep) | 31.6k | AI 书签 | 低（需浏览器抓取 + AI key，占内存） | ❌ |
| 13 | [community-scripts/ProxmoxVE](https://github.com/community-scripts/ProxmoxVE) | 30.5k | PVE 容器/VM 一键脚本 | 中（LXC 110 已手建；其脚本思路可借鉴） | ❌（借鉴） |
| 14 | [henrygd/beszel](https://github.com/henrygd/beszel) | 28.5k | 轻量监控 | **高** | ✅ |
| 15 | [navidrome/navidrome](https://github.com/navidrome/navidrome) | 25.7k | 音乐流 | 低（需求未提） | ❌ |
| 16 | [louislam/dockge](https://github.com/louislam/dockge) | 25.1k | Compose 管理 | 低（Portainer 已覆盖） | ❌ |
| 17 | [cloudflare/cloudflared](https://github.com/cloudflare/cloudflared) | 17.1k | 隧道客户端 | **高（已用）** | ✅ 已在用 |
| 18 | [kopia/kopia](https://github.com/kopia/kopia) | 15.2k | 备份 | 中（与 restic 二选一，restic 更成熟且已跑通） | ❌（替代方案） |
| 19 | [borgbackup/borg](https://github.com/borgbackup/borg) | 14.2k | 备份 | 中（需 SSH 仓库；restic 对 NFS 更直接） | ❌ |
| 20 | [moghtech/komodo](https://github.com/moghtech/komodo) | 13.3k | 部署/监控平台 | 低（Rust 多组件，内存/复杂度不匹配） | ❌ |
| 21 | [openmediavault](https://github.com/openmediavault/openmediavault) | 7.2k | NAS 发行版 | 低（已选 fnOS+DSM 组合） | ❌ |
| 22 | [Tzahi12345/YoutubeDL-Material](https://github.com/Tzahi12345/YoutubeDL-Material) | 3.2k | 视频下载 | 低（fnOS Docker 已有 bili-sync-rs） | ❌ |

### B. 飞牛 fnOS 生态（与本项目平台直接相关）

| 排名 | 项目 | Stars | 一句话 | 评价 |
|---|---|---|---|---|
| 1 | [huilang-me/CF-Server-Monitor](https://github.com/huilang-me/CF-Server-Monitor) | 4.3k | Cloudflare Workers + D1 的服务器监控，宣布支持 fnOS | 思路借鉴：零成本公有云拨测；但需 Workers/D1 权限（本项目 token 无此权限），且 Beszel 已覆盖 → ❌ |
| 2 | [ophub/fnnas](https://github.com/ophub/fnnas) | 3.6k | fnOS 盒子/ARM 刷机打包 | 低（本项目 x86 PVE，不需要） |
| 3 | [EWEDLCM/FnDepot](https://github.com/EWEDLCM/FnDepot) | 1.2k | 第三方 fnOS 应用源 | 中（可装社区 fpk；**安全上未采纳**，官方源优先，侧载需逐个审） |
| 4 | [conversun/fnos-apps](https://github.com/conversun/fnos-apps) | 1.1k | 175+ 第三方 .fpk 应用商店 | 同上，仅作参考目录 |
| 5 | [wangwanjie/gately](https://github.com/wangwanjie/gately) | 1.0k | 自托管网关/聚合 | 低（Sun-Panel + Lucky 已覆盖） |
| 6 | [javycoder/fnos_music_ext](https://github.com/javycoder/fnos_music_ext) | 1.0k | fnOS 音乐扩展 | 低（无此需求） |
| 7 | [Cp0204/SmartStrm](https://github.com/Cp0204/SmartStrm) | 0.83k | 影视 STRM 生成（让飞牛影视挂网盘/远程库） | 中（若将来上 115/阿里云盘可用；当前 SA6400 NFS 已满足） |
| 8 | [yujian0815/fnmedia-ext](https://github.com/yujian0815/fnmedia-ext) | 0.78k | 飞牛影视 AI 找片/在线扩展 2.0（fnOS 1.2+） | **中高、可借鉴**：与本项目 1.2.1202 兼容，属「AI 红利」类；因其需在 fnOS 注入脚本、有维护/兼容风险，本轮**未装**，列为可选增强 |
| 9 | [linyuan0213/nexus-media](https://github.com/linyuan0213/nexus-media) | 0.60k | 媒体整理/刮削 | 低（fnOS 影视自带刮削） |
| 10 | [FNOSP/FlyNarwhal](https://github.com/FNOSP/FlyNarwhal) | 0.55k | fnOS 社区工具 | 低 |
| 11 | [chenpingonline/Clash-for-fnos](https://github.com/chenpingonline/Clash-for-fnos) | 0.37k | fnOS 上跑 Clash | 低（不需要） |
| 12 | [BG-Mink/moo](https://github.com/BG-Mink/moo) | 0.20k | 小工具 | 低 |
| 13 | [a0yami/fnos-rce-chain](https://github.com/a0yami/fnos-rce-chain) | 0.18k | 披露 fnOS ≤1.15 的 RCE 链（1.18 修复） | **安全参考**：核验本机 trim **1.2.1202 > 1.18**，不在影响范围 → 记录在 `docs/04` |
| 14 | [yuexps/deepseek.harness.fnos](https://github.com/yuexps/deepseek.harness.fnos) | 0.13k | fnOS 上跑 AI harness | 低（资源不够） |
| 15 | [thshu/fnos-tv](https://github.com/thshu/fnos-tv) | 0.13k | fnOS 电视端 | 低 |
| 16 | [lida10096/Docker-fnOS](https://github.com/lida10096/Docker-fnOS) | 0.15k | Docker 版 fnOS | 低（已在 VM 里原生装） |
| 17 | [wukongdaily/boxadb-fnos](https://github.com/wukongdaily/boxadb-fnos) | 0.15k | 盒子 ADB | 低 |

### C. 8GB 内存 / N100 专项经验（社区常见共识，非单一仓库）

| 做法 | 采纳 |
|---|---|
| zram（zstd）+ `vm.swappiness=100`：让压缩内存优先于磁盘 swap | ✅ |
| 控制自启 VM 内存总额 ≤ 物理内存 × 0.8，大内存 VM 改手动 | ✅（118→3G；101 手动） |
| 用 Go/Rust 单二进制小工具（Beszel/cloudflared）替代 Node/Java 重面板 | ✅ |
| LXC 共享宿主内存，不预留 | ✅（110） |
| 监控自带 SMART，不另装 smartd 全家桶 | ✅（Beszel） |

## 三、为什么这些没落地（逐条理由）

1. **硬件边界**：8G 内存 + N100 4 核。immich（需 PG+Redis+ML，常驻 1.5G+）、netdata（200MB+）、open-webui/ollama（本地模型 ≥4G）、1Panel（浏览器型面板重）都会把刚优化出的 1.3G 可用内存吃光，直接排除。
2. **「方便使用」**：已有 fnOS 影视/相册、Sun-Panel 门户、Portainer、lucky，不叠加同类（uptime-kuma、homepage、dockge、gately、jellyfin、openmediavault）。
3. **「符合飞牛部署」**：fnOS 生态项目（fnos-apps/FnDepot/fnmedia-ext/SmartStrm）里，应用商店类涉及第三方 fpk 来源安全，本轮只登记不安装；`fnmedia-ext` 属可选增强，等主人明确要「AI 找片」再装（1.2+ 兼容已确认）。
4. **数据/权限**：CF-Server-Monitor 需要 Workers+D1 权限（当前 CF token 无此权，且 Beszel 已覆盖监控需求）。
5. **重复建设**：restic vs kopia/borg → 选 restic（apt 有、NFS 直写、已实测 restore/check）；netbird 组网 → 当前隧道已够，若将来要公网直连内网全端口（如 Moonlight UDP，隧道不支持 UDP）再上。

## 四、「AI 进步」在本轮的具体体现

| 过去做法 | 2026 做法（已落地） |
|---|---|
| 用网页肉眼盯面板、出问题再 SSH 翻日志 | Beszel **MCP 只读接口**（`https://mon.nas.example.com/mcp`，Bearer API Key，10 个 tools：get_system/list_systems/get_system_stats/get_container_stats/get_disk_health/list_alerts/list_alert_events/list_containers/list_services/list_network_monitors），AI 助手可直接回答「现在内存/磁盘/哪台挂了」 |
| 人工记忆配置、改动靠自觉备份 | restic 每日 03:30 + `nas-backup.timer`，`restore latest` 一条命令回滚 |
| 手工调内存、卡了才加 swap | zram zstd + swappiness + VM 内存配额一次算清（可用 0.38G→1.3G） |
| 自检靠零散命令 | `nas_healthcheck.sh` v2.0（36 项）+ `nas_public_entry_check.sh` v2.1（70 项 PASS/FAIL 判定），任何 AI/人 30 秒拿到结论 |
| 文档散落 | 本仓库 `docs/01~08` + `second-env/` + `scripts/` + `configs/`，可作为下一台 NAS 的施工图 |

## 五、复现调研的命令（可复核）

```bash
gh search repos "fnos" --sort stars --limit 30 --json fullName,stargazersCount,description
gh search repos "proxmox homelab backup" --sort stars --limit 30
gh search repos "self-hosted nas" --sort stars --limit 30
gh search repos "lightweight monitoring docker" --sort stars --limit 20
# 注：个别查询在弱网下可能 EOF，加 sleep 重试即可
```

## 六、第二轮调研（2026-12-30 晚：PVE 9.x / QEMU 11 / 核显直通 / 容器新版）

> 目标：为「升级 PVE 9.x + QEMU 11 + `12-n100-q10.rom` 修核显直通 + 全软件检查升级」找可借鉴项。检索命令：`gh search repos "proxmox" --sort stars`、`gh search repos "proxmox 9"`、`gh search repos "proxmox igd passthrough"`、`gh search repos "fnos"`；数据为 2026-12-30 晚快照。

| 排名 | 项目 | Stars | 一句话 | 契合度 / 采纳 |
|---|---|---|---|---|
| 1 | [PVE-Tools/PVE-Tools-9](https://github.com/PVE-Tools/PVE-Tools-9) | 2.3k | 面向 PVE 9.x 的交互式运维工具箱（源管理、升级辅助、换源、监控、磁盘等，GPL-3.0，官网 pve.ciriu.com） | **中：仅借鉴菜单式检查清单思路，不安装**——其官方 README 亦声明「会执行你要求的任何操作，无论多荒谬/破坏性」，对 8G 常驻生产机风险大于收益；升级用官方 `pve8to9` + apt 完成并全程留日志 |
| 2 | [alexandreravelli/Securing-SSH-Access-on-Proxmox-VE-9](https://github.com/alexandreravelli/Securing-SSH-Access-on-Proxmox-VE-9) | 80 | PVE 9 SSH 加固清单 | 借鉴：保留密钥登录思路，公网 SSH 只走隧道 `ssh.nas.example.com`（本机 `cloudflared access tcp`），未开放直连 |
| 3 | [Hotte512/hotte-pve-tools](https://github.com/Hotte512/hotte-pve-tools) | 55 | 个人 PVE 小工具集 | 低：功能零散 |
| 4 | [abualialfatih23/PVE-9-Hardening](https://github.com/abualialfatih23/PVE-9-Hardening) | 18 | PVE 9 加固脚本 | 低：脚本化硬改，回退成本高 |
| 5 | [MaximShmyrev/proxmox-community-repo](https://github.com/MaximShmyrev/proxmox-community-repo) | 12 | PVE 社区仓库 | 低：官方 `pve-no-subscription` 已够用 |
| 6 | [gdy666/lucky](https://github.com/gdy666/lucky) | — | 反向代理/DDNS/端口转发（110 在用） | ✅ **升级**：v2.17.3 → **3.8.1**（经 `docker.1panel.live` 加速源） |
| 7 | [hslr-s/sun-panel](https://github.com/hslr-s/sun-panel) | — | 导航门户（根域名上游） | ✅ **升级**：v1 → **V2.0.3**（自动迁移数据并备份） |
| 8 | [portainer/portainer](https://github.com/portainer/portainer) | — | 容器管理 | ✅ **升级**：1.24.2 → **CE 2.45.6**（`-ce:lts` 镜像，数据平滑迁移） |
| 9 | [Sunshine (LizardByte)](https://github.com/LizardByte/Sunshine) | — | 自托管串流服务端 | ⏸ **未升级**：官方 release `v2026.914.233613`；本机为 2024.1025 第三方汉化版，配合 `sunshine.conf` 指定 adapter/output 已实测出流（QSV HEVC），升级有行为变化风险，记为可选 |
| 10 | fnOS 生态（延续 §B） | — | CF-Server-Monitor 等 | 无新增采纳 |

**本轮落地结论**：PVE 9 升级与核显直通不依赖任何第三方脚本（官方工具链 + 社区 ROM `12-n100-q10.rom` 仅作固件，不入库）；容器三件套全部换当前版本镜像并验证；安全类项目只吸收「公网入口只走隧道」这一条既有实践。
