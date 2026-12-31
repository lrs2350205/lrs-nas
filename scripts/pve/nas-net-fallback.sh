#!/bin/bash
# 开机 75 秒后的兜底：如果管理 IP 192.168.1.12 没有出现在任何网卡上，
# 就直接把 192.168.1.12 配到有载波的那个物理口上（不依赖 bond/桥），保证 SSH 永远进得来。
LOG=/var/log/nas-net-fallback.log
echo "[$(date '+%F %T')] 兜底检查" >> "$LOG"
if ip -4 -o addr | grep -q '192.168.1.12/'; then echo "  OK: 192.168.1.12 已在 $(ip -4 -o addr | awk 'index($4,"192.168.1.12/")==1 {print $2}' | tr '\n' ' ')" >> "$LOG"; exit 0; fi
for n in enp2s0 enp4s0; do ip link set dev $n up 2>/dev/null; done
sleep 3
for n in enp2s0 enp4s0; do
  if [ "$(cat /sys/class/net/$n/carrier 2>/dev/null)" = "1" ]; then
    ip addr replace 192.168.1.12/24 dev $n
    ip route replace default via 192.168.1.1 dev $n
    echo "  FALLBACK: 已在 $n 上直接配置 192.168.1.12（bond/vmbr2 未起来）" >> "$LOG"
    exit 0
  fi
done
echo "  FAIL: 两个物理口都没有载波（网线没插好）" >> "$LOG"
