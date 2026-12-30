#!/bin/bash
# nas-backup.sh —— 配置级加密备份（restic → SA6400 volume2 NFS）
# 备份对象：PVE 配置/脚本 + fnOS 数据库与关键配置；每天 03:30 由 nas-backup.timer 调用
set -uo pipefail
LOG=/var/log/nas-backup.log
exec >>"$LOG" 2>&1
echo "===== $(date '+%F %T') nas-backup start ====="

MNT=/mnt/dsm-backup
REPO=$MNT/nas-backup/restic
STAGE=/root/backup-staging
export RESTIC_PASSWORD_FILE=/root/.restic-pass
export RESTIC_REPOSITORY=$REPO
FN_SSH="sshpass -f /root/.fnos-pass ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 root@192.168.110.118"
FN_SCP="sshpass -f /root/.fnos-pass scp -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10"

fail() { echo "ERROR: $*"; echo "===== $(date '+%F %T') nas-backup FAILED ====="; exit 1; }

# 1) 确保 NFS 已挂载（117 SA6400 未就绪时会失败，直接报错等下次重试）
if ! mountpoint -q "$MNT"; then
  mount "$MNT" || fail "NFS $MNT 未挂载（SA6400 117 可能未就绪）"
fi
[ -d "$MNT/nas-backup" ] || mkdir -p "$MNT/nas-backup" || fail "无法在 NFS 上创建 nas-backup 目录"
mkdir -p "$REPO" || fail "无法创建 restic 仓库目录"

# 2) 暂存目录
rm -rf "$STAGE"; mkdir -p "$STAGE/fnos" "$STAGE/pve"

# 3) PVE 侧配置快照
tar -czf "$STAGE/pve/pve-etc.tgz" \
  /etc/pve /etc/network /etc/dnsmasq.d /etc/hosts /etc/hostname /etc/fstab \
  /etc/default/zramswap /etc/sysctl.d /etc/systemd/system/nas-* \
  /etc/systemd/system/beszel*.service /etc/systemd/system/cloudflared.service* /etc/systemd/system/multi-user.target.wants \
  /root/nas-nat.sh /root/nas-wol.sh /root/nas-net-fallback.sh /root/nas-backup.sh /root/nas_healthcheck.sh \
  /root/nas_public_entry_check.sh /root/setup_nas_network.sh 2>/dev/null
echo "pve-etc.tgz: $(ls -la "$STAGE/pve/pve-etc.tgz" | awk '{print $5}') bytes"
qm list > "$STAGE/pve/qm-list.txt" 2>&1
pct list > "$STAGE/pve/pct-list.txt" 2>&1
free -m > "$STAGE/pve/free.txt" 2>&1

# 4) fnOS 侧：数据库 + 配置
if $FN_SSH 'true' 2>/dev/null; then
  $FN_SSH 'su - postgres -c "pg_dump -Fc trim"' > "$STAGE/fnos/trim.dump" 2>/dev/null
  if [ ! -s "$STAGE/fnos/trim.dump" ]; then echo "WARN: trim.dump 为空"; rm -f "$STAGE/fnos/trim.dump"; fi
  $FN_SSH 'python3 - <<"PY"
import sqlite3
s=sqlite3.connect("/usr/local/apps/@appdata/trim.media/database/trimmedia.db")
d=sqlite3.connect("/tmp/trimmedia.db")
s.backup(d); d.close()
PY' 2>/dev/null
  $FN_SCP root@192.168.110.118:/tmp/trimmedia.db "$STAGE/fnos/trimmedia.db" >/dev/null 2>&1
  $FN_SSH 'rm -f /tmp/trimmedia.db; tar -czf /tmp/fnos-cfg.tgz /etc/samba/smb.conf /etc/hosts /etc/network/interfaces /etc/fstab /usr/trim/etc /usr/local/sbin/vol02-automount.sh /etc/systemd/system/vol02-automount.* /etc/systemd/system/beszel-agent.service 2>/dev/null; chmod 644 /tmp/fnos-cfg.tgz' 2>/dev/null
  $FN_SCP root@192.168.110.118:/tmp/fnos-cfg.tgz "$STAGE/fnos/fnos-cfg.tgz" >/dev/null 2>&1
  $FN_SSH 'rm -f /tmp/fnos-cfg.tgz' >/dev/null 2>&1
  echo "fnOS: trim.dump=$(stat -c%s "$STAGE/fnos/trim.dump" 2>/dev/null || echo 0) trimmedia=$(stat -c%s "$STAGE/fnos/trimmedia.db" 2>/dev/null || echo 0) cfg=$(stat -c%s "$STAGE/fnos/fnos-cfg.tgz" 2>/dev/null || echo 0)"
else
  echo "WARN: 无法 SSH 到 fnOS(192.168.110.118)，本次跳过 fnOS 数据"
fi

# 5) restic 仓库初始化 + 备份
if [ ! -f "$REPO/config" ]; then
  restic init || fail "restic init 失败"
fi
restic backup --tag nas-config "$STAGE" /etc/pve /etc/network /etc/dnsmasq.d \
  /etc/systemd/system/nas-*.service /etc/systemd/system/nas-*.timer \
  /etc/systemd/system/beszel.service /etc/systemd/system/beszel-agent.service \
  /etc/systemd/system/cloudflared.service /etc/systemd/system/cloudflared.service.d \
  /root/nas-*.sh /root/setup_nas_network.sh /root/nas_healthcheck.sh \
  /root/nas_public_entry_check.sh 2>&1 | tail -4 || fail "restic backup 失败"

# 6) 保留策略：日 7 周 4，自动去重清理
restic forget --keep-daily 7 --keep-weekly 4 --prune 2>&1 | tail -4

echo "snapshots:"
restic snapshots 2>&1 | tail -6
echo "===== $(date '+%F %T') nas-backup OK ====="
