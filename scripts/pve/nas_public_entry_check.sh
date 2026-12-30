#!/bin/bash
# nas_public_entry_check.sh —— lrs NAS 公网入口与系统自检 v2.3 (2026-12-30 PVE9/核显直通/Sunshine 2026.914 最终版)
# 用法：NAS_DOMAIN=nas.example.com bash /root/nas_public_entry_check.sh
D="${NAS_DOMAIN:-nas.example.com}"   # 换成你自己的域名
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
PASS=0; FAIL=0
ck(){ if [ "$2" = "$3" ]; then printf '  [PASS] %-42s %s\n' "$1" "$2"; PASS=$((PASS+1)); else printf '  [FAIL] %-42s got=%s want=%s\n' "$1" "$2" "$3"; FAIL=$((FAIL+1)); fi; }
echo "===== $(date '+%F %T') 公网入口与系统自检 v2.3 ====="
echo "-- 1. 服务 --"
for s in nas-autonet nas-nat nas-wol dnsmasq cloudflared beszel beszel-agent pveproxy pvedaemon pvestatd zramswap; do ck "$s" "$(systemctl is-active $s)" "active"; done
ck "nas-backup.timer" "$(systemctl is-active nas-backup.timer)" "active"
ck "frpc 停用" "$(systemctl is-enabled frpc 2>/dev/null)" "disabled"
ck "frpc 备份" "$(test -f /etc/frp/frpc.ini.bak-retired-20261224 && echo yes)" "yes"
ck "cloudflared 自启" "$(systemctl is-enabled cloudflared)" "enabled"
ck "beszel 自启" "$(systemctl is-enabled beszel)" "enabled"
ck "beszel-agent 自启" "$(systemctl is-enabled beszel-agent)" "enabled"
ck "nas-backup 自启" "$(systemctl is-enabled nas-backup.timer)" "enabled"
echo "-- 2. 网络 --"
ck "vmbr2 IP" "$(ip -4 -o addr show vmbr2 | awk '{print $4}')" "192.168.1.12/24"
ck "vmbr0 IP" "$(ip -4 -o addr show vmbr0 | awk '{print $4}')" "192.168.110.10/24"
ck "默认路由" "$(ip route | awk '/default/{print $3" "$5}' | head -1)" "192.168.1.1 vmbr2"
ck "DNAT 条数" "$(iptables -t nat -S | grep -c DNAT)" "25"
ck "UEFI 第一启动" "$(efibootmgr -v 2>/dev/null | awk -F': ' '/BootOrder/{print $2}' | cut -d, -f1)" "0000"
ck "zram 交换" "$(swapon --show=NAME --noheadings | grep -c zram)" "1"
echo "-- 3. VM 直通/自启/内存 --"
# 最终架构（2026-12-30 PVE9 版）：核显归 101(Win10Pro，legacy-igd=1 + 第三方 ROM，vga=none) + 音频 passthrough；
# 118(fnOS) 不再直通核显（曾因占核显致 PVE 控制台黑屏，且 101/118 8G 内存下不能同开）；101 手动开；117(SA6400) 自启并直通两块 12T
ck "VM101 hostpci 行数(核显+音频)" "$(grep -c '^hostpci' /etc/pve/qemu-server/101.conf)" "2"
ck "VM101 核显 romfile" "$(grep '^hostpci0:' /etc/pve/qemu-server/101.conf | grep -c 'romfile=')" "1"
ck "VM101 hostpci0 legacy-igd" "$(grep -c '^hostpci0:.*legacy-igd=1' /etc/pve/qemu-server/101.conf)" "1"
ck "VM101 vga none" "$(grep -c '^vga: none' /etc/pve/qemu-server/101.conf)" "1"
ck "VM118 无 hostpci(核显归101)" "$(grep -c '^hostpci' /etc/pve/qemu-server/118.conf)" "0"
ck "VM117 数据盘条数(sata2/3)" "$(grep -c '^sata[23]:' /etc/pve/qemu-server/117.conf)" "2"
ck "VM101 onboot(手动)" "$(grep '^onboot:' /etc/pve/qemu-server/101.conf | awk '{print $2}')" "0"
ck "VM118 onboot" "$(grep '^onboot:' /etc/pve/qemu-server/118.conf | awk '{print $2}')" "1"
ck "VM117 onboot" "$(grep '^onboot:' /etc/pve/qemu-server/117.conf | awk '{print $2}')" "1"
ck "VM118 memory" "$(grep '^memory:' /etc/pve/qemu-server/118.conf | awk '{print $2}')" "3072"
ck "VM117 memory" "$(grep '^memory:' /etc/pve/qemu-server/117.conf | awk '{print $2}')" "3072"
ck "qm config 101" "$(qm config 101 >/dev/null 2>&1 && echo OK)" "OK"
ck "qm config 118" "$(qm config 118 >/dev/null 2>&1 && echo OK)" "OK"
ck "qm config 117" "$(qm config 117 >/dev/null 2>&1 && echo OK)" "OK"
ck "VM117 运行" "$(qm status 117 | awk '{print $2}')" "running"
ck "VM118 运行" "$(qm status 118 | awk '{print $2}')" "running"
echo "-- 4. 本地服务 --"
ck "PVE 8006" "$(curl -sk -o /dev/null -w '%{http_code}' https://127.0.0.1:8006/)" "200"
ck "Beszel 8090" "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8090/)" "200"
ck "Sun-Panel 3002" "$(curl -s -o /dev/null -w '%{http_code}' -H 'Accept: text/html' http://192.168.110.20:3002/)" "200"   # Sun-Panel V2 对非 HTML 请求的 / 回 404，必须带 Accept
ck "本机 SSH 22" "$(timeout 2 bash -c 'cat < /dev/null > /dev/tcp/127.0.0.1/22' && echo OK)" "OK"
echo "-- 5. 隧道上游目标 --"
for t in '127.0.0.1 8006' '127.0.0.1 22' '127.0.0.1 8090' '192.168.110.118 5666' '192.168.110.118 5667' '192.168.110.12 5001' '192.168.110.12 2049' '192.168.110.20 3002'; do
  set -- $t
  ck "上游 $1:$2" "$(for k in 1 2 3; do timeout 2 bash -c "cat < /dev/null > /dev/tcp/$1/$2" 2>/dev/null && echo OK && break; done)" "OK"
done
echo "-- 6. cloudflared 隧道 --"
ck "cloudflared 进程" "$(pgrep -c cloudflared)" "1"
ck "隧道 token 文件" "$(test -s /etc/cloudflared/token && echo OK)" "OK"
ck "Registered 连接记录" "$(journalctl -u cloudflared --no-pager 2>/dev/null | grep -c 'Registered tunnel connection' | awk '{print ($1>=1)?"OK":"NONE"}')" "OK"
echo "-- 7. 公网网页入口（PVE 侧实测） --"
for u in "https://$D/" "https://pve.$D/" "https://fnos.$D/" "https://fnos2.$D/" "https://dsm.$D/" "https://mon.$D/"; do
  ck "$u" "$(curl -sk -o /dev/null -w '%{http_code}' -A "$UA" -H 'Accept: text/html' --max-time 15 --retry 3 --retry-delay 1 --retry-all-errors "$u")" "200"
done
# sunshine 入口只有 VM101(Win10Pro) 手动开机时才在线，未开时跳过不算错
if [ "$(qm status 101 2>/dev/null | awk '{print $2}')" = "running" ]; then
  # Sunshine v2026.914 起根路径 307 跳 /welcome，用 -L 跟随到最终 200
  ck "https://sunshine.$D" "$(curl -skL -o /dev/null -w '%{http_code}' -A "$UA" -H 'Accept: text/html' --max-time 15 --retry 3 --retry-delay 1 --retry-all-errors https://sunshine.$D/)" "200"
else
  printf '  [SKIP] %-42s %s\n' "https://sunshine.$D" "VM101 未开机(手动模式)"
fi
echo "-- 8. 公网 DNS --"
for h in "" pve fnos fnos2 dsm mon sunshine ssh; do
  n=${h:+$h.}$D
  ck "$n 解析" "$(for k in 1 2 3; do dig +short @223.5.5.5 +time=3 +tries=1 $n A 2>/dev/null | head -1 | grep -qE '^[0-9]+\.' && echo OK && break; sleep 1; done)" "OK"
done
ck "旧 ikuai/spice 已清理(NXDOMAIN)" "$(for h in ikuai spice; do dig +short @223.5.5.5 +time=3 +tries=1 $h.$D A 2>/dev/null | grep -cE '^[0-9]+\.' ; done | tr -d '\n')" "00"
echo "-- 9. 备份自检 --"
ck "NFS 备份挂载" "$(mountpoint -q /mnt/dsm-backup && echo OK || echo NO)" "OK"
ck "restic 24h 内快照" "$(find /mnt/dsm-backup/nas-backup/restic/snapshots -type f -mmin -1440 2>/dev/null | grep -q . && echo FRESH || echo STALE)" "FRESH"
ck "fnOS 远程挂载" "$(sshpass -f /root/.fnos-pass ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 root@192.168.110.118 'mount | grep -c trim_nfs' 2>/dev/null)" "2"
echo "===== 结果：PASS=$PASS  FAIL=$FAIL ====="
[ "$FAIL" = "0" ] && echo "总判定：PASS（全部通过）" || echo "总判定：FAIL（存在异常，请复核）"
exit $FAIL
