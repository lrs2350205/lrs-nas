#!/bin/bash
# NAS 网络固化 v3 (2026-12-30) —— vmbr2(192.168.1.12, 有线 bond0) <-> vmbr0(192.168.110.0/24) <-> VMs/LXC
# 与旧版区别：出口网卡 wlo1 -> vmbr2（有线绑定口），WiFi 已弃用
sysctl -w net.ipv4.ip_forward=1 >/dev/null
iptables -t nat -C POSTROUTING -s 192.168.110.0/24 -o vmbr2 -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s 192.168.110.0/24 -o vmbr2 -j MASQUERADE
# Sunshine -> VM101 (192.168.110.101)
for p in 47984 47989 47990 48010 47998 47999 48000 48002 52020 52021 52022; do
  for proto in tcp udp; do
    iptables -t nat -C PREROUTING -i vmbr2 -p $proto --dport $p -j DNAT --to-destination 192.168.110.101:$p 2>/dev/null || iptables -t nat -A PREROUTING -i vmbr2 -p $proto --dport $p -j DNAT --to-destination 192.168.110.101:$p
  done
done
# fnOS -> VM118 (192.168.110.118)
for p in 5666 5667 8000; do
  iptables -t nat -C PREROUTING -i vmbr2 -p tcp --dport $p -j DNAT --to-destination 192.168.110.118:$p 2>/dev/null || iptables -t nat -A PREROUTING -i vmbr2 -p tcp --dport $p -j DNAT --to-destination 192.168.110.118:$p
done
# 把 LXC 的 veth 挂回 vmbr0（防 ifreload 重建网桥后掉线）
for dev in $(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -E '^veth'); do
  ip -o link show "$dev" 2>/dev/null | grep -q 'master vmbr0' || ip link set "$dev" master vmbr0 2>/dev/null
done
# 主动通告管理口 MAC（ARP 刷新）
arping -U -I vmbr2 -c 2 192.168.1.12 >/dev/null 2>&1
exit 0
