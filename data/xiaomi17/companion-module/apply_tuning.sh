#!/system/bin/sh
# Nihilys Xiaomi 17 满血 LZ4P + 后台留存 + ZRAM 利用率 核心调优引擎（支持 config.env 持久化参数）

MODDIR="${MODDIR:-${0%/*}}"
CFGDIR="/data/adb/nihilys_retention"
CFGFILE="$CFGDIR/config.env"
LOGFILE="$CFGDIR/status.log"
PROPFILE="$MODDIR/module.prop"
mkdir -p "$CFGDIR"

# 默认推荐参数（均衡满血方案：MGLRU 安全联动开启 + 16K/64K mTHP 批量快路径）
PRESET="balanced"
BATCH_ENABLED="Y"
MTHP_16K="always"
MTHP_32K="madvise"
MTHP_64K="always"
MTHP_2M="madvise"
ZRAM_READ_AHEAD_KB="0"
VM_PAGE_CLUSTER="0"
MGLRU_ENABLE="1"
MGLRU_MIN_TTL_MS="500"
VMA_RA_BOUNDARY="1"
VM_SWAPPINESS="160"
MEMCG_APP_SWAP="160"
MEMCG_FREEZE_SWAP="180"
MEMCG_CRIT_SWAP="130"
MEMCG_GAME_SWAP="100"
VM_VFS_CACHE_PRESSURE="60"
VM_WATERMARK_SCALE="50"
VM_WATERMARK_BOOST="0"
VM_DIRTY_WRITEBACK="1500"
VM_STAT_INTERVAL="10"
SDA_SCHEDULER="keep"

write_default_config() {
  cat > "$CFGFILE" <<'EOF'
PRESET=balanced
BATCH_ENABLED=Y
MTHP_16K=always
MTHP_32K=madvise
MTHP_64K=always
MTHP_2M=madvise
ZRAM_READ_AHEAD_KB=0
VM_PAGE_CLUSTER=0
MGLRU_ENABLE=1
MGLRU_MIN_TTL_MS=500
VMA_RA_BOUNDARY=1
VM_SWAPPINESS=160
MEMCG_APP_SWAP=160
MEMCG_FREEZE_SWAP=180
MEMCG_CRIT_SWAP=130
MEMCG_GAME_SWAP=100
VM_VFS_CACHE_PRESSURE=60
VM_WATERMARK_SCALE=50
VM_WATERMARK_BOOST=0
VM_DIRTY_WRITEBACK=1500
VM_STAT_INTERVAL=10
SDA_SCHEDULER=keep
EOF
}

if [ ! -f "$CFGFILE" ]; then
  write_default_config
fi

# 仅读取白名单 KEY=VALUE，防止配置文件注入
while IFS='=' read -r k v; do
  case "$k" in
    PRESET|BATCH_ENABLED|MTHP_16K|MTHP_32K|MTHP_64K|MTHP_2M|ZRAM_READ_AHEAD_KB|VM_PAGE_CLUSTER|MGLRU_ENABLE|MGLRU_MIN_TTL_MS|VMA_RA_BOUNDARY|VM_SWAPPINESS|MEMCG_APP_SWAP|MEMCG_FREEZE_SWAP|MEMCG_CRIT_SWAP|MEMCG_GAME_SWAP|VM_VFS_CACHE_PRESSURE|VM_WATERMARK_SCALE|VM_WATERMARK_BOOST|VM_DIRTY_WRITEBACK|VM_STAT_INTERVAL|SDA_SCHEDULER)
      v=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9_-')
      [ -n "$v" ] && eval "$k=\$v"
      ;;
  esac
done < "$CFGFILE"

# 参数安全夹紧校验
clamp() {
  local val="$1" min="$2" max="$3" def="$4"
  case "$val" in
    ''|*[!0-9]*) echo "$def"; return ;;
  esac
  if [ "$val" -lt "$min" ]; then echo "$min"
  elif [ "$val" -gt "$max" ]; then echo "$max"
  else echo "$val"
  fi
}

check_thp() {
  case "$1" in
    always|madvise|inherit|never) echo "$1" ;;
    *) echo "$2" ;;
  esac
}

case "$BATCH_ENABLED" in Y|N) ;; *) BATCH_ENABLED="Y" ;; esac
MTHP_16K=$(check_thp "$MTHP_16K" "always")
MTHP_32K=$(check_thp "$MTHP_32K" "madvise")
MTHP_64K=$(check_thp "$MTHP_64K" "always")
MTHP_2M=$(check_thp "$MTHP_2M" "madvise")
ZRAM_READ_AHEAD_KB=$(clamp "$ZRAM_READ_AHEAD_KB" 0 512 0)
VM_PAGE_CLUSTER=$(clamp "$VM_PAGE_CLUSTER" 0 4 0)
case "$MGLRU_ENABLE" in 0|1) ;; *) MGLRU_ENABLE="1" ;; esac
MGLRU_MIN_TTL_MS=$(clamp "$MGLRU_MIN_TTL_MS" 0 5000 500)
case "$VMA_RA_BOUNDARY" in 0|1) ;; *) VMA_RA_BOUNDARY="1" ;; esac
VM_SWAPPINESS=$(clamp "$VM_SWAPPINESS" 10 200 160)
MEMCG_APP_SWAP=$(clamp "$MEMCG_APP_SWAP" 10 200 160)
MEMCG_FREEZE_SWAP=$(clamp "$MEMCG_FREEZE_SWAP" 10 200 180)
MEMCG_CRIT_SWAP=$(clamp "$MEMCG_CRIT_SWAP" 10 200 130)
MEMCG_GAME_SWAP=$(clamp "$MEMCG_GAME_SWAP" 0 200 100)
VM_VFS_CACHE_PRESSURE=$(clamp "$VM_VFS_CACHE_PRESSURE" 10 200 60)
VM_WATERMARK_SCALE=$(clamp "$VM_WATERMARK_SCALE" 10 200 60)
VM_WATERMARK_BOOST=$(clamp "$VM_WATERMARK_BOOST" 0 15000 0)
VM_DIRTY_WRITEBACK=$(clamp "$VM_DIRTY_WRITEBACK" 100 6000 1500)
VM_STAT_INTERVAL=$(clamp "$VM_STAT_INTERVAL" 1 60 10)
case "$SDA_SCHEDULER" in keep|cpq|adios) ;; *) SDA_SCHEDULER="keep" ;; esac

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo boot)" "$*" >> "$LOGFILE"
}

write_node() {
  local val="$1" path="$2"
  if [ -w "$path" ] || [ -e "$path" ]; then
    printf '%s' "$val" > "$path" 2>/dev/null && return 0
  fi
  return 1
}

if [ -f "$LOGFILE" ] && [ "$(wc -l < "$LOGFILE" 2>/dev/null || echo 0)" -gt 200 ]; then
  tail -n 100 "$LOGFILE" > "$LOGFILE.tmp" && mv "$LOGFILE.tmp" "$LOGFILE"
fi

log "=== 应用配置 (preset=$PRESET) ==="

# 1. 满血 LZ4P 与 mTHP 批量引擎
write_node "$BATCH_ENABLED" /sys/module/lz4p_nova/parameters/batch_enabled
write_node "always" /sys/kernel/mm/transparent_hugepage/enabled
write_node "never" /sys/kernel/mm/transparent_hugepage/defrag
write_node "1" /sys/kernel/mm/transparent_hugepage/shrink_underused
write_node "$MTHP_16K" /sys/kernel/mm/transparent_hugepage/hugepages-16kB/enabled
write_node "$MTHP_32K" /sys/kernel/mm/transparent_hugepage/hugepages-32kB/enabled
write_node "$MTHP_64K" /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled
write_node "$MTHP_2M" /sys/kernel/mm/transparent_hugepage/hugepages-2048kB/enabled
write_node "$ZRAM_READ_AHEAD_KB" /sys/block/zram0/queue/read_ahead_kb
write_node "$VM_PAGE_CLUSTER" /proc/sys/vm/page-cluster

# 2. MGLRU 与小米 smart_cache 无竞态安全联动 + VMA 边界预读
# 原理：小米 zram.ko 的 vh_should_memcg_bypass 在 smart_cache/enable=1 时会拦截 lru_gen_shrink_node 导致 shrink_one=0 触发 OOM；
#   - 开启 MGLRU 时：先关闭并只读锁定 smart_cache/enable=0 (0444 防止 system_server 回写)，再开启 lru_gen=7 (0x0003)
#   - 关闭 MGLRU 时：先关闭 lru_gen=0 (0x0000)，再 100% 恢复 smart_cache/enable=1 与原厂权限 (0644 system:system)
SC_NODE="/sys/kernel/smart_cache/enable"
if [ "$MGLRU_ENABLE" = "1" ]; then
  if [ -e "$SC_NODE" ]; then
    chmod 0644 "$SC_NODE" 2>/dev/null || true
    write_node "0" "$SC_NODE"
    chmod 0444 "$SC_NODE" 2>/dev/null || true
  fi
  write_node "$MGLRU_MIN_TTL_MS" /sys/kernel/mm/lru_gen/min_ttl_ms
  write_node "7" /sys/kernel/mm/lru_gen/enabled
else
  write_node "0" /sys/kernel/mm/lru_gen/enabled
  write_node "$MGLRU_MIN_TTL_MS" /sys/kernel/mm/lru_gen/min_ttl_ms
  if [ -e "$SC_NODE" ]; then
    chmod 0644 "$SC_NODE" 2>/dev/null || true
    chown system:system "$SC_NODE" 2>/dev/null || true
    write_node "1" "$SC_NODE"
  fi
fi
write_node "$VMA_RA_BOUNDARY" /sys/kernel/mm/vma_readahead_boundary/enabled

# 3. 全局 VM 参数
write_node "$VM_SWAPPINESS" /proc/sys/vm/swappiness
write_node "$VM_VFS_CACHE_PRESSURE" /proc/sys/vm/vfs_cache_pressure
write_node "$VM_WATERMARK_SCALE" /proc/sys/vm/watermark_scale_factor
write_node "$VM_WATERMARK_BOOST" /proc/sys/vm/watermark_boost_factor
write_node "$VM_DIRTY_WRITEBACK" /proc/sys/vm/dirty_writeback_centisecs
write_node "$VM_STAT_INTERVAL" /proc/sys/vm/stat_interval

# 4. 分层调优 cgroup v1 /dev/memcg
write_node "$VM_SWAPPINESS" /dev/memcg/memory.swappiness
write_node "$MEMCG_APP_SWAP" /dev/memcg/apps/memory.swappiness
write_node "$MEMCG_APP_SWAP" /dev/memcg/mimd/memory.swappiness
write_node "$MEMCG_FREEZE_SWAP" /dev/memcg/freeze-app/memory.swappiness

for d in /dev/memcg/mimd/uid_*; do
  [ -f "$d/memory.swappiness" ] && write_node "$MEMCG_APP_SWAP" "$d/memory.swappiness"
done

for d in /dev/memcg/mimd/critical* /dev/memcg/protected-app /dev/memcg/protect_memcg_* /dev/memcg/system; do
  [ -f "$d/memory.swappiness" ] && write_node "$MEMCG_CRIT_SWAP" "$d/memory.swappiness"
done

for d in /dev/memcg/camera /dev/memcg/camera/* /dev/memcg/game; do
  [ -f "$d/memory.swappiness" ] && write_node "$MEMCG_GAME_SWAP" "$d/memory.swappiness"
done

# 5. 可选 sda 调度器调节（默认 keep 不改动原厂 cpq）
if [ "$SDA_SCHEDULER" != "keep" ] && [ -w /sys/block/sda/queue/scheduler ]; then
  if grep -qw "$SDA_SCHEDULER" /sys/block/sda/queue/scheduler 2>/dev/null; then
    write_node "$SDA_SCHEDULER" /sys/block/sda/queue/scheduler
  fi
fi

# 6. 回读汇总并刷新 module.prop 状态描述
ALG=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/block/zram0/comp_algorithm 2>/dev/null)
[ -z "$ALG" ] && ALG="unknown"
BATCH=$(cat /sys/module/lz4p_nova/parameters/batch_enabled 2>/dev/null || echo "N/A")
MGLRU=$(cat /sys/kernel/mm/lru_gen/enabled 2>/dev/null || echo "N/A")
TTL=$(cat /sys/kernel/mm/lru_gen/min_ttl_ms 2>/dev/null || echo "N/A")
VMAB=$(cat /sys/kernel/mm/vma_readahead_boundary/enabled 2>/dev/null || echo "N/A")
SWAP_G=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo "N/A")
SWAP_F=$(cat /dev/memcg/freeze-app/memory.swappiness 2>/dev/null || echo "N/A")
SWAP_M=$(cat /dev/memcg/mimd/memory.swappiness 2>/dev/null || echo "N/A")
VFS=$(cat /proc/sys/vm/vfs_cache_pressure 2>/dev/null || echo "N/A")
WSF=$(cat /proc/sys/vm/watermark_scale_factor 2>/dev/null || echo "N/A")
ZRA=$(cat /sys/block/zram0/queue/read_ahead_kb 2>/dev/null || echo "N/A")
THP64=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled 2>/dev/null)

ZSTAT=$(cat /sys/block/zram0/mm_stat 2>/dev/null)
DISK_B=$(cat /sys/block/zram0/disksize 2>/dev/null || echo 0)
eval "$(echo "$ZSTAT" | awk -v disk="$DISK_B" '{
  orig=$1+0; comp=$2+0;
  printf "ORIG_MB=%.0f COMP_MB=%.0f DISK_GB=%.0f RATIO=%.2f\n",
         orig/1048576, comp/1048576, disk/1073741824, (comp>0 ? orig/comp : 0);
}')"

SC_EN=$(cat /sys/kernel/smart_cache/enable 2>/dev/null | tr -d ' \r\n')
[ -z "$SC_EN" ] && SC_EN="N/A"
log "生效: alg=$ALG batch=$BATCH thp64=$THP64 mglru=$MGLRU sc=$SC_EN ttl=${TTL}ms vma_ra=$VMAB swap=${SWAP_G}/${SWAP_M}/${SWAP_F} vfs=$VFS wsf=$WSF zra=$ZRA zram=${ORIG_MB}MB->${COMP_MB}MB(${RATIO}x/${DISK_GB}G)"

if [ -f "$PROPFILE" ]; then
  if [ "$MGLRU" != "0x0000" ] && [ "$MGLRU" != "N/A" ]; then
    LRU_TAG="MGLRU=${MGLRU}(sc=${SC_EN})"
  else
    LRU_TAG="传统LRU(sc=${SC_EN})"
  fi
  DESC="[✅ 满血${ALG}(batch=${BATCH}|mTHP16/64=${THP64}) | ${LRU_TAG} | swap=${SWAP_G}/${SWAP_F} | ZRAM ${ORIG_MB}MB→${COMP_MB}MB(${RATIO}x/${DISK_GB}G)] WebUI 实时调参"
  awk -v d="$DESC" 'BEGIN{done=0} /^description=/{print "description=" d; done=1; next} {print} END{if(!done) print "description=" d}' "$PROPFILE" > "$PROPFILE.tmp" && mv "$PROPFILE.tmp" "$PROPFILE"
fi
