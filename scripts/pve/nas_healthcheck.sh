#!/bin/bash
# NAS 一键健康检查 v2.1 (2026-12-30 PVE9/核显直通最终版) —— 在 PVE 上以 root 运行： bash /root/nas_healthcheck.sh
# 只读检查，不改任何配置；输出每项 PASS/WARN/FAIL
G='\033[32m'; Y='\033[33m'; R='\033[31m'; N='\033[0m'
ok(){ echo -e "${G}[PASS]${N} $1"; }
wn(){ echo -e "${Y}[WARN]${N} $1"; }
fl(){ echo -e "${R}[FAIL]${N} $1"; }
echo "==== NAS 健康检查 v2.1 $(date '+%F %T') ===="

# PVE 9 / 内核 / QEMU 版本 + 101 核显直通配置（2026-12-30 升级后）
pv=$(dpkg-query -W -f='${Version}' pve-manager 2>/dev/null)
case "$pv" in 9.*) ok "pve-manager $pv（PVE 9.x）";; *) wn "pve-manager=${pv:-未知}（预期 9.x）";; esac
kv=$(uname -r)
case "$kv" in 7.*|6.8*) ok "运行内核 $kv";; *) wn "运行内核 $kv（预期 7.0/6.8）";; esac
qv=$(dpkg-query -W -f='${Version}' pve-qemu-kvm 2>/dev/null)
case "$qv" in 11.*) ok "pve-qemu-kvm $qv（QEMU 11）";; *) wn "pve-qemu-kvm=${qv:-未知}（预期 11.x）";; esac
grep -q '^hostpci0:.*legacy-igd=1' /etc/pve/qemu-server/101.conf 2>/dev/null && grep -q '^vga: none' /etc/pve/qemu-server/101.conf && ok "VM101 核显直通配置(legacy-igd + vga none) 在位" || wn "VM101 核显直通配置缺失（见 second-env §五）"
grep -q '^hostpci' /etc/pve/qemu-server/118.conf 2>/dev/null && wn "VM118 仍有 hostpci（核显应只归 101）" || ok "VM118 无 hostpci（核显不占）"

ip -4 addr show 2>/dev/null | grep -q '192\.168\.1\.12/' && ok "管理 IP 192.168.1.12 已配置" || fl "管理 IP 192.168.1.12 未配置（跑 bash /root/setup_nas_network.sh）"
ip route 2>/dev/null | grep -q '^default' && ok "默认路由: $(ip route | awk '/^default/{print $0; exit}')" || fl "缺少默认路由"
ping -c 2 -W 2 192.168.1.1 >/dev/null 2>&1 && ok "网关 192.168.1.1 可达" || fl "网关 192.168.1.1 不通"
ping -c 2 -W 2 223.5.5.5 >/dev/null 2>&1 && ok "外网 223.5.5.5 可达" || fl "外网不通（检查有线与 DNS）"
[ "$(sysctl -n net.ipv4.ip_forward 2>/dev/null)" = "1" ] && ok "ip_forward=1" || fl "ip_forward 未开启"

n=$(iptables -t nat -S 2>/dev/null | grep -cE 'DNAT|MASQUERADE')
[ "$n" -ge 25 ] && ok "NAT/DNAT 规则数=$n (>=25)" || wn "NAT 规则只有 $n 条（预期 >=25；跑 bash /root/nas-nat.sh）"
iptables -t nat -S 2>/dev/null | grep -q 'POSTROUTING.*MASQUERADE' && ok "MASQUERADE 存在" || fl "缺 MASQUERADE"

for s in nas-autonet nas-wol dnsmasq nas-nat cloudflared beszel beszel-agent; do
  en=$(systemctl is-enabled $s.service 2>/dev/null); ac=$(systemctl is-active $s.service 2>/dev/null)
  [ "$en" = "enabled" ] && [ "$ac" = "active" ] && ok "服务 $s: enabled/active" || fl "服务 $s: enabled=$en active=$ac"
done
# 旧 frpc 已停用（改用自有域名 Cloudflare 隧道），停用才是正确状态
en=$(systemctl is-enabled frpc.service 2>/dev/null); ac=$(systemctl is-active frpc.service 2>/dev/null)
[ "$en" = "disabled" ] && [ "$ac" = "inactive" ] && ok "旧 frpc 已停用（新方案用 cloudflared 隧道）" || wn "旧 frpc 状态: enabled=$en active=$ac"
n=$(journalctl -u cloudflared --no-pager 2>/dev/null | grep -c 'Registered tunnel connection')
[ "$n" -ge 1 ] && ok "cloudflared 隧道已注册边缘连接 ($n 条日志)" || fl "cloudflared 无注册连接记录"

ip -4 addr show vmbr0 2>/dev/null | grep -q '192\.168\.110\.10/' && ok "vmbr0 192.168.110.10 正常" || fl "vmbr0 异常"
b=$(bridge link 2>/dev/null | grep -cE 'veth110i0|tap117i0|tap118i0')
[ "$b" -ge 3 ] && ok "网桥成员: veth110i0/tap117i0/tap118i0 全在 ($b)" || wn "网桥成员只有 $b/3（跑 bash /root/nas-nat.sh 可自动挂回 veth）"

for v in 117 118; do
  st=$(qm status $v 2>/dev/null | awk '{print $2}')
  [ "$st" = "running" ] && ok "VM$v 运行中" || fl "VM$v 状态=$st（qm start $v）"
done
st=$(qm status 101 2>/dev/null | awk '{print $2}')
[ "$st" = "running" ] && ok "VM101 运行中（手动模式）" || wn "VM101 状态=$st（手动模式，按需 qm start 101）"
st=$(pct status 110 2>/dev/null | awk '{print $2}')
[ "$st" = "running" ] && ok "LXC110 运行中" || wn "LXC110 状态=$st（pct start 110）"

pct exec 110 -- bash -c 'timeout 4 bash -c "echo > /dev/tcp/223.5.5.5/443"' >/dev/null 2>&1 && ok "LXC110 内可上外网" || fl "LXC110 无外网（检查 veth/网关 .10）"
dn=$(pct exec 110 -- bash -c 'docker ps --format "{{.Names}}" 2>/dev/null' 2>/dev/null | grep -cE '^(lucky|sun-panel|portainer)$')
[ "$dn" = "3" ] && ok "LXC110 Docker: lucky/sun-panel/portainer 在线 (3/3)" || wn "LXC110 Docker 仅 $dn/3 在线（pct exec 110 -- docker ps -a）"

timeout 3 bash -c "echo > /dev/tcp/192.168.110.118/5666" 2>/dev/null && ok "fnOS 5666 可达" || fl "fnOS 5666 不可达"
timeout 3 bash -c "echo > /dev/tcp/192.168.110.12/5001" 2>/dev/null && ok "SA6400 DSM 5001 可达" || fl "SA6400 DSM 5001 不可达"
timeout 3 bash -c "echo > /dev/tcp/192.168.110.12/2049" 2>/dev/null && ok "SA6400 NFS 2049 可达" || fl "SA6400 NFS 2049 不可达"
m=$(sshpass -f /root/.fnos-pass ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 root@192.168.110.118 'mount | grep -c trim_nfs' 2>/dev/null)
[ "$m" = "2" ] && ok "fnOS 远程挂载 /vol02 正常 (2 个)" || fl "fnOS 远程挂载异常 (got=$m)"
curl -s -m 6 http://127.0.0.1:8090/ -o /dev/null -w '' 2>/dev/null && ok "Beszel 监控面板 8090 在线" || fl "Beszel 8090 不可达"

# SMART 磁盘健康
for d in /dev/sda /dev/sdb /dev/nvme0n1; do
  if [ -b "$d" ]; then
    h=$(smartctl -H "$d" 2>/dev/null | grep -i -E 'result|overall-health' | head -1 | awk -F: '{print $2}' | xargs)
    t=$(smartctl -A "$d" 2>/dev/null | awk '/Temperature:/{print $2"°C"; exit} /Temperature_Celsius/{print $10"°C"; exit}')
    echo "$h" | grep -qi -E 'PASSED|OK' && ok "SMART $(basename $d): $h ${t}" || fl "SMART $(basename $d): ${h:-未知} ${t}"
  fi
done

# 备份
if mountpoint -q /mnt/dsm-backup; then
  ok "备份 NFS 已挂载 (/mnt/dsm-backup)"
  if find /mnt/dsm-backup/nas-backup/restic/snapshots -type f -mmin -1560 2>/dev/null | grep -q .; then
    ok "restic 最近 26h 内有快照: $(ls -t /mnt/dsm-backup/nas-backup/restic/snapshots | head -1 | cut -c1-8)"
  else
    wn "restic 超过 26h 无新快照（systemctl start nas-backup.service 手动跑一次）"
  fi
else
  wn "备份 NFS 未挂载（SA6400 117 未就绪？mount /mnt/dsm-backup）"
fi

# 内存/交换
t=$(free -m | awk '/^Mem:/{print $2}'); a=$(free -m | awk '/^Mem:/{print $7}')
s=$(free -m | awk '/^Swap:/{print $3}')
z=$(swapon --show=NAME --noheadings 2>/dev/null | grep -c zram)
[ "$a" -gt $((t*12/100)) ] && ok "内存可用 ${a}/${t} MB（>=12%）" || wn "内存吃紧：可用 ${a}/${t} MB"
[ "$z" -ge 1 ] && ok "zram 交换已启用（压缩交换，磁盘 swap 已用 ${s}MB）" || wn "zram 未启用"
u=$(df --output=pcent / 2>/dev/null | tail -1 | tr -d ' %')
[ -n "$u" ] && [ "$u" -lt 90 ] && ok "根分区已用 ${u}%" || fl "根分区快满 (${u}%)"

echo "---- 租约 ----"; cat /var/lib/misc/dnsmasq.leases 2>/dev/null || echo "(无)"
echo "==== 检查结束 ===="
