'use strict';
// Shared client-identical rendering engine, icon kit, and state for the Pawside feature wizard.
(() => {
  const glyphs = {
    home:'M3 10 12 3l9 7M5.5 8v12h5v-6h3v6h5V8',
    paw:'M6.2 14.7c1.6-1.8 2.9-5 5.8-5s4.2 3.2 5.8 5c2 2.4 1.2 5.5-1.5 5.5-1.7 0-2.8-.9-4.3-.9s-2.6.9-4.3.9c-2.7 0-3.5-3.1-1.5-5.5Z M3 8a1.6 2.3-23 1 0 1.8 4A1.6 2.3-23 1 0 3 8M7.5 3a1.7 2.4-12 1 0 1.2 4.5A1.7 2.4-12 1 0 7.5 3M16.5 3a1.7 2.4 12 1 1-1.2 4.5A1.7 2.4 12 1 1 16.5 3M21 8a1.6 2.3 23 1 1-1.8 4A1.6 2.3 23 1 1 21 8',
    shirt:'M8.5 3a3.5 3.5 0 0 0 7 0L22 6.5l-2 5-3-1.3V21H7V10.2l-3 1.3-2-5Z',
    smile:'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM8.5 10h.1M15.4 10h.1M8.5 14q3.5 4.5 7 0',
    timer:'M20.3 13.2a8.3 8.3 0 1 1-16.6 0 8.3 8.3 0 1 1 16.6 0ZM10 2h4M19 7l1.6-1.6M12 8.5v4.8l2.8 1.6',
    grid:'M3 3h7v7H3ZM14 3h7v7h-7ZM3 14h7v7H3ZM14 14h7v7h-7Z',
    users:'M15 7a3 3 0 1 1-6 0 3 3 0 0 1 6 0ZM6.5 20v-2a5.5 5.5 0 0 1 11 0v2ZM5 5.5a3 3 0 0 0 0 6M1.5 19v-1a4 4 0 0 1 3-4M19 5.5a3 3 0 0 1 0 6M22.5 19v-1a4 4 0 0 0-3-4',
    crown:'M3 6l5 5 4-8 4 8 5-5-2 11H5ZM6 21h12',
    glasses:'M2 15a4 4 0 1 0 8 0 4 4 0 0 0-8 0ZM14 15a4 4 0 1 0 8 0 4 4 0 0 0-8 0ZM2.2 14l2.5-8H7m14.8 8-2.5-8H17M10 14q2-2 4 0',
    medal:'M8 13 6 22l6-3 6 3-2-9M18.5 9a6.5 6.5 0 1 1-13 0 6.5 6.5 0 1 1 13 0ZM10 9l1.5 1.5L14 8',
    heart:'M12 21C8 17.7 2 13.4 2 8.7A5.5 5.5 0 0 1 12 5.4 5.5 5.5 0 0 1 22 8.7C22 13.4 16 17.7 12 21Z',
    undo:'M9 5 3 11l6 6M3 11h12a6 6 0 0 1 6 6v2',
    dice:'M6 3h12q3 0 3 3v12q0 3-3 3H6q-3 0-3-3V6q0-3 3-3ZM7.4 7.5h.2M16.4 7.5h.2M12 12h.1M7.4 16.5h.2M16.4 16.5h.2',
    hanger:'M9 6a3 3 0 1 1 5 2l-2 2v1L2 17v2h20v-2l-10-6',
    sun:'M16.5 12a4.5 4.5 0 1 1-9 0 4.5 4.5 0 1 1 9 0ZM12 2v2M2 12h2M12 20v2M20 12h2M5 5l1.5 1.5M19 5l-1.5 1.5M5 19l1.5-1.5M19 19l-1.5-1.5',
    moon:'M21 14a9.5 9.5 0 1 1-11-11 8.2 8.2 0 0 0 11 11Z',
    wind:'M2 8h9a3 3 0 1 0-3-3M2 12h17a3 3 0 1 0-3-3M5 16h8a3 3 0 1 1-3 3',
    hand:'M6 13V6a1.5 1.5 0 1 1 3 0v5-7a1.5 1.5 0 1 1 3 0v7-6a1.5 1.5 0 1 1 3 0v6-4a1.5 1.5 0 1 1 3 0v4l1 3a6.5 6.5 0 0 1-6.5 8c-4 0-6-3-8-6l-2-3c-1-2 .5-3 2-2Z',
    keyboard:'M4 5h16q2 0 2 2v10q0 2-2 2H4q-2 0-2-2V7q0-2 2-2ZM6 9h.1m3.9 0h.1m3.9 0h.1m3.9 0h.1M6 12h.1m3.9 0h.1m3.9 0h.1m3.9 0h.1M8 15.5h8',
    sparkles:'m9 3 1.8 6.2L17 11l-6.2 1.8L9 19l-1.8-6.2L1 11l6.2-1.8ZM18 2v5m-2.5-2.5h5M19 15v6m-3-3h6',
    refresh:'M4 12a8 8 0 0 1 14.8-4.3L21 11M21 5v6h-6M20 13a8 8 0 0 1-14.8 3.3L3 13m0 6v-6h6',
    walk:'M16 4a1.8 1.8 0 1 1-3.6 0A1.8 1.8 0 1 1 16 4ZM5 13l2-4 5-1 4 5h4M12 8l-2 6 5 3 1 5M10 14l-2 5-4 2',
    check:'m4 12 5 5L20 6', x:'M6 6l12 12M6 18 18 6',
    star:'m12 2 3 6.4 7 1-5 5 .9 7L12 18l-6 3.4 1-7-5-5 7-1Z',
    camera:'M8 6l1.5-3h5L16 6h4a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2ZM16 13a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z',
    play:'M6 3.5v17L20 12Z', pause:'M7.5 5v14M16.5 5v14',
    image:'M3 3h18v18H3ZM3 17l5-5 6 6 3-3 4 4M17 8a2 2 0 1 1-4 0 2 2 0 1 1 4 0Z',
    wand:'m3 18 12-12 3 3L6 21ZM12 9l3 3M6 2v5M3.5 4.5h5M19 14v6m-3-3h6',
    sliders:'M3 7h4m4 0h10M3 17h10m4 0h4M11 7a2 2 0 1 1-4 0 2 2 0 1 1 4 0ZM17 17a2 2 0 1 1-4 0 2 2 0 1 1 4 0Z',
    pencil:'M4 16 17 3l4 4L8 20l-5 1ZM14 6l4 4', plus:'M5 12h14M12 5v14', minus:'M5 12h14',
    download:'M12 3v12m-5-5 5 5 5-5M3 15v5h18v-5',
    'rotate-ccw':'M3 4v6h6M3 10a9 9 0 1 1 1 7',
    'arrow-left-right':'M21 7H3m5-5L3 7l5 5M3 17h18m-5 5 5-5-5-5',
    palette:'M12 2a10 10 0 0 0 0 20c5 0-1-7 5-7 8 0 5-13-5-13ZM7 10h.2M11 6.5h.2M16 8.5h.2',
    gift:'M3 9h18v4H3ZM5 13v8h14v-8M12 9v12M12 9C0 8 6-2 12 9c6-11 12-1 0 0Z',
    speaker:'M3 9h4l5-5v16l-5-5H3ZM16 9q3 3 0 6M19 5.5q6 6.5 0 13',
    muted:'M3 9h4l5-5v16l-5-5H3ZM16 10l5 5m-5 0 5-5',
    snack:'M6 3v8q3 3 6 0V3M9 3v18M19 21V3q-4 2-4 11h4',
    stretch:'M2 8V3h5M2 3l7 7m13-2V3h-5m5 0-7 7M2 16v5h5m-5 0 7-7m13 2v5h-5m5 0-7-7',
    jump:'M3 19Q10-7 20 10m-6 1 7 1-1-7M17 19h4',
    tongue:'M5 4h14q4 6 0 10l-3 1M5 4q-4 6 0 10l3 1M12 17v-4m-4-1v5a4 4 0 0 0 8 0v-5M9 8h.1m5.9 0h.1'
  };

  function icon(name, size = 18) {
    const path = glyphs[name] || glyphs.paw;
    return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${name === 'pause' ? 3.2 : 1.9}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false"><path d="${path}"/></svg>`;
  }

  const PETS = [
    { id: 0, key: 'bai', name: '小白', breed: '萨摩耶', ratio: 1.34, dog: true },
    { id: 1, key: 'liu', name: '66',  breed: '孟加拉豹猫', ratio: 0.94, dog: false },
    { id: 2, key: 'fan', name: '饭团', breed: '暹罗猫', ratio: 0.96, dog: false }
  ];

  const ACTIVITIES = [
    { id: 1, title: '舔鼻子', icon: 'tongue', dur: 1.4 },
    { id: 2, title: '伸懒腰', icon: 'stretch', dur: 2.05 },
    { id: 3, title: '跳扑', icon: 'jump', dur: 1.5 },
    { id: 4, title: '露肚皮', icon: 'rotate-ccw', dur: 2.6 },
    { id: 5, title: '喂零食', icon: 'snack', dur: 2.3 },
    { id: 6, title: '摸摸头', icon: 'heart', dur: 2.3 }
  ];

  const sheets = ['', '-motion', '-hunt', '-flow', '-back-sleep', '-side-sleep', '-between'];
  const IMG = Object.create(null);
  const loading = new Map();
  const previews = new Map();
  const lookCache = new Set();
  const listeners = new Set();
  let repaintScheduled = false;

  const state = {
    rosterMask: 7,
    looks: [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]],
    autoGlasses: true,
    night: false,
    audible: false,
    expandedMotion: true,
    editPet: 0,
    fashionPoints: 0,
    playCount: 0,
    focus: {
      active: false,
      paused: false,
      minutes: 25,
      totalSec: 25 * 60,
      remainingSec: 25 * 60,
      endAt: 0,
      completedSec: 0,
      rounds: 0
    }
  };

  function onArtChanged(fn) {
    listeners.add(fn);
    return () => listeners.delete(fn);
  }
  function notifyArtChanged() {
    if (repaintScheduled) return;
    repaintScheduled = true;
    requestAnimationFrame(() => {
      repaintScheduled = false;
      listeners.forEach(fn => { try { fn(); } catch { /* ignore */ } });
    });
  }

  function loadImg(key, path) {
    if (lookCache.delete(key)) lookCache.add(key);
    if (IMG[key]) return Promise.resolve(IMG[key]);
    if (loading.has(key)) return loading.get(key);
    const promise = new Promise((resolve, reject) => {
      const image = new Image();
      image.decoding = 'async';
      image.onload = () => {
        IMG[key] = image;
        if (path.includes('/looks/')) {
          const cell = document.createElement('canvas');
          cell.width = cell.height = 192;
          cell.getContext('2d').drawImage(image, 0, 0, 192, 192, 0, 0, 192, 192);
          previews.set(key, cell);
          lookCache.add(key);
          if (lookCache.size > 18) {
            const oldest = lookCache.values().next().value;
            lookCache.delete(oldest);
            delete IMG[oldest];
          }
        }
        loading.delete(key);
        notifyArtChanged();
        resolve(image);
      };
      image.onerror = () => {
        loading.delete(key);
        reject(new Error('素材加载失败，请刷新重试'));
      };
      image.src = path;
    });
    promise.catch(() => {});
    loading.set(key, promise);
    return promise;
  }

  function loadBase(pet, group) {
    const key = PETS[pet].key + sheets[group];
    return loadImg(key, `./assets/${key}.webp`);
  }
  function loadLayer(pet, item) {
    const key = `${pet}-${item}`;
    return loadImg(key, `./assets/looks/${key}.webp`);
  }
  function loadSky() {
    return Promise.all([
      loadImg('day', './assets/day.webp'),
      loadImg('night', './assets/night.webp')
    ]);
  }
  function ensurePetArt(pet, look = getLook(pet)) {
    const groups = pet === 0 ? [0, 1, 2, 3, 4, 5, 6] : [0, 1, 2, 3, 6];
    return Promise.all([
      ...groups.map(g => loadBase(pet, g)),
      ...look.filter(Boolean).map(item => loadLayer(pet, item)),
      loadSky()
    ]);
  }

  function getLook(pet) {
    return state.looks[pet].slice();
  }
  function desktopLook(pet) {
    const look = getLook(pet);
    if (state.autoGlasses && state.focus.active && !state.focus.paused && !look[2]) {
      look[2] = 14;
    }
    return look;
  }
  function setLook(pet, look) {
    state.looks[pet] = look.slice();
    look.filter(Boolean).forEach(item => loadLayer(pet, item));
    notifyArtChanged();
  }
  function activePetIds() {
    return PETS.filter(p => state.rosterMask & (1 << p.id)).map(p => p.id);
  }

  function gaitFrame(phase, running) {
    const i = Math.floor(phase * 8) % 8;
    const between = state.expandedMotion && (i & 1);
    return (between ? (running ? 54 : 50) : (running ? 16 : 4)) + (i >> 1);
  }

  function drawDressed(ctx, pet, frame, cx, footY, size, facing = 1, look = getLook(pet)) {
    if (pet !== 0 && frame >= 48 && frame < 50) frame = 11;
    const group = frame >= 50 ? 6 : frame >= 48 ? frame - 44 : Math.floor(frame / 12);
    const id = PETS[pet].key + sheets[group];
    if (!IMG[id]) {
      loadBase(pet, group);
      if (frame === 0) return;
      return drawDressed(ctx, pet, 0, cx, footY, size, facing, look);
    }
    const cell = frame >= 50 ? frame - 50 : frame < 48 ? frame % 12 : 0;
    ctx.save();
    ctx.translate(cx, footY - 302 * size / 320);
    ctx.scale(facing, 1);
    ctx.drawImage(IMG[id], (cell % 4) * 320, Math.floor(cell / 4) * 320, 320, 320, -size / 2, 0, size, size);
    if (frame < 48 || frame >= 50) {
      for (const item of look) {
        if (!item) continue;
        const key = `${pet}-${item}`;
        const image = (frame === 0 && previews.get(key)) || IMG[key];
        if (image) {
          ctx.drawImage(image, (frame % 8) * 192, Math.floor(frame / 8) * 192, 192, 192, -size / 2, 0, size, size);
          if (lookCache.delete(key)) lookCache.add(key);
        } else {
          loadLayer(pet, item);
        }
      }
    }
    ctx.restore();
  }

  function drawGrounding(ctx, x, y, scale, lift = 0) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(40 * scale * Math.max(0.55, 1 - lift / 48), 7.3 * scale);
    const shade = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
    shade.addColorStop(0, 'rgba(42,28,13,.42)');
    shade.addColorStop(0.62, 'rgba(32,22,13,.22)');
    shade.addColorStop(1, 'rgba(32,22,13,0)');
    ctx.fillStyle = shade;
    ctx.fillRect(-1, -1, 2, 2);
    ctx.restore();
  }

  function drawSkyBackground(ctx, w, h, dusk) {
    const drawCover = (im, alpha) => {
      if (!im || !im.complete || !im.naturalWidth || alpha <= 0.004) return;
      const ir = im.naturalWidth / im.naturalHeight;
      const cr = w / h;
      let dw = w, dh = h, dx = 0, dy = 0;
      if (cr > ir) { dh = w / ir; dy = (h - dh) * 0.55; }
      else { dw = h * ir; dx = (w - dw) * 0.5; }
      ctx.save();
      ctx.globalAlpha = alpha;
      ctx.drawImage(im, dx, dy, dw, dh);
      ctx.restore();
    };
    ctx.fillStyle = dusk > 0.5 ? '#1b2638' : '#7eb474';
    ctx.fillRect(0, 0, w, h);
    drawCover(IMG.day, 1);
    drawCover(IMG.night, dusk);
  }

  const ease = x => { x = Math.max(0, Math.min(1, x)); return x * x * (3 - 2 * x); };

  function sampleActivityFrame(act, pet, u, dir) {
    if (act === 1) return { frame: ((u >= 0.23 && u < 0.43) || (u >= 0.55 && u < 0.71)) ? 15 : ((u >= 0.71 && u < 0.82) ? 1 : 0), size: 107, facing: 1, x: 0, lift: 0 };
    if (act === 2) {
      const t = Math.min(u, 1 - u);
      if (t < 0.055) return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
      if (t < 0.13) return { frame: 12, size: 105, facing: dir, x: 0, lift: 0 };
      if (t < 0.21) return { frame: 13, size: 113, facing: dir, x: 0, lift: 0 };
      if (t < 0.28) return { frame: 21, size: 119, facing: dir, x: 0, lift: 0 };
      return { frame: 20, size: 125, facing: dir, x: 0, lift: 0 };
    }
    if (act === 3) {
      if (u < 0.055 || u > 0.95) return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
      if (u < 0.13 || u > 0.86) return { frame: 12, size: 105, facing: dir, x: 0, lift: 0 };
      if (u < 0.19 || u > 0.79) return { frame: 13, size: 113, facing: dir, x: 0, lift: 0 };
      if (u < 0.31 || u > 0.71) return { frame: 21, size: 119, facing: dir, x: 0, lift: 0 };
      const t = (u - 0.31) / 0.40, arc = 4 * t * (1 - t);
      const h = pet === 0 ? 16 : (pet === 1 ? 22 : 18);
      return { frame: 22, size: 107, facing: dir, x: dir * 5 * arc, lift: h * arc };
    }
    if (act === 4) {
      const t = Math.min(u, 1 - u);
      if (t < 0.055) return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
      if (t < 0.12) return { frame: 12, size: 105, facing: dir, x: 0, lift: 0 };
      if (t < 0.20) return { frame: 21, size: 117, facing: dir, x: 0, lift: 0 };
      if (t < 0.28) return { frame: 10, size: 115, facing: pet === 2 ? dir : -dir, x: 0, lift: 0 };
      return { frame: 23, size: 116, facing: -dir, x: dir * 4 * Math.sin((u - 0.5) * Math.PI * 2), lift: 0 };
    }
    if (act === 5) return { frame: u < 0.20 ? 0 : (u < 0.47 ? 14 : (u < 0.72 ? 15 : (u < 0.86 ? 1 : 0))), size: 107, facing: 1, x: 0, lift: 0 };
    if (act === 6) return { frame: (u >= 0.20 && u < 0.44) || (u >= 0.56 && u < 0.82) ? 1 : 0, size: 108, facing: pet === 1 ? -dir : dir, x: 0, lift: 0 };
    return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
  }

  function drawStageHeart(ctx, x, y, s, op) {
    if (op <= 0.01 || s <= 0.05) return;
    ctx.save();
    ctx.globalAlpha = op;
    ctx.translate(x, y);
    ctx.scale(s, s);
    ctx.beginPath();
    ctx.moveTo(0, 7);
    ctx.bezierCurveTo(-15, -2.5, -6, -11, 0, -3.5);
    ctx.bezierCurveTo(6, -11, 15, -2.5, 0, 7);
    ctx.closePath();
    ctx.lineWidth = 3;
    ctx.strokeStyle = '#fff';
    ctx.stroke();
    ctx.fillStyle = '#f54c6b';
    ctx.fill();
    ctx.restore();
  }

  function drawStageStar(ctx, x, y, r, op) {
    if (op <= 0.01 || r <= 0.3) return;
    ctx.save();
    ctx.globalAlpha = op;
    ctx.translate(x, y);
    ctx.fillStyle = '#ffd94a';
    ctx.strokeStyle = '#fff';
    ctx.lineWidth = 1.6;
    ctx.beginPath();
    for (let i = 0; i < 8; i++) {
      const a = i * Math.PI / 4, rad = i % 2 === 0 ? r : r * 0.35;
      if (i === 0) ctx.moveTo(Math.cos(a) * rad, Math.sin(a) * rad);
      else ctx.lineTo(Math.cos(a) * rad, Math.sin(a) * rad);
    }
    ctx.closePath();
    ctx.stroke();
    ctx.fill();
    ctx.restore();
  }

  function drawStageActivityFX(ctx, pet, act, u, cx, footY, unit) {
    if (u <= 0 || u >= 1) return;
    const dir = pet === 1 ? -1 : 1;
    const baseY = footY - 40 * unit;
    if (act === 5) {
      const mx = cx + (pet === 0 ? 7.5 : (pet === 1 ? -1.7 : 5)) * unit;
      if (u < 0.47) {
        const a = ease((u - 0.17) / 0.23), bite = ease((u - 0.40) / 0.07);
        const tx = mx + dir * (28 * (1 - a * a) + 3 * (1 - bite)) * unit;
        const ty = baseY + (8 + (-31 - 8) * a - 34 * a * (1 - a)) * unit;
        const sz = ease(u / 0.08) * (1 - bite) * (1 - 0.21 * a) * unit;
        ctx.save();
        ctx.globalAlpha = ease(u / 0.06);
        ctx.translate(tx, ty);
        ctx.fillStyle = '#f3a447';
        ctx.strokeStyle = '#fff';
        ctx.lineWidth = 2.6 * unit;
        ctx.beginPath();
        ctx.ellipse(0, 0, 10 * sz / unit, 5.5 * sz / unit, 0, 0, Math.PI * 2);
        ctx.stroke();
        ctx.fill();
        ctx.restore();
      }
      const ht = (u - 0.56) / 0.43;
      if (ht > 0 && ht < 1) {
        drawStageHeart(ctx, cx + dir * (20 + 8 * ht) * unit, baseY - (48 + 20 * (1 - (1 - ht) * (1 - ht))) * unit, unit * ease(ht / 0.22), ease(ht / 0.16) * ease((1 - ht) / 0.29));
      }
      const gt = (u - 0.68) / 0.20;
      if (gt > 0 && gt < 1) {
        drawStageStar(ctx, cx + dir * 13 * unit, baseY - (60 + 5 * gt) * unit, 6 * unit * Math.sin(gt * Math.PI), Math.sin(gt * Math.PI));
      }
    } else if (act === 6) {
      const x = cx + (pet === 0 ? 6 : (pet === 1 ? -10 : 8)) * unit;
      const y = baseY + (pet === 0 ? -48 : -50) * unit;
      const t = Math.max(0, Math.min(1, (u - 0.095) / 0.75));
      const a = Math.cos(Math.PI * 2 * t), push = 1 - a * a;
      const show = ease(u / 0.14) * ease((0.96 - u) / 0.15);
      const px = x - dir * 14 * a * unit, py = y + (-11 + 9 * push - 8 * (1 - show)) * unit;
      if (show > 0.05) {
        ctx.save();
        ctx.globalAlpha = show;
        ctx.translate(px, py);
        ctx.scale(unit * show, unit * show);
        ctx.fillStyle = '#fff2e1';
        ctx.strokeStyle = '#8d604c';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.ellipse(0, 2, 8.5, 6.5, 0, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        for (const k of [-1, 0, 1]) {
          ctx.beginPath(); ctx.ellipse(k * 6.5, -6.5 + 2.5 * Math.abs(k), 3.6, 4.2, 0, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
          ctx.fillStyle = '#ffab9b';
          ctx.beginPath(); ctx.ellipse(k * 6.5, -6.2 + 2.5 * Math.abs(k), 2, 2.3, 0, 0, Math.PI * 2); ctx.fill();
          ctx.fillStyle = '#fff2e1';
        }
        ctx.fillStyle = '#f65a79';
        ctx.beginPath(); ctx.ellipse(0, 3, 4.5, 3.2, 0, 0, Math.PI * 2); ctx.fill();
        ctx.restore();
      }
      for (let k = 0; k < 2; k++) {
        const side = k === 0 ? dir : -dir, age = u - k * 0.375;
        const ht = (age - 0.214) / 0.408;
        if (ht > 0 && ht < 1) {
          drawStageHeart(ctx, x - side * (17 + 8 * ht) * unit, y - (20 * (1 - (1 - ht) * (1 - ht))) * unit, unit * (k === 0 ? 0.9 : 1.1) * ease(ht / 0.22), ease(ht / 0.16) * ease((1 - ht) / 0.29));
        }
        const gt = (age - 0.18) / 0.24;
        if (gt > 0 && gt < 1) {
          drawStageStar(ctx, x + side * 8 * unit, y - 4 * gt * unit, 5 * unit * Math.sin(gt * Math.PI), Math.sin(gt * Math.PI));
        }
      }
    }
  }

  function drawAvatar(canvas, pet) {
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    const w = canvas.width;
    ctx.clearRect(0, 0, w, w);
    ctx.imageSmoothingQuality = 'high';
    drawDressed(ctx, pet, 0, w / 2, w * 1.35, w * 1.39, 1, desktopLook(pet));
  }

  // Pet voice audio (loaded only after user enables sound)
  const clips = new Map();
  let playingAudio = null;
  function playVoice(petIdOrKey) {
    if (!state.audible) return;
    const key = typeof petIdOrKey === 'number' ? PETS[petIdOrKey]?.key : petIdOrKey;
    if (!key) return;
    if (!clips.has(key)) clips.set(key, new Audio(`./assets/${key}.wav`));
    playingAudio?.pause();
    playingAudio = clips.get(key);
    playingAudio.currentTime = 0;
    playingAudio.volume = 0.45;
    playingAudio.play().catch(() => {});
  }

  // Toast helper
  let toastTimer = 0;
  function showToast(msg) {
    const el = document.getElementById('toast');
    if (!el || !msg) return;
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2500);
  }

  // Trigger browser download from Blob
  function downloadBlob(blob, filename) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1500);
  }

  // The homepage and the full playground share these starter outfits.
  const starterLooks = {
    plain: [0, 0, 0, 0],
    scholar: [7, 10, 14, 0],
    sailor: [3, 12, 0, 20],
    royal: [6, 13, 0, 21]
  };

  window.PawEngine = {
    starterLooks,
    icon, PETS, ACTIVITIES, IMG, state,
    onArtChanged, notifyArtChanged, loadImg, loadBase, loadLayer, loadSky, ensurePetArt,
    getLook, desktopLook, setLook, activePetIds, gaitFrame,
    drawDressed, drawGrounding, drawSkyBackground, drawAvatar,
    sampleActivityFrame, drawStageHeart, drawStageStar, drawStageActivityFX,
    playVoice, showToast, downloadBlob
  };
})();
