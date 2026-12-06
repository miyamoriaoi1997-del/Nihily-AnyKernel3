#!/system/bin/sh
# 开机后等待系统与 HyperOS mimd 完成初始化，两阶段幂等写入后立即退出（零后台常驻耗电）

MODDIR="${0%/*}"

while [ "$(getprop sys.boot_completed)" != "1" ]; do
  sleep 2
done

sleep 15
MODDIR="$MODDIR" sh "$MODDIR/apply_tuning.sh"

sleep 45
MODDIR="$MODDIR" sh "$MODDIR/apply_tuning.sh"
exit 0
