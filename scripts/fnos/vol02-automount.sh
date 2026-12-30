#!/bin/bash
# vol02-automount.sh  — 自动修复 fnOS 远程挂载(SA6400 NFS)为空的问题
# 由 vol02-automount.timer 每 2 分钟调用；挂载正常时什么都不做
OK1=$(ls -A /vol02/1000-4-4f1b304e/download 2>/dev/null | head -n 1)
OK2=$(ls -A /vol02/1000-4-1ebb1b29 2>/dev/null | head -n 1)
if [ -z "$OK1" ] || [ -z "$OK2" ]; then
  logger -t vol02-automount "remote mount missing (m1=$([ -n "$OK1" ] && echo ok || echo EMPTY) m2=$([ -n "$OK2" ] && echo ok || echo EMPTY)) -> restart cloud_storage_dav.service"
  systemctl restart cloud_storage_dav.service
fi
