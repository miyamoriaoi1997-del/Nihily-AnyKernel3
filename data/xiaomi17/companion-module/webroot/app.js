(() => {
  let cbSeq = 0;
  let dirty = false;
  let currentPreset = "retention";
  let autoRefresh = true;

  const MOD_PRIMARY = "/data/adb/modules/nihilys_lz4p_retention";
  const MOD_UPDATE = "/data/adb/modules_update/nihilys_lz4p_retention";
  const CFG_DIR = "/data/adb/nihilys_retention";
  const CFG_FILE = `${CFG_DIR}/config.env`;
  const LOG_FILE = `${CFG_DIR}/status.log`;

  const MODE_META = {
    4: {
      name: "动态融合引擎 · 全自动无级变速",
      tip: "前台高优/渲染线程永远锁死微秒级 LZ4P，后台随可用内存平滑切入无锁 ZSTD-L1"
    },
    2: {
      name: "动态融合引擎 · 双模平衡",
      tip: "常规易压页直接 LZ4P 放行，顽固大页自动升级单遍 ZSTD-L1"
    },
    3: {
      name: "动态融合引擎 · 极限压榨",
      tip: "后台全量走单遍 ZSTD-L1 与强指针预变换，前台高优仍保底极速 LZ4P"
    },
    1: {
      name: "动态融合引擎 · 纯极速省电",
      tip: "仅使用 ARM64 NEON 结构预变换 + LZ4P，零 ZSTD 算力开销，极速解压"
    },
    0: {
      name: "经典基准 · 极速 LZ4P-R10",
      tip: "纯改良 11-bit 哈希 LZ4P 单算法模式，便于对照测试"
    }
  };

  const PRESETS = {
    retention: {
      R10_CODEC_MODE: 4, R10_ZSTD_MAX_CONC: 4, MEMCOMP_BATCH: "Y",
      MGLRU_ENABLE: 1, MGLRU_MIN_TTL_MS: 100,
      VM_SWAPPINESS: 200, MEMCG_APP_SWAP: 200, MEMCG_FREEZE_SWAP: 200,
      MEMCG_CRIT_SWAP: 160, MEMCG_GAME_SWAP: 120,
      VM_VFS_CACHE_PRESSURE: 80, VM_WATERMARK_SCALE: 35
    },
    balanced: {
      R10_CODEC_MODE: 4, R10_ZSTD_MAX_CONC: 3, MEMCOMP_BATCH: "Y",
      MGLRU_ENABLE: 1, MGLRU_MIN_TTL_MS: 300,
      VM_SWAPPINESS: 150, MEMCG_APP_SWAP: 150, MEMCG_FREEZE_SWAP: 180,
      MEMCG_CRIT_SWAP: 120, MEMCG_GAME_SWAP: 90,
      VM_VFS_CACHE_PRESSURE: 70, VM_WATERMARK_SCALE: 45
    },
    gaming: {
      R10_CODEC_MODE: 4, R10_ZSTD_MAX_CONC: 3, MEMCOMP_BATCH: "Y",
      MGLRU_ENABLE: 1, MGLRU_MIN_TTL_MS: 500,
      VM_SWAPPINESS: 120, MEMCG_APP_SWAP: 120, MEMCG_FREEZE_SWAP: 160,
      MEMCG_CRIT_SWAP: 100, MEMCG_GAME_SWAP: 60,
      VM_VFS_CACHE_PRESSURE: 70, VM_WATERMARK_SCALE: 45
    }
  };

  const $ = (id) => document.getElementById(id);

  function exec(cmd) {
    return new Promise((resolve) => {
      const cb = `_nihilys_cb_${Date.now()}_${cbSeq++}`;
      const done = () => { try { delete window[cb]; } catch {} };
      window[cb] = (errno, stdout, stderr) => {
        done();
        resolve({ errno, stdout: stdout || "", stderr: stderr || "" });
      };
      try {
        if (typeof ksu !== "undefined" && ksu.exec) {
          ksu.exec(cmd, "{}", cb);
        } else {
          done();
          resolve({ errno: 1, stdout: "", stderr: "请在 SukiSU-Nova / KernelSU WebUI 中打开" });
        }
      } catch (e) {
        done();
        resolve({ errno: 1, stdout: "", stderr: String(e) });
      }
    });
  }

  function toast(msg) {
    if (typeof ksu !== "undefined" && ksu.toast) {
      try { ksu.toast(msg); } catch {}
    }
  }

  function fmtCount(n) {
    n = Number(n || 0);
    if (n >= 1e6) return `${(n / 1e6).toFixed(2)}M`;
    if (n >= 1e4) return `${(n / 1e4).toFixed(1)}万`;
    return String(n);
  }

  function setDirty(flag, msg) {
    dirty = flag;
    const el = $("dock-status");
    el.className = flag ? "dock-text dirty" : "dock-text";
    el.textContent = msg || (flag ? "参数已修改，点击右侧保存生效" : "所有参数已与内核同步");
  }

  function highlightPreset(name) {
    currentPreset = name;
    document.querySelectorAll(".preset-btn").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.preset === name);
    });
  }

  function syncUfsVisibility() {
    const show = $("cfg-mc-ufs").checked;
    $("row-mc-ufs-size").classList.toggle("hidden", !show);
  }

  function syncLabels() {
    const conc = Number($("cfg-conc").value);
    $("val-conc").textContent = conc === 0 ? "不限" : `${conc} 路`;
    $("val-swap").textContent = $("cfg-swap").value;
    $("val-wsf").textContent = $("cfg-wsf").value;
    $("val-mc-app").textContent = $("cfg-mc-app").value;
    $("val-mc-frz").textContent = $("cfg-mc-frz").value;
    $("val-mc-crit").textContent = $("cfg-mc-crit").value;
    $("val-mc-game").textContent = $("cfg-mc-game").value;
    $("val-ttl").textContent = `${$("cfg-ttl").value} ms`;
    $("val-vfs").textContent = $("cfg-vfs").value;
    const meta = MODE_META[Number($("cfg-r10-mode").value)] || MODE_META[4];
    $("mode-tip").textContent = meta.tip;
    syncUfsVisibility();
  }

  function fillFormFromPreset(p, name) {
    $("cfg-r10-mode").value = String(p.R10_CODEC_MODE);
    $("cfg-conc").value = String(p.R10_ZSTD_MAX_CONC);
    $("cfg-mc-batch").checked = p.MEMCOMP_BATCH === "Y";
    $("cfg-mglru").checked = Number(p.MGLRU_ENABLE) === 1;
    $("cfg-ttl").value = String(p.MGLRU_MIN_TTL_MS);
    $("cfg-swap").value = String(p.VM_SWAPPINESS);
    $("cfg-mc-app").value = String(p.MEMCG_APP_SWAP);
    $("cfg-mc-frz").value = String(p.MEMCG_FREEZE_SWAP);
    $("cfg-mc-crit").value = String(p.MEMCG_CRIT_SWAP);
    $("cfg-mc-game").value = String(p.MEMCG_GAME_SWAP);
    $("cfg-vfs").value = String(p.VM_VFS_CACHE_PRESSURE);
    $("cfg-wsf").value = String(p.VM_WATERMARK_SCALE);
    syncLabels();
    highlightPreset(name);
  }

  function renderTelemetry(d, updateControls) {
    const mc = d.memcomp || { present: false };
    $("kernel-ver").textContent = `内核 ${d.kernel || "--"}`;

    // 动态识别版本徽章
    const badge = mc.r10_has_conc ? "R10.2" : (mc.r10_present ? "R10" : (mc.present ? "R9·MC" : "R8"));
    $("brand-badge").textContent = badge;
    $("row-r10-mode").style.display = mc.r10_present ? "" : "none";
    $("row-zstd-conc").style.display = mc.r10_has_conc ? "" : "none";
    $("row-mc-batch").style.display = mc.present ? "" : "none";
    $("row-mc-ufs").style.display = mc.present ? "" : "none";
    $("mix-wrap").style.display = mc.r10_present ? "" : "none";

    // 首页主标题：展示动态融合算法而非仅 lz4p
    if (mc.r10_present) {
      const mMeta = MODE_META[mc.r10_mode ?? 4] || MODE_META[4];
      $("hero-engine-name").textContent = mMeta.name;
      const tierNames = ["轻载极速", "中载双模", "高压极限"];
      const tIdx = Math.min(2, Math.max(0, Number(mc.r10_tier || 0)));
      const pill = $("hero-tier-pill");
      pill.textContent = `${tierNames[tIdx]} · 可用 ${mc.r10_avail_pct}%`;
      pill.className = `tier-pill t${tIdx}`;

      const lzP = (mc.r10_lz_raw || 0) + (mc.r10_lz_xf || 0);
      const zsP = (mc.r10_z_raw || 0) + (mc.r10_z_xf || 0);
      const xfP = (mc.r10_lz_xf || 0) + (mc.r10_z_xf || 0);
      const tot = lzP + zsP;
      const lzPct = tot > 0 ? (lzP * 100.0 / tot) : 100.0;
      const zsPct = tot > 0 ? (zsP * 100.0 / tot) : 0.0;
      const xfPct = tot > 0 ? (xfP * 100.0 / tot) : 0.0;

      $("pct-lz").textContent = `${lzPct.toFixed(1)}%`;
      $("pct-zs").textContent = `${zsPct.toFixed(1)}%`;
      $("pct-xf").textContent = `${xfPct.toFixed(1)}%`;
      $("seg-lz").style.width = `${lzPct.toFixed(1)}%`;
      $("seg-zs").style.width = `${zsPct.toFixed(1)}%`;

      const encLz = ((mc.r10_enc_lz_ns || 0) / 1000.0).toFixed(1);
      const decLz = ((mc.r10_dec_lz_ns || 0) / 1000.0).toFixed(1);
      const encZ = ((mc.r10_enc_z_ns || 0) / 1000.0).toFixed(1);
      const decZ = ((mc.r10_dec_z_ns || 0) / 1000.0).toFixed(1);
      $("stat-speed").textContent = `LZ4P ${encLz} / ${decLz} µs`;
      $("stat-speed-sub").textContent = `ZSTD ${encZ} / ${decZ} µs`;

      const concTxt = mc.r10_has_conc
        ? (Number(mc.r10_zstd_conc) === 0 ? "并发不限" : `${mc.r10_zstd_conc} 路护栏`)
        : "32 路无锁并行";
      $("stat-guard").textContent = concTxt;
      if (mc.r10_has_conc) {
        const fgTxt = mc.r10_fg_rescued ? ` · 前台 ${fmtCount(mc.r10_fg_rescued)}` : "";
        const thTxt = Number(mc.r10_zstd_conc) > 0 ? ` · 限流 ${fmtCount(mc.r10_zstd_throt)}` : "";
        $("stat-guard-sub").textContent = `救回 ${fmtCount(mc.r10_rescued)} 页${fgTxt}${thTxt}`;
      } else {
        $("stat-guard-sub").textContent = `救回 ${fmtCount(mc.r10_rescued)} 页 · 并行 ${fmtCount(mc.r10_par_bypass)} 批`;
      }
    } else if (mc.present) {
      $("hero-engine-name").textContent = `MEMCOMP 内存压缩引擎 (${mc.compressor || "lz4p"})`;
      $("hero-tier-pill").textContent = "标准模式";
    } else {
      $("hero-engine-name").textContent = `ZRAM 压缩引擎 (${d.zram.alg || "lz4p"})`;
      $("hero-tier-pill").textContent = "ZRAM";
    }

    if (mc.present) {
      $("zram-orig").textContent = mc.orig_mb.toFixed(1);
      $("hero-unit").textContent = `MB 逻辑 (已压至 ${mc.comp_mb.toFixed(1)} MB)`;
      $("zram-ratio").textContent = `${mc.ratio.toFixed(2)}x`;
      $("hero-sub").textContent = `物理池 ${mc.pool_mb.toFixed(1)} MB · 池实效 ${mc.pool_eff.toFixed(2)}x · 可用 ${(d.meminfo.avail_mb / 1024).toFixed(2)} GB`;
      $("ufs-swap-desc").textContent = mc.ufs_swap_active
        ? `已挂载 ${mc.ufs_swap_total_mb} MB · 已落盘 ${mc.ufs_swap_used_mb.toFixed(1)} MB · 回写块 ${mc.wb_payloads}`
        : "默认关闭（纯内存零闪存损耗）；开启后可将极冷压缩块打包落盘扩展容量";
    } else {
      $("zram-orig").textContent = d.zram.orig_mb.toFixed(1);
      $("hero-unit").textContent = `MB / ${d.zram.disk_gb.toFixed(0)} GiB`;
      $("zram-ratio").textContent = `${d.zram.ratio.toFixed(2)}x`;
      $("hero-sub").textContent = `物理池 ${d.zram.pool_mb.toFixed(1)} MB · 利用率 ${d.zram.util_pct.toFixed(1)}%`;
    }

    $("mem-avail").textContent = `${(d.meminfo.avail_mb / 1024).toFixed(2)} GB`;
    $("mem-detail").textContent = `活跃匿名 ${(d.meminfo.anon_mb / 1024).toFixed(2)} GB · OOM ${d.meminfo.oom_kill}`;
    $("mglru-state").textContent = d.mm.mglru_on ? `MGLRU ${d.mm.mglru}` : "传统 LRU";
    $("batch-detail").textContent = mc.present
      ? `批处理 ${fmtCount(mc.committed_pages)} 页 · 应用组 ${d.memcg.uid_sync}/${d.memcg.uid_total}`
      : `mTHP ${fmtCount(d.mthp.batch_pages)} 页 · 应用组 ${d.memcg.uid_sync}/${d.memcg.uid_total}`;

    const setChip = (id, text, cls) => {
      const el = $(id);
      if (!el) return;
      el.textContent = text;
      el.className = `chip ${cls}`;
    };
    setChip("chip-engine", mc.r10_present ? `${badge} 动态融合` : "MEMCOMP", "ok");
    if (mc.r10_has_conc) {
      setChip("chip-guard", Number(mc.r10_zstd_conc) === 0 ? "并发不限" : `护栏 ${mc.r10_zstd_conc} 路`, "ok");
    } else {
      setChip("chip-guard", `MGLRU ${d.mm.mglru_on ? "开" : "关"}`, d.mm.mglru_on ? "ok" : "warn");
    }
    setChip("chip-bbg", d.system.bbg ? "BBG 激活" : "BBG 未开", d.system.bbg ? "ok" : "warn");
    setChip("chip-kpm", d.system.kpm_host === "none" ? "KPM 未驻留" : `KPM ${d.system.kpm_host}`, d.system.kpm_host === "none" ? "warn" : "ok");

    if (updateControls && !dirty) {
      if (mc.present) {
        $("cfg-mc-batch").checked = mc.batch_enabled === "Y";
        if (mc.r10_present) $("cfg-r10-mode").value = String(mc.r10_mode ?? 4);
        if (mc.r10_has_conc) $("cfg-conc").value = String(mc.r10_zstd_conc ?? 4);
        $("cfg-mc-ufs").checked = Number(mc.ufs_swap_cfg || 0) === 1;
        $("cfg-mc-ufs-gb").value = String(Math.max(1, Math.min(64, parseInt(mc.ufs_swap_gb, 10) || 8)));
      }
      $("cfg-mglru").checked = !!d.mm.mglru_on;
      $("cfg-ttl").value = String(d.mm.min_ttl_ms);
      $("cfg-swap").value = String(d.mm.swappiness);
      $("cfg-mc-app").value = String(d.memcg.mimd);
      $("cfg-mc-frz").value = String(d.memcg.freeze);
      $("cfg-mc-crit").value = String(d.memcg.critical);
      $("cfg-mc-game").value = String(d.memcg.game);
      $("cfg-vfs").value = String(d.mm.vfs_cache_pressure);
      $("cfg-wsf").value = String(d.mm.watermark_scale);
      syncLabels();
      highlightPreset(PRESETS[d.preset] ? d.preset : "custom");
    }
  }

  function resolveScript(name) {
    return `{ [ -f "${MOD_PRIMARY}/${name}" ] && sh "${MOD_PRIMARY}/${name}" || sh "${MOD_UPDATE}/${name}"; }`;
  }

  async function refresh(updateControls = false) {
    const res = await exec(resolveScript("status_json.sh"));
    if (res.errno !== 0 || !res.stdout.trim()) {
      $("kernel-ver").textContent = res.stderr || "读取状态失败";
      return;
    }
    try {
      const data = JSON.parse(res.stdout);
      renderTelemetry(data, updateControls);
    } catch (e) {
      $("kernel-ver").textContent = `JSON 解析失败: ${e.message}`;
    }
  }

  async function saveAndApply() {
    const btn = $("btn-apply");
    btn.disabled = true;
    btn.textContent = "应用中…";

    const lines = [
      `PRESET=${currentPreset}`,
      `BATCH_ENABLED=N`,
      `MEMCOMP_BATCH=${$("cfg-mc-batch").checked ? "Y" : "N"}`,
      `MEMCOMP_REPLACE_ZRAM=1`,
      `R10_CODEC_MODE=${$("cfg-r10-mode").value}`,
      `R10_ZSTD_MAX_CONC=${$("cfg-conc").value}`,
      `MEMCOMP_UFS_SWAP=${$("cfg-mc-ufs").checked ? "1" : "0"}`,
      `MEMCOMP_UFS_SWAP_GB=${Math.max(1, Math.min(64, parseInt($("cfg-mc-ufs-gb").value, 10) || 8))}`,
      `MTHP_16K=always`,
      `MTHP_32K=madvise`,
      `MTHP_64K=always`,
      `MTHP_2M=madvise`,
      `ZRAM_READ_AHEAD_KB=0`,
      `VM_PAGE_CLUSTER=0`,
      `MGLRU_ENABLE=${$("cfg-mglru").checked ? "1" : "0"}`,
      `MGLRU_MIN_TTL_MS=${$("cfg-ttl").value}`,
      `VMA_RA_BOUNDARY=1`,
      `VM_SWAPPINESS=${$("cfg-swap").value}`,
      `MEMCG_APP_SWAP=${$("cfg-mc-app").value}`,
      `MEMCG_FREEZE_SWAP=${$("cfg-mc-frz").value}`,
      `MEMCG_CRIT_SWAP=${$("cfg-mc-crit").value}`,
      `MEMCG_GAME_SWAP=${$("cfg-mc-game").value}`,
      `VM_VFS_CACHE_PRESSURE=${$("cfg-vfs").value}`,
      `VM_WATERMARK_SCALE=${$("cfg-wsf").value}`,
      `VM_WATERMARK_BOOST=0`,
      `VM_DIRTY_WRITEBACK=1500`,
      `VM_STAT_INTERVAL=10`,
      `SDA_SCHEDULER=keep`
    ].join("\n");

    const cmd = `mkdir -p "${CFG_DIR}" && cat > "${CFG_FILE}" <<'EOF'\n${lines}\nEOF\n${resolveScript("apply_tuning.sh")} && ${resolveScript("status_json.sh")}`;
    const res = await exec(cmd);
    btn.disabled = false;
    btn.textContent = "保存并生效";

    if (res.errno === 0 && res.stdout.trim()) {
      try {
        const data = JSON.parse(res.stdout);
        setDirty(false, "✅ 已保存并实时生效（重启自动保留）");
        renderTelemetry(data, true);
        toast("Nihilys 动态融合参数已生效");
      } catch {
        setDirty(false, "✅ 已生效");
        refresh(true);
      }
    } else {
      setDirty(true, `写入失败: ${res.stderr || res.errno}`);
      toast("应用失败，请查看日志");
    }
  }

  document.querySelectorAll(".preset-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const name = btn.dataset.preset;
      if (PRESETS[name]) {
        fillFormFromPreset(PRESETS[name], name);
        setDirty(true, `已载入「${btn.querySelector("strong").textContent}」预设，点右侧保存生效`);
      }
    });
  });

  document.querySelectorAll("input, select").forEach((el) => {
    const onChange = () => {
      syncLabels();
      highlightPreset("custom");
      setDirty(true);
    };
    el.addEventListener("input", onChange);
    el.addEventListener("change", onChange);
  });

  $("btn-apply").addEventListener("click", saveAndApply);
  $("btn-refresh").addEventListener("click", () => refresh(false));
  $("btn-auto").addEventListener("click", () => {
    autoRefresh = !autoRefresh;
    $("btn-auto").classList.toggle("active", autoRefresh);
    toast(autoRefresh ? "已开启 3 秒自动刷新" : "已暂停自动刷新");
  });

  $("btn-reset").addEventListener("click", () => {
    fillFormFromPreset(PRESETS.retention, "retention");
    saveAndApply();
  });

  $("btn-log").addEventListener("click", async () => {
    $("log-modal").classList.remove("hidden");
    $("log-content").textContent = "读取中…";
    const r = await exec(`tail -n 80 "${LOG_FILE}" 2>/dev/null || echo "暂无日志"`);
    $("log-content").textContent = r.stdout || r.stderr || "暂无日志";
  });
  $("btn-close-log").addEventListener("click", () => $("log-modal").classList.add("hidden"));
  $("log-modal").addEventListener("click", (e) => {
    if (e.target === $("log-modal")) $("log-modal").classList.add("hidden");
  });

  syncLabels();
  refresh(true);
  setInterval(() => { if (autoRefresh) refresh(false); }, 3000);
})();
