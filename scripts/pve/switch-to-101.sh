#!/bin/bash
# switch-to-101.sh —— 切到 Win10Pro(101) 串流模式：先停 118(fnOS) 释放内存，再冷起 101（核显直通+Sunshine 自动恢复）
# 8G 内存下 117(SA6400,3G) 常开，118(3G) 与 101(5G) 不能同时跑，所以用本脚本二选一
set -u
echo "[1/3] 停止 VM118 (fnOS)..."
qm shutdown 118 --timeout 90 --forceStop 1 >/dev/null 2>&1
for i in $(seq 1 40); do [ "$(qm status 118 2>/dev/null | awk '{print $2}')" = "stopped" ] && break; sleep 3; done
echo "      118 = $(qm status 118 | awk '{print $2}')"
echo "[2/3] 启动 VM101 (Win10Pro, 核显直通 legacy-igd + 12-n100-q10.rom)..."
qm start 101 2>&1 | grep -E 'TASK|error|failed' || true
for i in $(seq 1 30); do [ "$(qm status 101 2>/dev/null | awk '{print $2}')" = "running" ] && break; sleep 2; done
echo "      101 = $(qm status 101 | awk '{print $2}')"
echo "[3/3] 等 100 秒让 Win10 自动登录 + 登录后 45s 自动重启 SunshineService..."
sleep 100
echo "      验证: curl -sk -o /dev/null -w '%{http_code}\n' https://192.168.110.101:47990/  (200=Sunshine 就绪)"
curl -sk -o /dev/null -w '      Sunshine Web(47990) = %{http_code}\n' --max-time 8 https://192.168.110.101:47990/
echo "完成。Moonlight 连 DESKTOP-BPE2813 (或 192.168.1.12) 即可。"
