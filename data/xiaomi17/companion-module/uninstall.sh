#!/system/bin/sh
# 卸载清理：恢复原厂 smart_cache、zram0 disksize 权限与 lmkd 默认属性
echo 0 > /sys/kernel/mm/lru_gen/enabled 2>/dev/null || true
if [ -e /sys/kernel/smart_cache/enable ]; then
  chmod 0644 /sys/kernel/smart_cache/enable 2>/dev/null || true
  chown system:system /sys/kernel/smart_cache/enable 2>/dev/null || true
  echo 1 > /sys/kernel/smart_cache/enable 2>/dev/null || true
fi
if [ -e /sys/block/zram0/disksize ]; then
  chmod 0644 /sys/block/zram0/disksize 2>/dev/null || true
fi
if [ -f /data/unencrypted/.nihilys_memcomp.swap ]; then
  swapoff /data/unencrypted/.nihilys_memcomp.swap 2>/dev/null || true
  rm -f /data/unencrypted/.nihilys_memcomp.swap 2>/dev/null || true
fi
setprop persist.device_config.lmkd_native.swap_free_low_percentage "" 2>/dev/null || true
# system.prop 中的 persist.sys.umms.* 由 KernelSU resetprop 注入，卸载重启即自动还原；
# 同时清理可能残留的持久化属性，确保无痕恢复原厂。
for p in \
  persist.sys.umms.anon_over_file_prefer_pct \
  persist.sys.umms.launch_time_scale \
  persist.sys.umms.hot_launch_window_ms \
  persist.sys.umms.pressure_window_ms \
  persist.sys.umms.scheduled_window_ms \
  persist.sys.umms.selfcheck_interval_ms \
  persist.sys.umms.pressure_cooldown_ms \
  persist.sys.umms.launch_dequeue_cooldown_ms \
  persist.sys.umms.high_floor \
  persist.sys.umms.low_floor \
  persist.sys.umms.file_extreme_kb \
  persist.sys.umms.file_health_kb \
  persist.sys.umms.file_comfort_kb \
  persist.sys.umms.minadj.psi.l1 \
  persist.sys.umms.launch_good_max_deficit_kb \
  persist.sys.kill_heap_exception_app_enable; do
  resetprop -p --delete "$p" 2>/dev/null || true
done
rm -rf /data/adb/nihilys_retention
