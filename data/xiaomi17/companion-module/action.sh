#!/system/bin/sh
# 在 SukiSU-Nova 模块页点击「运行」：按当前 config.env 立即复核并打印仪表盘

MODDIR="${0%/*}"
MODDIR="$MODDIR" sh "$MODDIR/apply_tuning.sh"

read_bracket() { sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$1" 2>/dev/null; }

echo "=========================================="
echo "  Nihilys 满血 LZ4P & 后台留存 v2.2 状态"
echo "=========================================="
echo "  提示：可在模块页点击 WebUI 进行可视化实时调参"
echo ""
echo "[1. 满血 LZ4P 与批量压缩引擎]"
echo "  ZRAM 压缩算法   : $(read_bracket /sys/block/zram0/comp_algorithm)"
echo "  Nova 批量快路径 : batch_enabled=$(cat /sys/module/lz4p_nova/parameters/batch_enabled 2>/dev/null || echo N/A)"
echo "  mTHP 批量档位   : 16K=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-16kB/enabled) | 32K=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-32kB/enabled) | 64K=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled) | 2M=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-2048kB/enabled)"
S16=$(cat /sys/kernel/mm/transparent_hugepage/hugepages-16kB/stats/swpout 2>/dev/null || echo 0)
S32=$(cat /sys/kernel/mm/transparent_hugepage/hugepages-32kB/stats/swpout 2>/dev/null || echo 0)
S64=$(cat /sys/kernel/mm/transparent_hugepage/hugepages-64kB/stats/swpout 2>/dev/null || echo 0)
F16=$(cat /sys/kernel/mm/transparent_hugepage/hugepages-16kB/stats/swpout_fallback 2>/dev/null || echo 0)
F32=$(cat /sys/kernel/mm/transparent_hugepage/hugepages-32kB/stats/swpout_fallback 2>/dev/null || echo 0)
F64=$(cat /sys/kernel/mm/transparent_hugepage/hugepages-64kB/stats/swpout_fallback 2>/dev/null || echo 0)
BATCH_PAGES=$(awk -v a="$S16" -v b="$S32" -v c="$S64" 'BEGIN { printf "%.0f", a*4 + b*8 + c*16 }')
echo "  批量换出实绩    : 16K=${S16} | 32K=${S32} | 64K=${S64} (合计 ${BATCH_PAGES} 页整批入池, 回退=$((F16+F32+F64)))"
echo "  ZRAM 队列优化   : read_ahead_kb=$(cat /sys/block/zram0/queue/read_ahead_kb 2>/dev/null) | vm.page-cluster=$(cat /proc/sys/vm/page-cluster 2>/dev/null)"

echo ""
echo "[2. ZRAM 利用率与实时压缩效率]"
ZSTAT=$(cat /sys/block/zram0/mm_stat 2>/dev/null)
DISK_B=$(cat /sys/block/zram0/disksize 2>/dev/null || echo 0)
echo "$ZSTAT" | awk -v disk="$DISK_B" '{
  orig=$1; comp=$2; pool=$3; same=$6;
  ratio=(comp>0)?(orig/comp):0;
  eff=(pool>0)?(orig/pool):0;
  util=(disk>0)?(orig*100.0/disk):0;
  printf "  ZRAM 容量       : %.2f GiB (已压入 %.1f MB, 利用率 %.1f%%)\n", disk/1073741824, orig/1048576, util;
  printf "  物理内存占用    : %.1f MB (压缩后 %.1f MB, 真实压缩比 %.2fx / 池效率 %.2fx)\n", pool/1048576, comp/1048576, ratio, eff;
  printf "  同值零页去重    : %d 页\n", same;
}'

echo ""
echo "[3. MGLRU 与内存回收策略]"
echo "  MGLRU 状态      : enabled=$(cat /sys/kernel/mm/lru_gen/enabled 2>/dev/null) | min_ttl_ms=$(cat /sys/kernel/mm/lru_gen/min_ttl_ms 2>/dev/null) ms | smart_cache=$(cat /sys/kernel/smart_cache/enable 2>/dev/null | tr -d ' ') (mode=$(stat -c '%a' /sys/kernel/smart_cache/enable 2>/dev/null || echo N/A))"
echo "  VMA 边界预读    : enabled=$(cat /sys/kernel/mm/vma_readahead_boundary/enabled 2>/dev/null || echo N/A)"
echo "  全局 VM 参数    : swappiness=$(cat /proc/sys/vm/swappiness) | vfs_cache_pressure=$(cat /proc/sys/vm/vfs_cache_pressure) | watermark_scale=$(cat /proc/sys/vm/watermark_scale_factor)"
MC_M=$(cat /dev/memcg/mimd/memory.swappiness 2>/dev/null)
echo "  memcg 分层策略  : root=$(cat /dev/memcg/memory.swappiness 2>/dev/null) | mimd=${MC_M} | freeze=$(cat /dev/memcg/freeze-app/memory.swappiness 2>/dev/null) | critical0=$(cat /dev/memcg/mimd/critical0/memory.swappiness 2>/dev/null) | game=$(cat /dev/memcg/game/memory.swappiness 2>/dev/null)"
UID_TOTAL=$(find /dev/memcg/mimd -maxdepth 1 -name 'uid_*' -type d 2>/dev/null | wc -l)
UID_SYNC=$(grep -l "^${MC_M}$" /dev/memcg/mimd/uid_*/memory.swappiness 2>/dev/null | wc -l)
echo "  应用子组覆盖    : ${UID_SYNC}/${UID_TOTAL} 个 uid_* 应用组已同步 swappiness=${MC_M}"

echo ""
echo "[4. 当前内存健康度与 R7 内核特性体检]"
awk '/^(MemTotal|MemAvailable|AnonPages|Cached|SwapTotal|SwapFree):/ { k=$1; sub(/:$/, "", k); printf "  %-14s : %6.1f MB\n", k, $2/1024 }' /proc/meminfo
awk '/^(pswpin|pswpout|workingset_refault_anon|workingset_refault_file|oom_kill) / { printf "  %-24s : %s\n", $1, $2 }' /proc/vmstat
echo "  存储与网络      : sda=$(read_bracket /sys/block/sda/queue/scheduler)(sfi=$(cat /sys/block/sda/queue/sfi_tag_limit 2>/dev/null)) | tcp=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)/$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)"
echo "  安全与生态      : LSM=$(cat /sys/kernel/security/lsm 2>/dev/null) | NoMount=$(/data/adb/modules/nomount/bin/nm version 2>/dev/null || echo N/A) | KPM=$(/data/adb/ksu/bin/ksud kpm host 2>/dev/null || echo N/A)"
echo "=========================================="
