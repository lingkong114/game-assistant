'use strict';
(function () {
  const MOD = '/data/adb/modules/game_assistant';
  const PREVIEW = !!window.__GA_PREVIEW__;
  const ICONS = {
    status: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12h4l2.4-7 4.8 14 2.4-7H21"/></svg>',
    cleanup: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l1.5 4.3L18 9l-4.5 1.7L12 15l-1.5-4.3L6 9l4.5-1.7L12 3z"/><path d="M19 14.5l.7 2.1 2.1.7-2.1.7-.7 2.1-.7-2.1-2.1-.7 2.1-.7.7-2.1z"/></svg>',
    global: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M3 12h18"/><path d="M12 3c2.5 2.5 3.6 5.5 3.6 9s-1.1 6.5-3.6 9c-2.5-2.5-3.6-5.5-3.6-9S9.5 5.5 12 3z"/></svg>',
    drm: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l7 2.8v5.7c0 4.3-2.8 7.7-7 9.5-4.2-1.8-7-5.2-7-9.5V5.8L12 3z"/><path d="M9.5 11.5h5"/><path d="M12 9v5"/></svg>',
    gamepad: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M7.5 7.5h9a4.5 4.5 0 014.4 5.4l-.7 3.2a2.6 2.6 0 01-4.5 1.2L14 15h-4l-1.7 2.3a2.6 2.6 0 01-4.5-1.2l-.7-3.2a4.5 4.5 0 014.4-5.4z"/><path d="M8.5 10.5v3M7 12h3"/><circle cx="16" cy="11" r=".7" fill="currentColor" stroke="none"/><circle cx="17.7" cy="13" r=".7" fill="currentColor" stroke="none"/></svg>',
    clean: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l1.5 4.3L18 9l-4.5 1.7L12 15l-1.5-4.3L6 9l4.5-1.7L12 3z"/><path d="M18 15l.7 2.1L20.8 18l-2.1.7L18 20.8l-.7-2.1L15.2 18l2.1-.7L18 15z"/></svg>',
    search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/></svg>',
    refresh: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M20 11a8 8 0 10-2.2 5.7"/><path d="M20 4v7h-7"/></svg>',
    adb: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="7" width="14" height="12" rx="4"/><path d="M8 7l-2-3M16 7l2-3"/><circle cx="9.5" cy="12" r=".7" fill="currentColor" stroke="none"/><circle cx="14.5" cy="12" r=".7" fill="currentColor" stroke="none"/><path d="M9 16h6"/></svg>',
    empty: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M7.5 7.5h9a4.5 4.5 0 014.4 5.4l-.7 3.2a2.6 2.6 0 01-4.5 1.2L14 15h-4l-1.7 2.3a2.6 2.6 0 01-4.5-1.2l-.7-3.2a4.5 4.5 0 014.4-5.4z"/></svg>'
  };
  const PATH_TYPE_LABELS = { dir: '目录（删除目录本身）', file: '文件', link: '链接', missing: '不存在' };
  const CLEAN_PATH_ERRORS = {
    invalid_path: '路径无效，仅支持内部存储路径，且不能包含 .. 等非法路径',
    exists: '该路径已在清理列表中',
    not_found: '该路径不在清理列表中',
    write_failed: '写入清理列表失败',
    bad_cleanpaths_cmd: '后端不支持自定义清理路径'
  };
  const state = {
    running: false, hb: -1, clean: true, adbBoot: true, adbOn: '0', adbd: 'stopped', adbErr: '',
    device: null, games: [], apps: null, gamesLoaded: false, cleanPaths: [], cleanPathsBusy: false,
    ksuPm: !!(window.ksu && (typeof window.ksu.pm === 'function' || typeof window.ksu.listPackages === 'function')),
    pickerSelected: new Set(), currentTab: 'status',
    drm: {
      loaded: false, error: '', busy: false,
      enabled: false, scheme: 'A', id: '', prop: '', injected: false,
      injectedScheme: '', targetCount: 0, hal: ''
    }
  };
  let statusTimer = null;
  let drmTimer = null;
  let pickerSearchTimer = null;
  let appsLoading = null;
  let gamesReqSeq = 0;

  function $(id) { return document.getElementById(id); }
  function esc(v) {
    return String(v == null ? '' : v).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function parseKV(text) {
    const out = {};
    String(text || '').split(/\r?\n/).forEach(function (line) {
      const i = line.indexOf('=');
      if (i > 0) out[line.slice(0, i)] = line.slice(i + 1);
    });
    return out;
  }
  function parseTSV(text) {
    return String(text || '').split(/\r?\n/).filter(function (l) { return l && l.indexOf('\t') > 0; }).map(function (line) {
      const p = line.split('\t');
      return { pkg: p[0], label: p[1] || p[0], icon: p[2] || '' };
    });
  }
  function parseCleanPaths(text) {
    return String(text || '').split(/\r?\n/).filter(function (line) { return line.length > 0; }).map(function (line) {
      const i = line.lastIndexOf('\t');
      const path = i >= 0 ? line.slice(0, i) : line;
      const type = i >= 0 ? line.slice(i + 1).trim() : 'missing';
      return { path: path, type: PATH_TYPE_LABELS[type] ? type : 'missing' };
    }).filter(function (item) { return item.path.length > 0; });
  }
  function shellQuote(value) {
    return "'" + String(value == null ? '' : value).replace(/'/g, "'\\''") + "'";
  }
  function cleanPathError(e) {
    const msg = String((e && e.message) || '未知错误');
    return CLEAN_PATH_ERRORS[msg] || msg;
  }
  function ksuExec(cmd, timeout) {
    timeout = timeout || 20000;
    return new Promise(function (resolve) {
      if (!window.ksu || typeof window.ksu.exec !== 'function') {
        resolve({ errno: -2, stdout: '', stderr: 'NO_KSU' });
        return;
      }
      const cb = '__ga_' + Date.now() + '_' + Math.floor(Math.random() * 1000000);
      let done = false;
      const timer = setTimeout(function () {
        if (done) return; done = true;
        try { delete window[cb]; } catch (e) {}
        resolve({ errno: -1, stdout: '', stderr: 'timeout' });
      }, timeout);
      window[cb] = function (errno, stdout, stderr) {
        if (done) return; done = true;
        clearTimeout(timer);
        try { delete window[cb]; } catch (e) {}
        resolve({ errno: Number(errno), stdout: String(stdout || ''), stderr: String(stderr || '') });
      };
      try { window.ksu.exec(cmd, '{}', cb); }
      catch (e) {
        if (!done) {
          done = true; clearTimeout(timer);
          try { delete window[cb]; } catch (x) {}
          resolve({ errno: -2, stdout: '', stderr: String(e) });
        }
      }
    });
  }
  async function shOut(cmd, timeout) {
    const r = await ksuExec(cmd, timeout || 20000);
    if (r.errno !== 0) throw new Error((r.stderr || r.stdout || ('errno ' + r.errno)).trim().replace(/^ERR:/, ''));
    return r.stdout.trim();
  }
  function parseJsonSafe(text, fallback) {
    try { return JSON.parse(text); } catch (e) { return fallback; }
  }
  // KernelSU 新版 WebUI PM API：优先读取真实应用名/图标；旧版回退到 shell。
  function nativePkgNames() {
    if (!window.ksu) return null;
    try {
      if (typeof window.ksu.pm === 'function') {
        const pm = window.ksu.pm();
        if (pm && typeof pm.listPackages === 'function') {
          const list = parseJsonSafe(pm.listPackages('user'), null);
          if (Array.isArray(list)) return list;
        }
      }
      if (typeof window.ksu.listPackages === 'function') {
        const list = parseJsonSafe(window.ksu.listPackages('user'), null);
        if (Array.isArray(list)) return list;
      }
    } catch (e) {}
    return null;
  }
  function nativePkgInfos(pkgs) {
    if (!window.ksu || !Array.isArray(pkgs)) return [];
    try {
      if (typeof window.ksu.pm === 'function') {
        const pm = window.ksu.pm();
        if (pm && typeof pm.getPackagesInfo === 'function') {
          const list = parseJsonSafe(pm.getPackagesInfo(JSON.stringify(pkgs)), []);
          if (Array.isArray(list)) return list;
        }
      }
      if (typeof window.ksu.getPackagesInfo === 'function') {
        const list = parseJsonSafe(window.ksu.getPackagesInfo(JSON.stringify(pkgs)), []);
        if (Array.isArray(list)) return list;
      }
    } catch (e) {}
    return [];
  }
  function iconFor(pkg) {
    if (PREVIEW && window.__GA_PREVIEW_ICONS__ && window.__GA_PREVIEW_ICONS__[pkg]) return window.__GA_PREVIEW_ICONS__[pkg];
    return state.ksuPm ? 'ksu://icon/' + pkg : '';
  }
  function toast(msg, type) {
    const el = $('toast');
    if (!el) return;
    el.textContent = msg;
    el.className = 'toast show' + (type ? ' ' + type : '');
    clearTimeout(el._timer);
    el._timer = setTimeout(function () { el.className = 'toast'; }, 2600);
  }
  function avatarClass(str) {
    let h = 0;
    for (let i = 0; i < str.length; i++) h = (h * 31 + str.charCodeAt(i)) >>> 0;
    return ['', 'violet', 'green', 'rose', 'amber'][h % 5];
  }
  function avatarLetter(label, pkg) {
    const s = (label || pkg || '?').trim();
    return Array.from(s)[0] || '?';
  }
  function labelFor(pkg) {
    if (state.apps) {
      const hit = state.apps.find(function (a) { return a.pkg === pkg; });
      if (hit) return hit.label;
    }
    if (state.games) {
      const hit2 = state.games.find(function (a) { return a.pkg === pkg; });
      if (hit2) return hit2.label;
    }
    return pkg;
  }
  function makeAvatar(label, pkg, icon) {
    const el = document.createElement('div');
    el.className = 'app-avatar ' + avatarClass(pkg || label || '');
    if (icon) {
      const img = document.createElement('img');
      img.alt = '';
      img.loading = 'lazy';
      img.src = icon;
      el.classList.add('has-img');
      img.addEventListener('error', function () {
        el.classList.remove('has-img');
        el.textContent = avatarLetter(label, pkg);
      });
      el.appendChild(img);
    } else {
      el.textContent = avatarLetter(label, pkg);
    }
    return el;
  }
  function makeEmpty(title, sub) {
    const el = document.createElement('div');
    el.className = 'empty';
    el.innerHTML = ICONS.empty + '<div><b>' + esc(title) + '</b><span>' + esc(sub) + '</span></div>';
    return el;
  }

  function template() {
    return `
<div class="shell">
  <header class="topbar">
    <div class="identity">
      <div class="logo">${ICONS.gamepad}</div>
      <div class="title-wrap">
        <h1>游戏助手</h1>
        <div class="byline">v2 · 凌空</div>
      </div>
    </div>
    <div class="top-meta">
      <span class="preview-tag ${PREVIEW ? '' : 'hidden'}">预览</span>
      <span class="status-pill bad" id="topStatus"><i></i><span>检测中</span></span>
    </div>
  </header>

  <main id="pages">
    <section class="page active" id="page-status">
      <div class="panel status-panel" id="statusPanel" data-running="0">
        <div class="guardian-head">
          <div class="guardian-title">已选游戏</div>
          <span class="pill guardian-badge" id="guardianBadge"><i></i><span>待选择</span></span>
        </div>
        <div class="guardian-games" id="guardianGames"><div class="guardian-empty">未选择游戏</div></div>
        <div class="status-sub" id="statusSub">正在读取服务状态</div>
      </div>
      <div class="section-title">设备信息</div>
      <div class="panel list-panel" id="deviceGrid">
        <div class="setting-row"><span class="row-sub">读取中…</span></div>
      </div>
    </section>

    <section class="page" id="page-clean">
      <div class="page-head">
        <h2>清理</h2>
        <p>按已选游戏清理残留和系统痕迹</p>
      </div>
      <div class="panel">
        <div class="setting-row switch-row">
          <div class="row-main"><div class="row-title">清理总开关</div><div class="row-sub">关闭后停止开机清理、游戏退出清理与手动清理</div></div>
          <label class="switch"><input type="checkbox" id="cleanSwitch"><span></span></label>
        </div>
        <div class="divider"></div>
        <div class="setting-row">
          <div class="row-main"><div class="row-title">游戏选择</div><div class="row-sub">读取本机应用，选择需要清理的游戏</div></div>
          <button class="btn btn-tinted btn-small" id="openGamePicker">选择游戏</button>
        </div>
        <div class="divider"></div>
        <button class="setting-row link-row" id="cleanNow"><span>立即清理</span><span class="chevron">›</span></button>
      </div>
      <div class="section-head">
        <div class="section-title">已选游戏</div>
        <span class="count" id="gameCount">0</span>
      </div>
      <div class="panel list-panel" id="gameList"></div>
      <div class="section-head">
        <div class="section-title">自定义清理路径</div>
        <span class="count" id="cleanPathCount">0</span>
      </div>
      <div class="panel clean-path-panel">
        <p class="clean-path-desc">检测到已选游戏关闭后和“立即清理”时执行；目录会连同目录本身一起删除，文件会删除；仅支持内部存储路径（/storage/emulated/0 与 /data/media/0，/sdcard 自动转换）。</p>
        <div class="clean-path-form">
          <input class="clean-path-input" id="cleanPathInput" type="text" placeholder="/storage/emulated/0/Documents" spellcheck="false" autocapitalize="off" autocomplete="off" aria-label="自定义清理路径">
          <button class="btn btn-primary clean-path-add" id="cleanPathAdd" type="button">添加</button>
        </div>
        <div class="divider"></div>
        <div class="clean-path-list" id="cleanPathList"></div>
      </div>
    </section>

    <section class="page" id="page-drm">
      <div class="page-head">
        <h2>DRM ID</h2>
        <p>Widevine deviceUniqueId 伪装</p>
      </div>
      <div class="panel">
        <div class="setting-row switch-row">
          <div class="row-main"><div class="row-title">启用 DRM 伪装</div><div class="row-sub">全局开关，关闭后停止注入并恢复真实设备 ID</div></div>
          <label class="switch"><input type="checkbox" id="drmSwitch"><span></span></label>
        </div>
        <div class="divider"></div>
        <div class="setting-row">
          <div class="row-main"><div class="row-title">注入状态</div><div class="row-sub" id="drmStateText">读取中…</div></div>
          <span class="pill" id="drmBadge"><i></i><span>读取中</span></span>
        </div>
        <div class="divider"></div>
        <div class="setting-row drm-id-row">
          <span class="row-title">当前 ID</span>
          <code class="drm-id" id="drmValue">—</code>
        </div>
        <div class="divider"></div>
        <div class="setting-row">
          <div class="row-main"><div class="row-title">目标进程</div><div class="row-sub drm-hal" id="drmHal">读取中…</div></div>
          <span class="row-value" id="drmTargetCount">—</span>
        </div>
      </div>

      <div class="section-title">注入方案</div>
      <div class="panel">
        <div class="drm-schemes" id="drmScheme" role="group" aria-label="注入方案">
          <button class="drm-scheme" type="button" data-scheme="A" aria-pressed="false"><b>AIDL</b><span>libbinder_ndk</span></button>
          <button class="drm-scheme" type="button" data-scheme="B" aria-pressed="false"><b>HIDL</b><span>libwvhidl</span></button>
        </div>
        <div class="drm-scheme-note">A 为 AIDL（libbinder_ndk），B 为 HIDL（libwvhidl）。切换方案会关闭目标进程并重新注入。</div>
      </div>

      <div class="section-title">自定义 ID</div>
      <div class="panel drm-custom">
        <input class="drm-input" id="drmInput" maxlength="64" spellcheck="false" autocapitalize="off" autocomplete="off" inputmode="latin" aria-label="自定义 DRM ID" placeholder="2–64 位偶数十六进制">
        <div class="drm-hint" id="drmInputHint">输入 2–64 位偶数十六进制，保存后立即写入属性</div>
        <div class="drm-actions">
          <button class="btn btn-primary" id="drmSave" type="button">保存并应用</button>
          <button class="btn" id="drmRandom" type="button">随机生成</button>
          <button class="btn" id="drmReinject" type="button">重新注入</button>
        </div>
      </div>
    </section>

    <section class="page" id="page-global">
      <div class="page-head">
        <h2>全局</h2>
        <p>系统级开关与模块信息</p>
      </div>
      <div class="panel">
        <div class="setting-row switch-row">
          <div class="row-main"><div class="row-title">开机自动关闭 ADB</div><div class="row-sub">开机完成后关闭 USB 调试并停止 adbd</div></div>
          <label class="switch"><input type="checkbox" id="adbBootSwitch"><span></span></label>
        </div>
        <div class="divider"></div>
        <div class="setting-row">
          <div class="row-main"><div class="row-title">ADB 状态</div><div class="row-sub" id="adbStatusText">读取中…</div></div>
          <span class="pill" id="adbBadge"><i></i><span>读取中</span></span>
        </div>
        <div class="divider"></div>
        <button class="setting-row link-row" id="adbNow"><span>立即关闭 ADB</span><span class="chevron">›</span></button>
      </div>
      <div class="section-title">关于</div>
      <div class="panel">
        <div class="setting-row"><div class="row-main"><div class="row-title">模块</div></div><span class="row-value">游戏助手</span></div>
        <div class="divider"></div>
        <div class="setting-row"><div class="row-main"><div class="row-title">版本</div></div><span class="row-value">v2</span></div>
        <div class="divider"></div>
        <div class="setting-row"><div class="row-main"><div class="row-title">作者</div></div><span class="row-value">凌空</span></div>
      </div>
    </section>
  </main>
</div>

<nav class="dock" id="dock">
  <button class="dock-btn active" data-tab="status">${ICONS.status}<span>首页</span></button>
  <button class="dock-btn" data-tab="clean">${ICONS.cleanup}<span>清理</span></button>
  <button class="dock-btn" data-tab="drm">${ICONS.drm}<span>DRM ID</span></button>
  <button class="dock-btn" data-tab="global">${ICONS.global}<span>全局</span></button>
</nav>

<div class="modal hidden" id="picker" role="dialog" aria-modal="true" aria-label="选择游戏">
  <div class="modal-scrim" id="pickerScrim"></div>
  <div class="sheet">
    <div class="sheet-handle"></div>
    <div class="sheet-head">
      <div><h2 id="pickerTitle">选择游戏</h2><div class="picker-kicker" id="pickerKicker">应用列表</div></div>
      <button class="sheet-close" id="pickerClose" aria-label="关闭">×</button>
    </div>
    <div class="picker-tools">
      <div class="search-wrap">${ICONS.search}<input id="pickerSearch" placeholder="搜索应用名称或包名" autocomplete="off"></div>
      <button class="icon-btn" id="pickerRefresh" aria-label="刷新应用列表">${ICONS.refresh}</button>
    </div>
    <div class="picker-hint" id="pickerHint">已选 0 项</div>
    <div class="picker-list" id="pickerList"><div class="picker-empty">读取应用列表…</div></div>
    <div class="sheet-foot"><button class="btn btn-ghost" id="pickerCancel">取消</button><button class="btn btn-primary" id="pickerSave">保存</button></div>
  </div>
</div>
<div class="toast" id="toast"></div>`;
  }

  function updateTopStatus(running) {
    const top = $('topStatus');
    if (!top) return;
    top.className = 'status-pill ' + (running ? 'good' : 'bad');
    top.querySelector('span').textContent = running ? '运行中' : '未运行';
  }
  function updateGuardianBadge() {
    const badge = $('guardianBadge');
    if (!badge) return;
    let tone = 'bad';
    let text = '未运行';
    if (state.running) {
      if (state.games.length) { tone = 'good'; text = '守护中'; }
      else { tone = 'warn'; text = '待选择'; }
    }
    badge.className = 'pill guardian-badge ' + tone;
    const label = badge.querySelector('span');
    if (label) label.textContent = text;
  }
  function renderGuardianGames() {
    const wrap = $('guardianGames');
    if (!wrap) return;
    wrap.replaceChildren();
    if (!state.games.length) {
      const empty = document.createElement('div');
      empty.className = 'guardian-empty';
      empty.textContent = '未选择游戏';
      wrap.appendChild(empty);
    } else {
      const frag = document.createDocumentFragment();
      state.games.forEach(function (g) {
        const item = document.createElement('div');
        item.className = 'guardian-game';
        const avatar = makeAvatar(g.label, g.pkg, g.icon);
        const name = document.createElement('span');
        name.className = 'guardian-name';
        name.textContent = g.label || g.pkg;
        name.title = g.label || g.pkg;
        item.append(avatar, name);
        frag.appendChild(item);
      });
      wrap.appendChild(frag);
    }
    updateGuardianBadge();
  }
  function updateStatusUI() {
    const panel = $('statusPanel');
    panel.dataset.running = state.running ? '1' : '0';
    $('statusSub').textContent = state.running
      ? '服务心跳 ' + (state.hb >= 0 ? state.hb + ' 秒前' : '正常')
      : '服务未响应，请检查模块是否启用';
    updateTopStatus(state.running);
    updateGuardianBadge();
    $('adbBootSwitch').checked = !!state.adbBoot;
    const adbOn = state.adbOn === '1';
    const adbBadge = $('adbBadge');
    if (adbBadge) {
      adbBadge.className = 'pill ' + (adbOn ? 'bad' : 'good');
      adbBadge.querySelector('span').textContent = adbOn ? '已开启' : '已关闭';
    }
    const adbText = $('adbStatusText');
    if (adbText) {
      if (state.adbErr) adbText.textContent = state.adbErr;
      else adbText.textContent = 'ADB 开关：' + (state.adbOn === '1' ? '开启' : '关闭') + ' · adbd：' + (state.adbd || '-');
    }
  }
  async function refreshStatus(silent) {
    try {
      const text = await shOut('sh ' + MOD + '/ctl.sh status', 7000);
      const kv = parseKV(text);
      state.running = kv.RUN === '1';
      state.hb = kv.AGE === undefined ? -1 : Number(kv.AGE);
      state.clean = kv.CLEAN === '1';
      state.adbBoot = kv.ADB_BOOT === '1';
      state.adbOn = String(kv.ADB === undefined ? '0' : kv.ADB);
      state.adbd = kv.ADBD || '-';
      state.adbErr = kv.ADB_ERR || '';
      updateStatusUI();
    } catch (e) {
      state.running = false;
      state.hb = -1;
      updateStatusUI();
      if (!silent) toast('状态读取失败：' + e.message, 'bad');
    }
  }
  async function loadDevice() {
    if (state.device) { renderDevice(); return; }
    try {
      const d = parseKV(await shOut('sh ' + MOD + '/ctl.sh device', 10000));
      state.device = d;
      renderDevice();
    } catch (e) {
      $('deviceGrid').innerHTML = '<div class="setting-row"><span class="row-sub">设备信息读取失败：' + esc(e.message) + '</span></div>';
    }
  }
  function renderDevice() {
    const d = state.device || {};
    const system = d.android
      ? 'Android ' + d.android + (d.sdk ? ' · API ' + d.sdk : '')
      : (d.sdk ? 'API ' + d.sdk : '-');
    const rows = [
      ['设备', d.name || d.model || d.device || '-'],
      ['系统', system],
      ['运行环境', [d.root, d.selinux].filter(Boolean).join(' · ') || '-']
    ];
    $('deviceGrid').innerHTML = rows.map(function (r) {
      return '<div class="setting-row device-row"><span class="row-title">' + esc(r[0]) + '</span><span class="row-value">' + esc(r[1]) + '</span></div>';
    }).join('');
  }
  async function loadGames() {
    const seq = ++gamesReqSeq;
    try {
      const list = parseTSV(await shOut('sh ' + MOD + '/ctl.sh games', 12000));
      if (seq !== gamesReqSeq) return;
      list.forEach(function (g) { if (state.ksuPm) g.icon = iconFor(g.pkg); });
      state.games = list;
      state.gamesLoaded = true;
      renderGames();
      renderGuardianGames();
    } catch (e) {
      if (seq !== gamesReqSeq) return;
      $('gameList').replaceChildren(makeEmpty('读取已选游戏失败', e.message));
      renderGuardianGames();
      toast('读取游戏列表失败：' + e.message, 'bad');
    }
  }
  function renderGames() {
    const list = $('gameList');
    list.replaceChildren();
    $('gameCount').textContent = String(state.games.length);
    if (!state.games.length) {
      list.appendChild(makeEmpty('还没有选择游戏', '点击“选择游戏”读取应用列表，勾选后保存到下方'));
      return;
    }
    state.games.forEach(function (g) {
      const row = document.createElement('div');
      row.className = 'game-row';
      const avatar = makeAvatar(g.label, g.pkg, g.icon);
      const text = document.createElement('div');
      text.className = 'app-text';
      const b = document.createElement('b'); b.textContent = g.label || g.pkg;
      const s = document.createElement('span'); s.textContent = g.pkg;
      text.append(b, s);
      const remove = document.createElement('button');
      remove.className = 'row-btn';
      remove.type = 'button';
      remove.title = '移除';
      remove.setAttribute('aria-label', '移除 ' + (g.label || g.pkg));
      remove.textContent = '×';
      remove.addEventListener('click', function () { removeGame(g.pkg); });
      row.append(avatar, text, remove);
      list.appendChild(row);
    });
  }
  async function loadClean() {
    await refreshStatus(true);
    $('cleanSwitch').checked = !!state.clean;
    await Promise.all([loadGames(), loadCleanPaths()]);
  }
  async function loadCleanPaths() {
    const list = $('cleanPathList');
    if (!list) return false;
    try {
      state.cleanPaths = parseCleanPaths(await shOut('sh ' + MOD + '/ctl.sh cleanpaths', 15000));
      renderCleanPaths();
      return true;
    } catch (e) {
      state.cleanPaths = [];
      $('cleanPathCount').textContent = '—';
      list.replaceChildren(makeEmpty('读取清理路径失败', e.message || '未知错误'));
      return false;
    }
  }
  function renderCleanPaths() {
    const list = $('cleanPathList');
    if (!list) return;
    list.replaceChildren();
    $('cleanPathCount').textContent = String(state.cleanPaths.length);
    if (!state.cleanPaths.length) {
      list.appendChild(makeEmpty('还没有自定义清理路径', '在上方输入内部存储路径，点击“添加”加入清理列表'));
      return;
    }
    const frag = document.createDocumentFragment();
    state.cleanPaths.forEach(function (item) {
      const row = document.createElement('div');
      row.className = 'clean-path-row';
      const main = document.createElement('div');
      main.className = 'clean-path-main';
      const value = document.createElement('code');
      value.className = 'clean-path-value';
      value.textContent = item.path;
      value.title = item.path;
      const meta = document.createElement('div');
      meta.className = 'clean-path-meta';
      const type = document.createElement('span');
      const typeKey = PATH_TYPE_LABELS[item.type] ? item.type : 'missing';
      type.className = 'clean-path-type ' + typeKey;
      type.textContent = PATH_TYPE_LABELS[typeKey];
      meta.appendChild(type);
      main.append(value, meta);
      const remove = document.createElement('button');
      remove.className = 'clean-path-remove';
      remove.type = 'button';
      remove.title = '删除';
      remove.setAttribute('aria-label', '删除 ' + item.path);
      remove.textContent = '×';
      remove.addEventListener('click', function () { removeCleanPath(item.path); });
      row.append(main, remove);
      frag.appendChild(row);
    });
    list.appendChild(frag);
  }
  function setCleanPathsBusy(busy) {
    state.cleanPathsBusy = !!busy;
    const input = $('cleanPathInput');
    const add = $('cleanPathAdd');
    if (input) input.disabled = !!busy;
    if (add) add.disabled = !!busy;
    document.querySelectorAll('#cleanPathList .clean-path-remove').forEach(function (b) { b.disabled = !!busy; });
  }
  function setCleanPathInputInvalid(invalid) {
    const input = $('cleanPathInput');
    if (!input) return;
    input.classList.toggle('invalid', !!invalid);
    input.setAttribute('aria-invalid', invalid ? 'true' : 'false');
  }
  async function addCleanPath() {
    if (state.cleanPathsBusy) return;
    const input = $('cleanPathInput');
    const raw = input.value.trim();
    if (!raw) {
      setCleanPathInputInvalid(true);
      toast('请输入要清理的路径', 'bad');
      input.focus();
      return;
    }
    setCleanPathInputInvalid(false);
    setCleanPathsBusy(true);
    try {
      await shOut('sh ' + MOD + '/ctl.sh cleanpaths add ' + shellQuote(raw), 15000);
      input.value = '';
      const ok = await loadCleanPaths();
      toast(ok ? '已添加清理路径' : '已添加，但列表刷新失败', ok ? 'good' : 'bad');
    } catch (e) {
      setCleanPathInputInvalid(true);
      toast('添加失败：' + cleanPathError(e), 'bad');
    } finally {
      setCleanPathsBusy(false);
    }
  }
  async function removeCleanPath(path) {
    if (state.cleanPathsBusy) return;
    setCleanPathsBusy(true);
    try {
      await shOut('sh ' + MOD + '/ctl.sh cleanpaths remove ' + shellQuote(path), 15000);
      const ok = await loadCleanPaths();
      toast(ok ? '已删除清理路径' : '已删除，但列表刷新失败', ok ? 'good' : 'bad');
    } catch (e) {
      toast('删除失败：' + cleanPathError(e), 'bad');
    } finally {
      setCleanPathsBusy(false);
    }
  }
  async function saveGames(pkgs) {
    const safe = pkgs.filter(function (p) { return /^[A-Za-z0-9_.]+$/.test(p); });
    const cmd = 'sh ' + MOD + '/ctl.sh setgames' + (safe.length ? ' ' + safe.join(' ') : '');
    await shOut(cmd, 18000);
    await loadGames();
  }
  async function removeGame(pkg) {
    const next = state.games.map(function (g) { return g.pkg; }).filter(function (p) { return p !== pkg; });
    try { await saveGames(next); toast('已移除 ' + labelFor(pkg), 'good'); }
    catch (e) { toast('移除失败：' + e.message, 'bad'); }
  }
  async function loadApps(force) {
    if (state.apps && !force) return state.apps;
    if (appsLoading) return appsLoading;
    appsLoading = loadAppsNow(force);
    try {
      return await appsLoading;
    } finally {
      appsLoading = null;
    }
  }
  async function loadAppsNow(force) {
    if (state.ksuPm) {
      const names = nativePkgNames();
      if (Array.isArray(names)) {
        const infos = nativePkgInfos(names);
        const map = {};
        infos.forEach(function (i) { if (i && i.packageName) map[i.packageName] = i; });
        state.apps = names.map(function (pkg) {
          const info = map[pkg] || {};
          return {
            pkg: pkg,
            label: info.appLabel || info.label || pkg,
            icon: iconFor(pkg)
          };
        }).sort(function (a, b) { return a.label.localeCompare(b.label, 'zh-Hans-CN'); });
        return state.apps;
      }
    }
    const cmd = 'sh ' + MOD + '/ctl.sh apps' + (force ? ' refresh' : '');
    const text = await shOut(cmd, 35000);
    state.apps = parseTSV(text).sort(function (a, b) { return a.label.localeCompare(b.label, 'zh-Hans-CN'); });
    return state.apps;
  }
  function openPicker() {
    state.pickerSelected = new Set(state.games.map(function (g) { return g.pkg; }));
    $('pickerKicker').textContent = '应用列表';
    $('pickerTitle').textContent = '选择游戏';
    $('pickerSearch').value = '';
    $('picker').classList.remove('hidden');
    document.documentElement.style.overflow = 'hidden';
    renderPicker();
    if (!state.apps) {
      loadApps(false).then(function () {
        if (!$('picker').classList.contains('hidden')) renderPicker();
      }).catch(function (e) {
        $('pickerList').innerHTML = '<div class="picker-empty">读取应用列表失败：' + esc(e.message) + '</div>';
      });
    }
  }
  function closePicker() {
    if (pickerSearchTimer) {
      clearTimeout(pickerSearchTimer);
      pickerSearchTimer = null;
    }
    $('picker').classList.add('hidden');
    $('pickerList').replaceChildren();
    document.documentElement.style.overflow = '';
  }
  function updatePickerHint() {
    const n = state.pickerSelected.size;
    $('pickerHint').textContent = '已选 ' + n + ' 项';
    $('pickerSave').textContent = n ? '保存 (' + n + ')' : '保存';
  }
  function renderPicker() {
    const list = $('pickerList');
    const q = ($('pickerSearch').value || '').trim().toLowerCase();
    const source = state.apps;
    list.replaceChildren();
    if (!source) {
      list.innerHTML = '<div class="picker-empty">读取应用列表…</div>';
      updatePickerHint();
      return;
    }
    const items = source.filter(function (a) {
      return !q || a.label.toLowerCase().indexOf(q) >= 0 || a.pkg.toLowerCase().indexOf(q) >= 0;
    });
    if (!items.length) {
      list.innerHTML = '<div class="picker-empty">没有匹配的应用</div>';
      updatePickerHint();
      return;
    }
    const frag = document.createDocumentFragment();
    items.forEach(function (a) {
      const row = document.createElement('label');
      const checked = state.pickerSelected.has(a.pkg);
      row.className = 'pick-item' + (checked ? ' checked' : '');
      const check = document.createElement('input');
      check.type = 'checkbox'; check.className = 'pick-check'; check.checked = checked;
      check.addEventListener('change', function () {
        if (check.checked) state.pickerSelected.add(a.pkg); else state.pickerSelected.delete(a.pkg);
        row.classList.toggle('checked', check.checked);
        updatePickerHint();
      });
      const avatar = makeAvatar(a.label, a.pkg, a.icon);
      const text = document.createElement('div');
      text.className = 'app-text';
      const b = document.createElement('b'); b.textContent = a.label || a.pkg;
      const s = document.createElement('span'); s.textContent = a.pkg;
      text.append(b, s);
      row.append(check, avatar, text);
      frag.appendChild(row);
    });
    list.appendChild(frag);
    updatePickerHint();
  }
  async function loadGlobal() {
    await refreshStatus(true);
    $('adbBootSwitch').checked = !!state.adbBoot;
    updateStatusUI();
    if (!state.device) loadDevice();
  }

  const DRM_HINT = '输入 2–64 位偶数十六进制，保存后立即写入属性';
  function drmIdValid(value) {
    return /^[0-9a-fA-F]{2,64}$/.test(value) && value.length % 2 === 0;
  }
  function setDrmInputError(msg) {
    const input = $('drmInput');
    const hint = $('drmInputHint');
    if (!input || !hint) return;
    input.classList.toggle('invalid', !!msg);
    input.setAttribute('aria-invalid', msg ? 'true' : 'false');
    hint.textContent = msg || DRM_HINT;
    hint.classList.toggle('bad', !!msg);
  }
  function updateDrmControls() {
    const d = state.drm;
    const lock = d.busy || !d.loaded || !!d.error;
    const sw = $('drmSwitch');
    if (sw) sw.disabled = lock;
    ['drmSave', 'drmRandom', 'drmReinject'].forEach(function (id) {
      const el = $(id);
      if (el) el.disabled = lock;
    });
    const input = $('drmInput');
    if (input) input.disabled = lock;
    const schemeWrap = $('drmScheme');
    if (schemeWrap) {
      schemeWrap.querySelectorAll('.drm-scheme').forEach(function (b) {
        b.disabled = lock;
        const on = d.loaded && !d.error && b.dataset.scheme === d.scheme;
        b.classList.toggle('active', on);
        b.setAttribute('aria-pressed', on ? 'true' : 'false');
      });
    }
  }
  function updateDrmUI() {
    const d = state.drm;
    if (!$('drmSwitch')) return;
    $('drmSwitch').checked = !!d.enabled;
    const badge = $('drmBadge');
    const stateText = $('drmStateText');
    const value = $('drmValue');
    const targetCount = $('drmTargetCount');
    const hal = $('drmHal');
    if (d.error) {
      stateText.textContent = '读取失败：' + d.error;
      badge.className = 'pill bad';
      badge.querySelector('span').textContent = '读取失败';
      value.textContent = '—';
      targetCount.textContent = '—';
      hal.textContent = '状态读取失败';
      updateDrmControls();
      return;
    }
    if (!d.loaded) {
      stateText.textContent = '读取中…';
      badge.className = 'pill';
      badge.querySelector('span').textContent = '读取中';
      value.textContent = '—';
      targetCount.textContent = '—';
      hal.textContent = '读取中…';
      updateDrmControls();
      return;
    }
    const currentId = d.prop || d.id || '';
    value.textContent = currentId || '—';
    if (!d.enabled) {
      stateText.textContent = '已关闭';
      badge.className = 'pill';
      badge.querySelector('span').textContent = '已关闭';
    } else if (d.injected) {
      const used = d.injectedScheme || d.scheme || 'A';
      stateText.textContent = '已注入 · ' + used + ' 方案';
      badge.className = 'pill good';
      badge.querySelector('span').textContent = '已注入';
    } else if (d.targetCount <= 0) {
      stateText.textContent = '已开启，目标未运行';
      badge.className = 'pill bad';
      badge.querySelector('span').textContent = '目标未运行';
    } else {
      stateText.textContent = '已开启，等待注入';
      badge.className = 'pill bad';
      badge.querySelector('span').textContent = '等待注入';
    }
    targetCount.textContent = d.targetCount > 0 ? d.targetCount + ' 个进程' : '0 个进程';
    if (d.hal) hal.textContent = 'HAL：' + d.hal;
    else hal.textContent = d.targetCount > 0 ? 'HAL：未提供' : '未检测到目标进程';
    updateDrmControls();
  }
  async function loadDrm(silent, opts) {
    const d = state.drm;
    opts = opts || {};
    try {
      const kv = parseKV(await shOut('sh ' + MOD + '/drmid_ctl.sh status', 9000));
      d.enabled = kv.ENABLED === '1';
      d.scheme = kv.SCHEME === 'B' ? 'B' : 'A';
      d.id = kv.ID || '';
      d.prop = kv.PROP || '';
      d.injected = kv.INJECTED === '1';
      d.injectedScheme = kv.INJECTED_SCHEME || '';
      const count = Number(kv.TARGET_COUNT);
      d.targetCount = isFinite(count) && count > 0 ? Math.floor(count) : 0;
      d.hal = kv.HAL || '';
      d.loaded = true;
      d.error = '';
      if (opts.fillInput) {
        $('drmInput').value = d.prop || d.id || '';
        setDrmInputError('');
      }
      updateDrmUI();
    } catch (e) {
      d.loaded = false;
      d.error = e.message || '未知错误';
      updateDrmUI();
      if (!silent) toast('DRM 状态读取失败：' + d.error, 'bad');
    }
  }
  async function drmAction(label, args, okMsg, fillInput) {
    const d = state.drm;
    if (d.busy) return false;
    d.busy = true;
    updateDrmUI();
    try {
      await shOut('sh ' + MOD + '/drmid_ctl.sh ' + args, 30000);
      toast(okMsg, 'good');
      await loadDrm(true, { fillInput: !!fillInput });
      return true;
    } catch (e) {
      toast(label + '失败：' + e.message, 'bad');
      await loadDrm(true);
      return false;
    } finally {
      d.busy = false;
      updateDrmUI();
    }
  }
  function startDrmTimer() {
    if (drmTimer) {
      clearInterval(drmTimer);
      drmTimer = null;
    }
    if (document.hidden || state.currentTab !== 'drm') return;
    drmTimer = setInterval(function () {
      if (!document.hidden && state.currentTab === 'drm' && !state.drm.busy) loadDrm(true);
    }, 5000);
  }
  function stopDrmTimer() {
    if (drmTimer) {
      clearInterval(drmTimer);
      drmTimer = null;
    }
  }

  function bindEvents() {
    $('dock').querySelectorAll('.dock-btn').forEach(function (b) {
      b.addEventListener('click', function () { switchTab(b.dataset.tab); });
    });
    $('cleanSwitch').addEventListener('change', async function () {
      const el = $('cleanSwitch');
      const want = el.checked;
      el.disabled = true;
      try {
        await shOut('sh ' + MOD + '/ctl.sh setclean ' + (want ? 'on' : 'off'), 10000);
        state.clean = want;
        updateStatusUI();
        toast(want ? '清理已开启' : '清理已关闭', 'good');
      } catch (e) {
        el.checked = !want;
        toast('切换失败：' + e.message, 'bad');
      } finally { el.disabled = false; }
    });
    $('openGamePicker').addEventListener('click', function () { openPicker(); });
    $('cleanNow').addEventListener('click', async function () {
      if (!state.clean) { toast('请先开启清理总开关', 'bad'); return; }
      const btn = $('cleanNow');
      if (btn.disabled) return;
      btn.disabled = true;
      try {
        const old = btn.querySelector('span').textContent;
        btn.querySelector('span').textContent = '清理中…';
        await shOut('sh ' + MOD + '/ctl.sh cleannow', 90000);
        toast('清理完成', 'good');
        btn.querySelector('span').textContent = old;
      } catch (e) {
        toast('清理失败：' + e.message, 'bad');
        btn.querySelector('span').textContent = '立即清理';
      } finally { btn.disabled = false; }
    });
    $('cleanPathAdd').addEventListener('click', addCleanPath);
    $('cleanPathInput').addEventListener('keydown', function (ev) {
      if (ev.key === 'Enter') {
        ev.preventDefault();
        addCleanPath();
      }
    });
    $('cleanPathInput').addEventListener('input', function () { setCleanPathInputInvalid(false); });
    $('adbBootSwitch').addEventListener('change', async function () {
      const el = $('adbBootSwitch');
      const want = el.checked;
      el.disabled = true;
      try {
        await shOut('sh ' + MOD + '/ctl.sh setadbboot ' + (want ? 'on' : 'off'), 10000);
        state.adbBoot = want;
        updateStatusUI();
        toast(want ? '开机自动关闭 ADB 已开启' : '开机自动关闭 ADB 已关闭', 'good');
      } catch (e) {
        el.checked = !want;
        toast('切换失败：' + e.message, 'bad');
      } finally { el.disabled = false; }
    });
    $('adbNow').addEventListener('click', async function () {
      if (!window.confirm('立即关闭 ADB？')) return;
      const btn = $('adbNow');
      btn.disabled = true;
      try {
        await shOut('sh ' + MOD + '/ctl.sh adbnow', 10000);
        toast('ADB 已关闭', 'good');
        await refreshStatus(true);
      } catch (e) { toast('关闭失败：' + e.message, 'bad'); }
      finally { btn.disabled = false; }
    });

    $('drmSwitch').addEventListener('change', function () {
      const el = $('drmSwitch');
      const want = el.checked;
      if (state.drm.busy) { el.checked = !!state.drm.enabled; return; }
      drmAction(want ? '启用 DRM 伪装' : '关闭 DRM 伪装',
        want ? 'on' : 'off',
        want ? '已开启，正在注入' : 'DRM 伪装已关闭');
    });
    $('drmScheme').querySelectorAll('.drm-scheme').forEach(function (btn) {
      btn.addEventListener('click', function () {
        const d = state.drm;
        if (d.busy || !d.loaded || d.error) return;
        const scheme = btn.dataset.scheme;
        if (d.scheme === scheme) {
          toast('当前已是 ' + scheme + ' 方案', '');
          return;
        }
        drmAction('切换方案', 'scheme ' + scheme,
          '已切换到 ' + scheme + ' 方案（' + (scheme === 'A' ? 'AIDL' : 'HIDL') + '）');
      });
    });
    $('drmSave').addEventListener('click', function () {
      if (state.drm.busy) return;
      const value = $('drmInput').value.trim();
      if (!drmIdValid(value)) {
        setDrmInputError('请输入 2–64 位偶数十六进制 ID');
        toast('请输入 2–64 位偶数十六进制 ID', 'bad');
        return;
      }
      setDrmInputError('');
      drmAction('保存 ID', 'set ' + value, 'ID 已保存并应用', true);
    });
    $('drmRandom').addEventListener('click', function () {
      if (state.drm.busy) return;
      setDrmInputError('');
      drmAction('随机生成', 'random', '已生成随机 ID 并应用', true);
    });
    $('drmReinject').addEventListener('click', function () {
      if (state.drm.busy) return;
      drmAction('重新注入', 'reinject', '重新注入完成');
    });
    $('drmInput').addEventListener('input', function () {
      if (drmIdValid($('drmInput').value.trim())) setDrmInputError('');
    });

    $('pickerClose').addEventListener('click', closePicker);
    $('pickerCancel').addEventListener('click', closePicker);
    $('pickerScrim').addEventListener('click', closePicker);
    $('pickerSearch').addEventListener('input', function () {
      if (pickerSearchTimer) clearTimeout(pickerSearchTimer);
      pickerSearchTimer = setTimeout(function () {
        pickerSearchTimer = null;
        renderPicker();
      }, 120);
    });
    $('pickerRefresh').addEventListener('click', async function () {
      try {
        await loadApps(true);
        if (!$('picker').classList.contains('hidden')) renderPicker();
        toast('应用列表已刷新', 'good');
      } catch (e) { toast('刷新失败：' + e.message, 'bad'); }
    });
    $('pickerSave').addEventListener('click', async function () {
      const btn = $('pickerSave');
      const pkgs = Array.from(state.pickerSelected);
      btn.disabled = true;
      try {
        await saveGames(pkgs);
        closePicker();
        toast('已保存', 'good');
      } catch (e) { toast('保存失败：' + e.message, 'bad'); }
      finally { btn.disabled = false; }
    });
  }
  function startStatusTimer() {
    if (statusTimer) {
      clearInterval(statusTimer);
      statusTimer = null;
    }
    if (document.hidden || state.currentTab !== 'status') return;
    statusTimer = setInterval(function () {
      if (!document.hidden && state.currentTab === 'status') refreshStatus(true);
    }, 15000);
  }
  function stopStatusTimer() {
    if (statusTimer) {
      clearInterval(statusTimer);
      statusTimer = null;
    }
  }
  function switchTab(tab) {
    state.currentTab = tab;
    document.querySelectorAll('.page').forEach(function (p) { p.classList.toggle('active', p.id === 'page-' + tab); });
    Array.from($('dock').querySelectorAll('.dock-btn')).forEach(function (b) {
      b.classList.toggle('active', b.dataset.tab === tab);
    });
    if (tab === 'status') {
      refreshStatus();
      if (!state.gamesLoaded) loadGames(); else renderGuardianGames();
      if (!state.device) loadDevice();
    } else if (tab === 'clean') {
      loadClean();
    } else if (tab === 'drm') {
      refreshStatus(true);
      loadDrm();
    } else if (tab === 'global') {
      loadGlobal();
    }
    if (tab === 'drm') startDrmTimer(); else stopDrmTimer();
    startStatusTimer();
  }
  function init() {
    $('app').innerHTML = template();
    bindEvents();
    const q = new URLSearchParams(location.search).get('tab');
    const initial = ['status', 'clean', 'drm', 'global'].indexOf(q) >= 0 ? q : 'status';
    switchTab(initial);
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) {
        stopStatusTimer();
        stopDrmTimer();
      } else {
        refreshStatus(true);
        if (state.currentTab === 'status' && !state.gamesLoaded) loadGames();
        startStatusTimer();
        if (state.currentTab === 'drm') {
          loadDrm(true);
          startDrmTimer();
        }
      }
    });
  }
  init();
})();
