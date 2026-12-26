/* 仅用于本地预览：模拟 KernelSU exec 桥，不进入模块安装包。 */
(function () {
  window.__GA_PREVIEW__ = true;
  const apps = [
    { pkg: 'com.tencent.tmgp.dfm', label: '三角洲行动' },
    { pkg: 'com.tencent.tmgp.sgame', label: '王者荣耀' },
    { pkg: 'com.miHoYo.Yuanshen', label: '原神' },
    { pkg: 'com.tencent.tmgp.pubgmhd', label: '和平精英' },
    { pkg: 'com.tencent.tmgp.cod', label: '使命召唤手游' },
    { pkg: 'com.tencent.lolm', label: '英雄联盟手游' },
    { pkg: 'com.tencent.mobileqq', label: 'QQ' },
    { pkg: 'com.tencent.mm', label: '微信' },
    { pkg: 'com.ss.android.ugc.aweme', label: '抖音' },
    { pkg: 'tv.danmaku.bili', label: '哔哩哔哩' },
    { pkg: 'com.xingin.xhs', label: '小红书' },
    { pkg: 'com.taobao.taobao', label: '淘宝' },
    { pkg: 'com.netease.cloudmusic', label: '网易云音乐' },
    { pkg: 'com.deepseek.chat', label: 'DeepSeek' },
    { pkg: 'com.termux', label: 'Termux' },
    { pkg: 'com.sukisu.manager', label: 'KernelSU' }
  ];
  const labelOf = pkg => (apps.find(a => a.pkg === pkg) || {}).label || pkg;
  const palettes = [
    ['#60c8ff', '#2458d8'], ['#b28bff', '#5c35c7'], ['#42e0aa', '#0f7d64'],
    ['#ff8ba6', '#a3265a'], ['#ffc56a', '#a35b16'], ['#8fb7ff', '#3b4fae']
  ];
  const icons = {};
  apps.forEach((a, i) => {
    const pair = palettes[i % palettes.length];
    const ch = (Array.from(a.label)[0] || '?').replace(/[<>&]/g, '');
    const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">' +
      '<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">' +
      '<stop offset="0" stop-color="' + pair[0] + '"/><stop offset="1" stop-color="' + pair[1] + '"/>' +
      '</linearGradient></defs><rect width="96" height="96" rx="24" fill="url(#g)"/>' +
      '<circle cx="22" cy="18" r="30" fill="rgba(255,255,255,.16)"/>' +
      '<text x="48" y="61" text-anchor="middle" font-family="sans-serif" font-size="42" font-weight="700" fill="#fff">' + ch + '</text></svg>';
    icons[a.pkg] = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  });
  window.__GA_PREVIEW_ICONS__ = icons;
  const games = ['com.tencent.tmgp.dfm', 'com.tencent.tmgp.sgame', 'com.miHoYo.Yuanshen'];
  const q = new URLSearchParams(location.search);
  if (q.get('games')) {
    games.length = 0;
    q.get('games').split(',').forEach(p => games.push(p));
  }
  let cleanPaths = ['/storage/emulated/0/Documents'];
  const cleanPathFixtures = {
    '/storage/emulated/0/Documents': 'dir',
    '/storage/emulated/0/Movie': 'dir',
    '/storage/emulated/0/Download/demo.txt': 'file',
    '/storage/emulated/0/Download/link': 'link',
    '/data/media/0/foo': 'dir'
  };
  const cleanPathRoots = ['/storage/emulated/0', '/data/media/0'];
  const normalizeCleanPath = (input) => {
    let p = String(input == null ? '' : input).trim();
    if (!p) return { err: '路径不能为空' };
    if (p.charAt(0) !== '/') return { err: '仅支持绝对路径' };
    if (/[\x00-\x1f\x7f]/.test(p)) return { err: '路径包含非法字符' };
    if (p.indexOf('//') >= 0) return { err: '路径包含空段' };
    if (p.length > 1 && p.endsWith('/')) p = p.slice(0, -1);
    if (p === '/sdcard' || p.indexOf('/sdcard/') === 0) p = '/storage/emulated/0' + p.slice('/sdcard'.length);
    let base = '';
    cleanPathRoots.forEach(root => {
      if (!base && (p === root || p.indexOf(root + '/') === 0)) base = root;
    });
    if (!base) return { err: '仅支持内部存储路径' };
    if (p === base) return { err: '不能清理存储根目录' };
    const rest = p.slice(base.length + 1);
    const parts = rest.split('/');
    if (!parts.length) return { err: '不能清理存储根目录' };
    if (parts.some(seg => seg === '' || seg === '.' || seg === '..')) return { err: '路径包含非法片段' };
    return { path: base + '/' + parts.join('/') };
  };
  const cleanPathType = (p) => cleanPathFixtures[p] || 'missing';
  const cleanPathsOut = () => cleanPaths.map(p => p + '\t' + cleanPathType(p)).join('\n') + (cleanPaths.length ? '\n' : '');
  const shellWords = (text) => {
    const out = [];
    let cur = '';
    let has = false;
    let quote = '';
    const s = String(text || '');
    for (let i = 0; i < s.length; i++) {
      const ch = s[i];
      if (quote === "'") {
        if (ch === "'") quote = '';
        else cur += ch;
      } else if (quote === '"') {
        if (ch === '"') quote = '';
        else if (ch === '\\' && i + 1 < s.length && /["\\$`]/.test(s[i + 1])) cur += s[++i];
        else cur += ch;
      } else if (ch === "'" || ch === '"') {
        quote = ch;
        has = true;
      } else if (ch === '\\') {
        if (i + 1 < s.length) cur += s[++i];
        has = true;
      } else if (/\s/.test(ch)) {
        if (has) { out.push(cur); cur = ''; has = false; }
      } else {
        cur += ch;
        has = true;
      }
    }
    if (has) out.push(cur);
    return out;
  };
  const cleanPathsRespond = (c) => {
    const marker = '/ctl.sh cleanpaths';
    const idx = c.indexOf(marker);
    const words = shellWords(c.slice(idx + marker.length));
    if (!words.length || (words.length === 1 && words[0] === 'list')) return { out: cleanPathsOut() };
    const action = words[0];
    if (action === 'add' || action === 'remove') {
      if (words.length !== 2) return { out: '', err: 'ERR:invalid_path', code: 1 };
      const norm = normalizeCleanPath(words[1]);
      if (norm.err) return { out: '', err: 'ERR:invalid_path', code: 1 };
      if (action === 'add') {
        if (cleanPaths.includes(norm.path)) return { out: '', err: 'ERR:exists', code: 1 };
        cleanPaths.push(norm.path);
      } else {
        if (!cleanPaths.includes(norm.path)) return { out: '', err: 'ERR:not_found', code: 1 };
        cleanPaths = cleanPaths.filter(p => p !== norm.path);
      }
      return { out: 'OK\n' };
    }
    return { out: '', err: 'ERR:bad_cleanpaths_cmd', code: 1 };
  };
  let clean = true;
  let adbBoot = true;
  let adbOn = 0;
  // DRM ID 模拟状态：默认开启、A 方案、已注入、1 个目标进程。
  const drm = {
    enabled: true,
    scheme: 'A',
    id: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    prop: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    injected: true,
    injectedScheme: 'A',
    target: 1,
    hal: '/vendor/bin/hw/android.hardware.drm@1.4-service.widevine'
  };
  if (q.get('drmtarget') === '0') {
    drm.target = 0;
    drm.injected = false;
    drm.injectedScheme = '';
    drm.prop = '';
    drm.hal = '';
  }
  const randomDrmId = () => {
    const bytes = new Uint8Array(32);
    if (window.crypto && typeof window.crypto.getRandomValues === 'function') window.crypto.getRandomValues(bytes);
    else for (let i = 0; i < bytes.length; i++) bytes[i] = Math.floor(Math.random() * 256);
    return Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
  };
  const drmStatus = () => [
    'ENABLED=' + (drm.enabled ? 1 : 0),
    'SCHEME=' + drm.scheme,
    'ID=' + drm.id,
    'PROP=' + drm.prop,
    'INJECTED=' + (drm.injected ? 1 : 0),
    'INJECTED_SCHEME=' + drm.injectedScheme,
    'TARGET_COUNT=' + drm.target,
    'HAL=' + drm.hal
  ].join('\n') + '\n';
  const drmEnable = () => {
    drm.enabled = true;
    drm.target = 1;
    drm.injected = true;
    drm.injectedScheme = drm.scheme;
    drm.prop = drm.id;
  };
  const drmRespond = (c) => {
    let m;
    if (c.indexOf('/drmid_ctl.sh status') >= 0) return { out: drmStatus() };
    if ((m = c.match(/\/drmid_ctl\.sh\s+scheme\s+([ABab])\s*$/))) {
      drm.scheme = m[1].toUpperCase();
      if (drm.enabled) {
        drm.target = 1;
        drm.injected = true;
        drm.injectedScheme = drm.scheme;
        drm.prop = drm.id;
      }
      return { out: 'OK\n' };
    }
    if ((m = c.match(/\/drmid_ctl\.sh\s+set\s+([0-9a-fA-F]+)\s*$/))) {
      const value = m[1];
      if (!/^[0-9a-fA-F]{2,64}$/.test(value) || value.length % 2 !== 0) {
        return { out: '', err: 'ERR: ID 需为 2–64 位偶数十六进制', code: 1 };
      }
      drm.id = value;
      if (drm.enabled) drm.prop = drm.id;
      return { out: 'OK\n' };
    }
    if (c.indexOf('/drmid_ctl.sh random') >= 0) {
      drm.id = randomDrmId();
      if (drm.enabled) drm.prop = drm.id;
      return { out: 'OK\n' };
    }
    if (c.indexOf('/drmid_ctl.sh reinject') >= 0) {
      if (!drm.enabled) return { out: '', err: 'ERR: DRM 未启用', code: 1 };
      drm.target = 1;
      drm.injected = true;
      drm.injectedScheme = drm.scheme;
      drm.prop = drm.id;
      return { out: 'OK\n' };
    }
    if (/\/drmid_ctl\.sh\s+on\s*$/.test(c)) { drmEnable(); return { out: 'OK\n' }; }
    if (/\/drmid_ctl\.sh\s+off\s*$/.test(c)) {
      drm.enabled = false;
      drm.injected = false;
      drm.injectedScheme = '';
      drm.prop = '';
      return { out: 'OK\n' };
    }
    if (/\/drmid_ctl\.sh\s+tick\s*$/.test(c)) {
      if (drm.enabled && !drm.injected && drm.target > 0) {
        drm.injected = true;
        drm.injectedScheme = drm.scheme;
        drm.prop = drm.id;
      }
      return { out: 'OK\n' };
    }
    return { out: '', err: '模拟环境未实现的 DRM 命令：' + c, code: 1 };
  };

  const tsv = list => list.map(a => a.pkg + '\t' + a.label).join('\n') + '\n';
  const status = () => [
    'RUN=1',
    'AGE=1',
    'CLEAN=' + (clean ? 1 : 0),
    'ADB_BOOT=' + (adbBoot ? 1 : 0),
    'ADB=' + adbOn,
    'ADBD=' + (adbOn ? 'running' : 'stopped'),
    'ADB_ERR='
  ].join('\n') + '\n';
  const device = () => [
    'name=Xiaomi 15',
    'brand=Xiaomi',
    'model=25010PN30C',
    'android=15',
    'sdk=35',
    'arch=arm64-v8a',
    'mem=12.0 GB',
    'module=v2',
    'kernel=6.1.75-android15-8-g3f9c2b1',
    'root=KernelSU',
    'selinux=Enforcing'
  ].join('\n') + '\n';
  const respond = (cmd) => {
    const c = String(cmd || '');
    let m;
    if (c.indexOf('/ctl.sh cleanpaths') >= 0) return cleanPathsRespond(c);
    if (c.indexOf('drmid_ctl.sh') >= 0) return drmRespond(c);
    if (c.indexOf('/ctl.sh apps') >= 0) return { out: tsv(apps) };
    if (c.indexOf('/ctl.sh games') >= 0) return { out: games.map(p => p + '\t' + labelOf(p)).join('\n') + '\n' };
    if ((m = c.match(/\/ctl\.sh setgames(?:\s+(.*))?$/))) {
      games.length = 0;
      (m[1] || '').trim().split(/\s+/).filter(Boolean).forEach(p => { if (!games.includes(p)) games.push(p); });
      return { out: 'OK\n' };
    }
    if (c.indexOf('/ctl.sh status') >= 0) return { out: status() };
    if (c.indexOf('/ctl.sh device') >= 0) return { out: device() };
    if ((m = c.match(/\/ctl\.sh setclean\s+(on|off)/))) { clean = m[1] === 'on'; return { out: 'OK\n' }; }
    if ((m = c.match(/\/ctl\.sh setadbboot\s+(on|off)/))) { adbBoot = m[1] === 'on'; return { out: 'OK\n' }; }
    if (c.indexOf('/ctl.sh cleannow') >= 0) return { out: 'OK\n', delay: 500 };
    if (c.indexOf('/ctl.sh adbnow') >= 0) { adbOn = 0; return { out: 'OK\n' }; }
    return { out: '', err: '模拟环境未实现的命令：' + c, code: 1 };
  };
  window.ksu = {
    exec: function (cmd, opts, cb) {
      const r = respond(cmd);
      const fn = typeof cb === 'function' ? cb : window[cb];
      setTimeout(function () {
        if (typeof fn === 'function') fn(r.code || 0, r.out || '', r.err || '');
      }, r.delay || 70);
    },
    listPackages: function (type) {
      return JSON.stringify(apps.map(function (a) { return a.pkg; }));
    },
    getPackagesInfo: function (pkgsJson) {
      let names = [];
      try { names = JSON.parse(pkgsJson); } catch (e) {}
      if (!Array.isArray(names)) names = apps.map(function (a) { return a.pkg; });
      return JSON.stringify(names.map(function (pkg) {
        return { packageName: pkg, appLabel: labelOf(pkg), versionName: '1.0.0', versionCode: 1, uid: 10000, userId: 0, isSystem: false };
      }));
    }
  };
})();
