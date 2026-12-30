#!/bin/bash
# ============================================================
# NAS 开机网络自检 v6.1 —— 2026-12-30
# 网络配置已固化在 /etc/network/interfaces：
#   bond0 = enp2s0 + enp4s0 (active-backup) -> vmbr2 = 192.168.1.12/24, gw 192.168.1.1
#   vmbr0 = 192.168.110.10/24（内网），vmbr1（iKuai LAN）
# 本脚本【绝不改写配置文件】，只做：
#   1) 把两个物理口拉 up，等最多 20 秒链路起来后再记录“哪个口在用”；2) 写记号日志；3) 兜底 ifup
# ============================================================
LOG=/var/log/nas-autonet.log
MARK=/var/lib/nas-net-port.log
exec >>"$LOG" 2>&1
echo "========== $(date '+%F %T') 网络自检 v6.1 开始 =========="
for n in enp2s0 enp4s0; do [ -e /sys/class/net/$n ] && ip link set dev $n up 2>/dev/null; done
# 等链路（最多 20 秒）——开机后 PHY 协商需要几秒
for i in $(seq 1 20); do
  c2=$(cat /sys/class/net/enp2s0/carrier 2>/dev/null); c4=$(cat /sys/class/net/enp4s0/carrier 2>/dev/null)
  [ "$c2" = "1" ] && break
  [ "$c4" = "1" ] && break
  sleep 1
done
# 兜底：若 bond0/vmbr2 没被系统自动拉起，用固化的 interfaces 再 ifup 一次（不改文件）
if [ -e /sys/class/net/bond0 ] && ! ip -4 addr show vmbr2 2>/dev/null | grep -q '192.168.1.12/'; then ifup bond0 vmbr2 2>/dev/null; sleep 2; fi
for n in enp2s0 enp4s0; do
  echo "  $n: carrier=$(cat /sys/class/net/$n/carrier 2>/dev/null) oper=$(cat /sys/class/net/$n/operstate 2>/dev/null) speed=$(cat /sys/class/net/$n/speed 2>/dev/null)M mac=$(cat /sys/class/net/$n/address 2>/dev/null)"
done
ACT=$(cat /sys/class/net/bond0/bonding/active_slave 2>/dev/null)
MODE=$(cat /sys/class/net/bond0/bonding/mode 2>/dev/null)
echo "  bond0: mode=$MODE active_slave=${ACT:-无} slaves=$(cat /sys/class/net/bond0/bonding/slaves 2>/dev/null)"
echo "$(date '+%F %T') boot active_port=${ACT:-none} enp2s0_carrier=$(cat /sys/class/net/enp2s0/carrier 2>/dev/null) enp4s0_carrier=$(cat /sys/class/net/enp4s0/carrier 2>/dev/null)" >> "$MARK"
ip -br a | sed 's/^/  /'
echo "  记号文件 $MARK : $(tail -1 $MARK)"
exit 0
