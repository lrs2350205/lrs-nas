#!/bin/bash
# switch-to-118.sh —— 切回 fnOS(118) 常驻模式：停掉 Win10Pro(101) 后起 118
set -u
echo "[1/2] 停止 VM101 (Win10Pro)..."
qm shutdown 101 --timeout 90 --forceStop 1 >/dev/null 2>&1
for i in $(seq 1 30); do [ "$(qm status 101 2>/dev/null | awk '{print $2}')" = "stopped" ] && break; sleep 3; done
echo "      101 = $(qm status 101 | awk '{print $2}')"
echo "[2/2] 启动 VM118 (fnOS)..."
qm start 118 2>&1 | grep -E 'TASK|error|failed' || true
for i in $(seq 1 30); do [ "$(qm status 118 2>/dev/null | awk '{print $2}')" = "running" ] && break; sleep 2; done
echo "      118 = $(qm status 118 | awk '{print $2}')  free=$(free -m | awk '/Mem:/{print $7}')MB"
echo "完成。fnOS Web: https://<PVE_IP>:5667 或 http://192.168.110.118:5666（首次开机 NFS 挂载需 1~2 分钟）"
