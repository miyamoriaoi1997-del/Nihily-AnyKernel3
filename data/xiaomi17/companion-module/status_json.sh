#!/system/bin/sh
# 为 WebUI 提供单次高速 JSON 快照（约 30ms 完成）

CFGFILE="/data/adb/nihilys_retention/config.env"

read_bracket() {
  sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$1" 2>/dev/null | tr -d '\r\n'
}
read_val() {
  cat "$1" 2>/dev/null | head -n 1 | tr -d '\r\n'
}
json_esc() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

ALG=$(read_bracket /sys/block/zram0/comp_algorithm)
BATCH=$(read_val /sys/module/lz4p_nova/parameters/batch_enabled)
THP16=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-16kB/enabled)
THP32=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-32kB/enabled)
THP64=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-64kB/enabled)
THP2M=$(read_bracket /sys/kernel/mm/transparent_hugepage/hugepages-2048kB/enabled)
S16=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-16kB/stats/swpout); [ -z "$S16" ] && S16=0
S32=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-32kB/stats/swpout); [ -z "$S32" ] && S32=0
S64=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-64kB/stats/swpout); [ -z "$S64" ] && S64=0
F16=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-16kB/stats/swpout_fallback); [ -z "$F16" ] && F16=0
F32=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-32kB/stats/swpout_fallback); [ -z "$F32" ] && F32=0
F64=$(read_val /sys/kernel/mm/transparent_hugepage/hugepages-64kB/stats/swpout_fallback); [ -z "$F64" ] && F64=0
ZRA=$(read_val /sys/block/zram0/queue/read_ahead_kb); [ -z "$ZRA" ] && ZRA=0
PC=$(read_val /proc/sys/vm/page-cluster); [ -z "$PC" ] && PC=0

MGLRU=$(read_val /sys/kernel/mm/lru_gen/enabled)
TTL=$(read_val /sys/kernel/mm/lru_gen/min_ttl_ms); [ -z "$TTL" ] && TTL=0
VMAB=$(read_val /sys/kernel/mm/vma_readahead_boundary/enabled); [ -z "$VMAB" ] && VMAB=0
SC_EN=$(read_val /sys/kernel/smart_cache/enable | tr -d ' '); [ -z "$SC_EN" ] && SC_EN=-1
SC_MODE=$(stat -c '%a' /sys/kernel/smart_cache/enable 2>/dev/null || echo "")
SC_LOCKED=$([ "$SC_MODE" = "444" ] && echo true || echo false)

SWAP_G=$(read_val /proc/sys/vm/swappiness); [ -z "$SWAP_G" ] && SWAP_G=100
VFS=$(read_val /proc/sys/vm/vfs_cache_pressure); [ -z "$VFS" ] && VFS=100
WSF=$(read_val /proc/sys/vm/watermark_scale_factor); [ -z "$WSF" ] && WSF=37
WBF=$(read_val /proc/sys/vm/watermark_boost_factor); [ -z "$WBF" ] && WBF=0
DWB=$(read_val /proc/sys/vm/dirty_writeback_centisecs); [ -z "$DWB" ] && DWB=1500
STI=$(read_val /proc/sys/vm/stat_interval); [ -z "$STI" ] && STI=10

MC_ROOT=$(read_val /dev/memcg/memory.swappiness); [ -z "$MC_ROOT" ] && MC_ROOT=100
MC_MIMD=$(read_val /dev/memcg/mimd/memory.swappiness); [ -z "$MC_MIMD" ] && MC_MIMD=100
MC_FRZ=$(read_val /dev/memcg/freeze-app/memory.swappiness); [ -z "$MC_FRZ" ] && MC_FRZ=60
MC_CRIT=$(read_val /dev/memcg/mimd/critical0/memory.swappiness); [ -z "$MC_CRIT" ] && MC_CRIT=100
MC_GAME=$(read_val /dev/memcg/game/memory.swappiness); [ -z "$MC_GAME" ] && MC_GAME=100
UID_TOTAL=$(find /dev/memcg/mimd -maxdepth 1 -name 'uid_*' -type d 2>/dev/null | wc -l | tr -d ' ')
UID_SYNC=$(grep -l "^${MC_MIMD}$" /dev/memcg/mimd/uid_*/memory.swappiness 2>/dev/null | wc -l | tr -d ' ')

SDA_SCH=$(read_bracket /sys/block/sda/queue/scheduler)
SDA_SFI=$(read_val /sys/block/sda/queue/sfi_tag_limit)
TCP_CC=$(read_val /proc/sys/net/ipv4/tcp_congestion_control)
QDISC=$(read_val /proc/sys/net/core/default_qdisc)
LSM=$(read_val /sys/kernel/security/lsm)
NM_VER=$(/data/adb/modules/nomount/bin/nm version 2>/dev/null | tr -d '\r\n')
[ -z "$NM_VER" ] && NM_VER="N/A"
KPM_HOST=$(/data/adb/ksu/bin/ksud kpm host 2>/dev/null | tr -d '\r\n')
[ -z "$KPM_HOST" ] && KPM_HOST="none"
KVER=$(cat /proc/version 2>/dev/null | awk '{print $3}')

Z_ORIG_MB=0; Z_COMP_MB=0; Z_POOL_MB=0; Z_DISK_GB=0; Z_RATIO=0; Z_POOL_EFF=0; Z_UTIL=0; Z_SAME=0
ZSTAT=$(cat /sys/block/zram0/mm_stat 2>/dev/null)
DISK_B=$(read_val /sys/block/zram0/disksize); [ -z "$DISK_B" ] && DISK_B=0
eval "$(echo "$ZSTAT" | awk -v disk="$DISK_B" 'NF>=6 {
  orig=$1+0; comp=$2+0; pool=$3+0; same=$6+0;
  printf "Z_ORIG_MB=%.1f Z_COMP_MB=%.1f Z_POOL_MB=%.1f Z_DISK_GB=%.2f Z_RATIO=%.2f Z_POOL_EFF=%.2f Z_UTIL=%.1f Z_SAME=%d\n",
         orig/1048576, comp/1048576, pool/1048576, disk/1073741824,
         (comp>0 ? orig/comp : 0), (pool>0 ? orig/pool : 0),
         (disk>0 ? orig*100.0/disk : 0), same;
}')"

M_TOT=0; M_AVAIL=0; M_ANON=0; M_CACHED=0
eval "$(awk '
  /^MemTotal:/     { mt=$2/1024 }
  /^MemAvailable:/ { ma=$2/1024 }
  /^AnonPages:/    { an=$2/1024 }
  /^Cached:/       { ca=$2/1024 }
  END { printf "M_TOT=%.1f M_AVAIL=%.1f M_ANON=%.1f M_CACHED=%.1f\n", mt, ma, an, ca }
' /proc/meminfo)"

eval "$(awk '
  $1=="pswpin" { pin=$2 }
  $1=="pswpout" { pout=$2 }
  $1=="workingset_refault_anon" { ra=$2 }
  $1=="workingset_refault_file" { rf=$2 }
  $1=="oom_kill" { oom=$2 }
  END { printf "V_PIN=%d V_POUT=%d V_RA=%d V_RF=%d V_OOM=%d\n", pin+0, pout+0, ra+0, rf+0, oom+0 }
' /proc/vmstat)"

# 读取已保存的 config.env
CFG_PRESET="balanced"
CFG_SDA="keep"
if [ -f "$CFGFILE" ]; then
  while IFS='=' read -r k v; do
    case "$k" in
      PRESET) CFG_PRESET=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9_-') ;;
      SDA_SCHEDULER) CFG_SDA=$(printf '%s' "$v" | tr -cd 'A-Za-z0-9_-') ;;
    esac
  done < "$CFGFILE"
fi

BATCH_PAGES=$(awk -v a="$S16" -v b="$S32" -v c="$S64" 'BEGIN { printf "%.0f", a*4 + b*8 + c*16 }')
BATCH_FB=$(( F16 + F32 + F64 ))

cat <<EOF
{
  "kernel": "$(json_esc "$KVER")",
  "preset": "$(json_esc "$CFG_PRESET")",
  "zram": {
    "alg": "$(json_esc "$ALG")",
    "batch_enabled": "$(json_esc "$BATCH")",
    "disk_gb": $Z_DISK_GB,
    "orig_mb": $Z_ORIG_MB,
    "comp_mb": $Z_COMP_MB,
    "pool_mb": $Z_POOL_MB,
    "ratio": $Z_RATIO,
    "pool_eff": $Z_POOL_EFF,
    "util_pct": $Z_UTIL,
    "same_pages": $Z_SAME,
    "read_ahead_kb": $ZRA,
    "page_cluster": $PC
  },
  "mthp": {
    "k16": "$(json_esc "$THP16")",
    "k32": "$(json_esc "$THP32")",
    "k64": "$(json_esc "$THP64")",
    "m2": "$(json_esc "$THP2M")",
    "swpout_16k": $S16,
    "swpout_32k": $S32,
    "swpout_64k": $S64,
    "batch_pages": $BATCH_PAGES,
    "fallback": $BATCH_FB
  },
  "mm": {
    "mglru": "$(json_esc "$MGLRU")",
    "mglru_on": $([ "$MGLRU" != "0x0000" ] && [ -n "$MGLRU" ] && echo true || echo false),
    "smart_cache": $SC_EN,
    "smart_cache_locked": $SC_LOCKED,
    "min_ttl_ms": $TTL,
    "vma_ra_boundary": $VMAB,
    "swappiness": $SWAP_G,
    "vfs_cache_pressure": $VFS,
    "watermark_scale": $WSF,
    "watermark_boost": $WBF,
    "dirty_writeback": $DWB,
    "stat_interval": $STI
  },
  "memcg": {
    "root": $MC_ROOT,
    "mimd": $MC_MIMD,
    "freeze": $MC_FRZ,
    "critical": $MC_CRIT,
    "game": $MC_GAME,
    "uid_sync": $UID_SYNC,
    "uid_total": $UID_TOTAL
  },
  "meminfo": {
    "total_mb": $M_TOT,
    "avail_mb": $M_AVAIL,
    "anon_mb": $M_ANON,
    "cached_mb": $M_CACHED,
    "pswpin": $V_PIN,
    "pswpout": $V_POUT,
    "refault_anon": $V_RA,
    "refault_file": $V_RF,
    "oom_kill": $V_OOM
  },
  "system": {
    "sda_sched": "$(json_esc "$SDA_SCH")",
    "sda_cfg": "$(json_esc "$CFG_SDA")",
    "sfi_tag_limit": "$(json_esc "$SDA_SFI")",
    "tcp_cc": "$(json_esc "$TCP_CC")",
    "qdisc": "$(json_esc "$QDISC")",
    "bbg": $(echo "$LSM" | grep -q baseband_guard && echo true || echo false),
    "nomount": "$(json_esc "$NM_VER")",
    "kpm_host": "$(json_esc "$KPM_HOST")"
  }
}
EOF
