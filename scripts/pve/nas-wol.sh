#!/bin/bash
# NAS WoL 参数固化 —— 随硬盘走，换机后自动对每个有线网卡开启 Wake-on-LAN
# 小匠 2026-12-23
LOG=/var/log/nas-wol.log
echo "[$(date '+%F %T')] === WoL 配置开始 ===" >> "$LOG"

for nic in /sys/class/net/*; do
    n=${nic##*/}
    [ "$n" = "lo" ] && continue
    # 跳过无线、桥接、虚拟网卡
    [ -d "$nic/wireless" ] && continue
    [ -d "$nic/bridge" ] && continue
    case "$n" in vmbr*|veth*|docker*|bonding_masters|tailscale*|wg*) continue;; esac
    [ -e "$nic/device" ] || continue

    sup=$(ethtool "$n" 2>/dev/null | awk -F': *' '/Supports Wake-on/{print $2}')
    [ -z "$sup" ] && continue
    echo "[$(date '+%F %T')] $n 支持WoL=$sup" >> "$LOG"
    if echo "$sup" | grep -q 'g'; then
        ethtool -s "$n" wol g 2>>"$LOG"
        now=$(ethtool "$n" 2>/dev/null | awk -F': *' '/Wake-on/{print $2}')
        echo "[$(date '+%F %T')] $n 已设置 WoL=$now" >> "$LOG"
    fi
    # 启用内核 pci wakeup（若存在）
    if [ -f "$nic/device/power/wakeup" ]; then
        echo enabled > "$nic/device/power/wakeup" 2>>"$LOG"
        echo "[$(date '+%F %T')] $n pci wakeup=$(cat "$nic/device/power/wakeup" 2>/dev/null)" >> "$LOG"
    fi
done

# 确保转发和非严苛 rp_filter（虚拟机联网需要）
sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
echo "[$(date '+%F %T')] === WoL 配置完成 ===" >> "$LOG"
exit 0
