'use strict';
const PETS = [
  { id: 0, key: 'bai', name: '小白', breed: '萨摩耶 ♀', badge: '狗狗', ratio: 1.34, dog: true },
  { id: 1, key: 'liu', name: '66',  breed: '孟加拉豹猫 ♀', badge: '猫咪', ratio: 0.94, dog: false },
  { id: 2, key: 'fan', name: '饭团', breed: '暹罗猫 ♀', badge: '猫咪', ratio: 0.96, dog: false },
];
const BASE_ACTIONS = ['待机','奔跑','拍爪','翻滚','打字','睡觉','叫声'];
const SHIFT_DESCS = [
  '三种换班剧情随机轮演，每次都有惊喜',
  '贴脸低头怒目对峙、互怼拍爪赶下班',
  '嗅闻贴贴、挥爪击掌的温暖交接',
  '拍醒犯困的前辈，伸个懒腰再去补觉',
];
const ACTIVITIES = [
  { id: 1, title: '舔鼻子', dur: 1.4 },
  { id: 2, title: '伸懒腰', dur: 2.05 },
  { id: 3, title: '跳扑', dur: 1.5 },
  { id: 4, title: '露肚皮', dur: 2.6 },
  { id: 5, title: '喂零食', dur: 2.3 },
  { id: 6, title: '摸摸头', dur: 2.3 },
];
function gaitFrame(phase,running) {
  const i=Math.floor(phase*8)%8;
  const between=appState.expandedMotion && (i&1);
  return (between ? (running?54:50) : (running?16:4)) + (i>>1);
}
const FRAME_GROUPS = [
  { key: '', title: '第1组 · 基础姿态', names: ['坐姿','眨眼','半抬爪','挥爪','步行1','步行2','步行3','步行4','左拍键','右拍键','趴下','熟睡'] },
  { key: '-motion', title: '第2组 · 动态奔跑', names: ['转身','站立','叫声','舔鼻','奔跑1','奔跑2','奔跑3','奔跑4','伸懒腰','伏低','跃起','露肚皮'] },
  { key: '-hunt', title: '第3组 · 追扑狩猎', names: ['俯视','潜行','轻拍','扑打','蓄力','飞扑','按住','轻嗅','抬头','挥拍','伸手','腾空'] },
  { key: '-flow', title: '第4组 · 流畅衔接', names: ['正视','微侧','三七侧','全侧','弯腰','轻推','落地','起身','横扫','收爪','小憩','端坐'] },
  { key: '-between', title: '第5组 · 动作扩帧', names: ['步行1','步行2','步行3','步行4','跑步1','跑步2','跑步3','跑步4','刹车','转向','斜侧','近正面'] },
];

let appState = {
  rosterMask: 7, portable: false, autoGlasses: true, looks: PETS.map(() => [0,0,0,0]), corner: 0, size: 0, tempo: 0,
  keyboard: false, quiet: true, allowSpin: true, outlined: false, optionTouch: true, pawCursorEnabled: false,
  autostart: false, desktopHidden: false, skyMode: 0, activeToy: 'none',
  shiftStyle: 0, shiftAutoMinutes: 0, shiftAnimateOnSwitch: true, shiftSoundEnabled: true,
  isShifting: false, shiftNextText: '',
  focus: { active: false, paused: false, minutes: 25, remaining: 0, progress: 0, clock: '25:00' },
  today: { minutes: 0, rounds: 0, catches: 0, pets: 0, snacks: 0, playCount: 0 },
  week: [],
  voices: [
    { custom: false, duration: 0.85, bars: Array(28).fill(35) },
    { custom: false, duration: 0.72, bars: Array(28).fill(35) },
    { custom: false, duration: 0.90, bars: Array(28).fill(35) },
  ]
};

let customMinutes = 25;
let chartMetric = 'minutes';
let detailPet = null;
let detailTab = 'showcase';
let detailAction = 0;
let detailActivity = 0;
let detailActStart = -100;
let detailAutoplay = false;
let detailAutoTimer = 0;
let detailFrameGroup = 0;

const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const IMG = Object.create(null);
const sheets = ['', '-motion', '-hunt', '-flow', '-back-sleep', '-side-sleep', '-between'];
const loading = new Map();
const previews = new Map();
const cache = new Set();
let repaintId = 0;
function artChanged() {
  if (repaintId) return;
  repaintId = requestAnimationFrame(() => {
    repaintId = 0;
    drawAllAvatars();
    if (detailTab === 'frames' && detailPet !== null) drawFrames();
    if (currentPage==='wardrobe') PawWardrobe.refresh();
    if (currentPage==='stickers') PawStickers.refresh();
    wakeStage();
  });
}
function loadImg(key, path) {
  if (cache.delete(key)) cache.add(key);
  if (IMG[key]) return Promise.resolve(IMG[key]);
  if (loading.has(key)) return loading.get(key);
  const promise = new Promise((resolve,reject) => {
    const image = new Image();
    image.onload = () => {
      IMG[key] = image;
      if (path.startsWith('/looks/')) {
        // Lookbook tiles need only the sitting pose. Keep it even when the full sheet ages out.
        const cell = document.createElement('canvas');
        cell.width = cell.height = 192;
        cell.getContext('2d').drawImage(image,0,0,192,192,0,0,192,192);
        previews.set(key,cell);
        cache.add(key);
        if (cache.size>12) {
          const first = cache.values().next().value;
          cache.delete(first);
          delete IMG[first];
        }
      }
      loading.delete(key);
      artChanged();
      resolve(image);
    };
    image.onerror = () => {
      loading.delete(key);
      reject(new Error('素材加载失败，请重新打开爪爪'));
    };
    image.src = path;
  });
  // Most draws are synchronous previews. Export callers await the original promise.
  promise.catch(e => showToast(e.message));
  loading.set(key,promise);
  return promise;
}
function loadBase(pet,group) {
  const key = PETS[pet].key + sheets[group];
  return loadImg(key, '/portraits/'+key+'.png');
}
function loadLayer(pet,item) {
  const key = pet+'-'+item;
  return loadImg(key, '/looks/'+key+'.png');
}
function ensurePetArt(pet,look=getLook(pet)) {
  return Promise.all([
    ...(pet===0?[0,1,2,3,4,5,6]:[0,1,2,3,6]).map(i => loadBase(pet,i)),
    ...look.filter(Boolean).map(item => loadLayer(pet,item)),
    loadImg('day','/meadow/Day.png'),loadImg('night','/meadow/Night.png')
  ]);
}
function getLook(pet) { return appState.looks[pet].slice(); }
function desktopLook(pet) {
  const look = getLook(pet);
  if (appState.autoGlasses && appState.focus.active && !appState.focus.paused && !look[2]) look[2]=14;
  return look;
}
function setLook(pet,look) {
  appState.looks[pet]=look.slice();
  const [outfit,neck,eyes,hat]=look;
  send({cmd:'setLook',pet,outfit,neck,eyes,hat});
  drawAllAvatars();
}
function drawDressed(ctx,pet,frame,cx,footY,size,facing=1,look=getLook(pet)) {
  if (pet!==0 && frame>=48 && frame<50) frame=11;
  const group = frame>=50 ? 6 : frame>=48 ? frame-44 : Math.floor(frame/12);
  const id = PETS[pet].key+sheets[group];
  if (!IMG[id]) {
    loadBase(pet,group);
    if (frame===0) return;
    return drawDressed(ctx,pet,0,cx,footY,size,facing,look);
  }
  const cell = frame>=50 ? frame-50 : frame<48 ? frame%12 : 0;
  ctx.save();
  ctx.translate(cx,footY-302*size/320);
  ctx.scale(facing,1);
  ctx.drawImage(IMG[id],cell%4*320,Math.floor(cell/4)*320,320,320,-size/2,0,size,size);
  if (frame<48 || frame>=50) for (const item of look) {
    if (!item) continue;
    const key = pet+'-'+item;
    const image = (frame===0 && previews.get(key)) || IMG[key];
    if (image) {
      ctx.drawImage(image,frame%8*192,Math.floor(frame/8)*192,192,192,-size/2,0,size,size);
      if (cache.delete(key)) cache.add(key);
    } else loadLayer(pet,item);
  }
  ctx.restore();
}
function drawAllAvatars() {
  document.querySelectorAll('canvas[data-avatar]').forEach(canvas => {
    if (!canvas.offsetWidth) return;
    const ctx=canvas.getContext('2d'), w=canvas.width;
    const pet = Number(canvas.dataset.avatar);
    ctx.clearRect(0,0,w,w);
    ctx.imageSmoothingQuality='high';
    const bust = canvas.classList.contains('bust');
    drawDressed(ctx,pet,0,w/2,bust?w*1.35:w*.96,bust?w*1.39:w,1,desktopLook(pet));
  });
}
function activePetIds() {
  return PETS.filter(p => appState.rosterMask & (1 << p.id)).map(p=>p.id);
}
function rosterTitle() {
  const names = activePetIds().map(i => PETS[i].name);
  return names.length===3 ? '全队' : names.join('、');
}
function triggerStage(id) {
  meadow.firefly = null;
  meadow.act = id;
  meadow.actStart = performance.now()/1000;
  meadow.actDur = ACTIVITIES[id-1]?.dur || 1.55;
  wakeStage();
}
function drawGrounding(ctx,x,y,scale,lift=0) {
  ctx.save();
  ctx.translate(x,y);
  ctx.scale(40*scale*Math.max(.55,1-lift/48),7.3*scale);
  const shade=ctx.createRadialGradient(0,0,0,0,0,1);
  shade.addColorStop(0,'rgba(42,28,13,.42)');
  shade.addColorStop(.62,'rgba(32,22,13,.22)');
  shade.addColorStop(1,'rgba(32,22,13,0)');
  ctx.fillStyle=shade;
  ctx.fillRect(-1,-1,2,2);
  ctx.restore();
}
let stageFrame=0, stageLast=0, stageTimer=0;
function wakeStage() {
  clearTimeout(stageTimer);
  if (!stageFrame && !document.hidden &&
      (currentPage==='home' || (detailPet!==null && detailTab==='showcase'))) {
    stageFrame=requestAnimationFrame(renderMeadow);
  }
}


const ease = x => { x = Math.max(0, Math.min(1, x)); return x * x * (3 - 2 * x); };
function sampleActivityFrame(act, pet, u, dir) {
  if (act === 1) return { frame: ((u >= .23 && u < .43) || (u >= .55 && u < .71)) ? 15 : ((u >= .71 && u < .82) ? 1 : 0), size: 107, facing: 1, x: 0, lift: 0 };
  if (act === 2) {
    const t = Math.min(u, 1 - u);
    if (t < .055) return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
    if (t < .13) return { frame: 12, size: 105, facing: dir, x: 0, lift: 0 };
    if (t < .21) return { frame: 13, size: 113, facing: dir, x: 0, lift: 0 };
    if (t < .28) return { frame: 21, size: 119, facing: dir, x: 0, lift: 0 };
    return { frame: 20, size: 125, facing: dir, x: 0, lift: 0 };
  }
  if (act === 3) {
    if (u < .055 || u > .95) return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
    if (u < .13 || u > .86) return { frame: 12, size: 105, facing: dir, x: 0, lift: 0 };
    if (u < .19 || u > .79) return { frame: 13, size: 113, facing: dir, x: 0, lift: 0 };
    if (u < .31 || u > .71) return { frame: 21, size: 119, facing: dir, x: 0, lift: 0 };
    const t = (u - .31) / .40, arc = 4 * t * (1 - t);
    const h = pet === 0 ? 16 : (pet === 1 ? 22 : 18);
    return { frame: 22, size: 107, facing: dir, x: dir * 5 * arc, lift: h * arc };
  }
  if (act === 4) {
    const t = Math.min(u, 1 - u);
    if (t < .055) return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
    if (t < .12) return { frame: 12, size: 105, facing: dir, x: 0, lift: 0 };
    if (t < .20) return { frame: 21, size: 117, facing: dir, x: 0, lift: 0 };
    if (t < .28) return { frame: 10, size: 115, facing: pet === 2 ? dir : -dir, x: 0, lift: 0 };
    return { frame: 23, size: 116, facing: -dir, x: dir * 4 * Math.sin((u - .5) * Math.PI * 2), lift: 0 };
  }
  if (act === 5) return { frame: u < .20 ? 0 : (u < .47 ? 14 : (u < .72 ? 15 : (u < .86 ? 1 : 0))), size: 107, facing: 1, x: 0, lift: 0 };
  if (act === 6) return { frame: (u >= .20 && u < .44) || (u >= .56 && u < .82) ? 1 : 0, size: 108, facing: pet === 1 ? -dir : dir, x: 0, lift: 0 };
  return { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
}

function drawStageHeart(ctx, x, y, s, op) {
  if (op <= 0.01 || s <= 0.05) return;
  ctx.save(); ctx.globalAlpha = op; ctx.translate(x, y); ctx.scale(s, s);
  ctx.beginPath(); ctx.moveTo(0, 7);
  ctx.bezierCurveTo(-15, -2.5, -6, -11, 0, -3.5);
  ctx.bezierCurveTo(6, -11, 15, -2.5, 0, 7); ctx.closePath();
  ctx.lineWidth = 3; ctx.strokeStyle = '#fff'; ctx.stroke();
  ctx.fillStyle = '#f54c6b'; ctx.fill(); ctx.restore();
}

function drawStageStar(ctx, x, y, r, op) {
  if (op <= 0.01 || r <= 0.3) return;
  ctx.save(); ctx.globalAlpha = op; ctx.translate(x, y);
  ctx.fillStyle = '#ffd94a'; ctx.strokeStyle = '#fff'; ctx.lineWidth = 1.6;
  ctx.beginPath();
  for (let i = 0; i < 8; i++) {
    const a = i * Math.PI / 4, rad = i % 2 === 0 ? r : r * 0.35;
    if (i === 0) ctx.moveTo(Math.cos(a) * rad, Math.sin(a) * rad);
    else ctx.lineTo(Math.cos(a) * rad, Math.sin(a) * rad);
  }
  ctx.closePath(); ctx.stroke(); ctx.fill(); ctx.restore();
}

function drawStageActivityFX(ctx, pet, act, u, cx, footY, unit) {
  if (u <= 0 || u >= 1) return;
  const dir = pet === 1 ? -1 : 1;
  const baseY = footY - 40 * unit;
  if (act === 5) {
    const mx = cx + (pet === 0 ? 7.5 : (pet === 1 ? -1.7 : 5)) * unit;
    if (u < .47) {
      const a = ease((u - .17) / .23), bite = ease((u - .40) / .07);
      const tx = mx + dir * (28 * (1 - a * a) + 3 * (1 - bite)) * unit;
      const ty = baseY + (8 + (-31 - 8) * a - 34 * a * (1 - a)) * unit;
      const sz = ease(u / .08) * (1 - bite) * (1 - .21 * a) * unit;
      ctx.save(); ctx.globalAlpha = ease(u / .06); ctx.translate(tx, ty);
      ctx.fillStyle = '#f3a447'; ctx.strokeStyle = '#fff'; ctx.lineWidth = 2.6 * unit;
      ctx.beginPath(); ctx.ellipse(0, 0, 10 * sz / unit, 5.5 * sz / unit, 0, 0, Math.PI * 2);
      ctx.stroke(); ctx.fill(); ctx.restore();
    }
    const ht = (u - .56) / .43;
    if (ht > 0 && ht < 1) drawStageHeart(ctx, cx + dir * (20 + 8 * ht) * unit, baseY - (48 + 20 * (1 - (1 - ht) * (1 - ht))) * unit, unit * ease(ht / .22), ease(ht / .16) * ease((1 - ht) / .29));
    const gt = (u - .68) / .20;
    if (gt > 0 && gt < 1) drawStageStar(ctx, cx + dir * 13 * unit, baseY - (60 + 5 * gt) * unit, 6 * unit * Math.sin(gt * Math.PI), Math.sin(gt * Math.PI));
  } else if (act === 6) {
    const x = cx + (pet === 0 ? 6 : (pet === 1 ? -10 : 8)) * unit;
    const y = baseY + (pet === 0 ? -48 : -50) * unit;
    const t = Math.max(0, Math.min(1, (u - .095) / .75));
    const a = Math.cos(Math.PI * 2 * t), push = 1 - a * a;
    const show = ease(u / .14) * ease((.96 - u) / .15);
    const px = x - dir * 14 * a * unit, py = y + (-11 + 9 * push - 8 * (1 - show)) * unit;
    if (show > 0.05) {
      ctx.save(); ctx.globalAlpha = show; ctx.translate(px, py); ctx.scale(unit * show, unit * show);
      ctx.fillStyle = '#fff2e1'; ctx.strokeStyle = '#8d604c'; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.ellipse(0, 2, 8.5, 6.5, 0, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
      for (const k of [-1, 0, 1]) {
        ctx.beginPath(); ctx.ellipse(k * 6.5, -6.5 + 2.5 * Math.abs(k), 3.6, 4.2, 0, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        ctx.fillStyle = '#ffab9b'; ctx.beginPath(); ctx.ellipse(k * 6.5, -6.2 + 2.5 * Math.abs(k), 2, 2.3, 0, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = '#fff2e1';
      }
      ctx.fillStyle = '#f65a79'; ctx.beginPath(); ctx.ellipse(0, 3, 4.5, 3.2, 0, 0, Math.PI * 2); ctx.fill();
      ctx.restore();
    }
    for (let k = 0; k < 2; k++) {
      const side = k === 0 ? dir : -dir, age = u - k * .375;
      const ht = (age - .214) / .408;
      if (ht > 0 && ht < 1) drawStageHeart(ctx, x - side * (17 + 8 * ht) * unit, y - (20 * (1 - (1 - ht) * (1 - ht))) * unit, unit * (k === 0 ? .9 : 1.1) * ease(ht / .22), ease(ht / .16) * ease((1 - ht) / .29));
      const gt = (age - .18) / .24;
      if (gt > 0 && gt < 1) drawStageStar(ctx, x + side * 8 * unit, y - 4 * gt * unit, 5 * unit * Math.sin(gt * Math.PI), Math.sin(gt * Math.PI));
    }
  }
}

const meadow = { pets: {}, firefly: null, act: 0, actStart: -100, actDur: 0, dusk: 0 };
function isNightNow() {
  if (appState.skyMode === 1) return false;
  if (appState.skyMode === 2) return true;
  const h = new Date().getHours();
  return h < 6 || h >= 19;
}

function drawSkyBackground(ctx, w, h, dusk) {
  const drawCover = (im, alpha) => {
    if (!im || !im.complete || !im.naturalWidth || alpha <= 0.004) return;
    const ir = im.naturalWidth / im.naturalHeight, cr = w / h;
    let dw = w, dh = h, dx = 0, dy = 0;
    if (cr > ir) { dh = w / ir; dy = (h - dh) * 0.55; }
    else { dw = h * ir; dx = (w - dw) * 0.5; }
    ctx.save(); ctx.globalAlpha = alpha; ctx.drawImage(im, dx, dy, dw, dh); ctx.restore();
  };
  ctx.fillStyle = dusk > 0.5 ? '#1b2638' : '#7eb474';
  ctx.fillRect(0, 0, w, h);
  drawCover(IMG.day, 1);
  drawCover(IMG.night, dusk);
}

function renderMeadow(nowMs) {
  stageFrame=0;
  if (document.hidden || (currentPage!=='home' && (detailPet===null || detailTab!=='showcase'))) return;
  const t = nowMs * 0.001;
  if (nowMs-stageLast<31) { wakeStage(); return; }
  stageLast=nowMs;
  const canvas = document.getElementById('meadow-canvas');
  if (canvas && canvas.offsetParent !== null) {
    const dpr = window.devicePixelRatio || 1;
    const cw = Math.max(1, Math.round(canvas.clientWidth * dpr));
    const ch = Math.max(1, Math.round(canvas.clientHeight * dpr));
    if (canvas.width !== cw || canvas.height !== ch) { canvas.width = cw; canvas.height = ch; }
    const ctx = canvas.getContext('2d');
    const w = canvas.clientWidth, h = canvas.clientHeight;
    ctx.save(); ctx.scale(dpr, dpr);

    const targetDusk = isNightNow() ? 1 : 0;
    if (!meadow.width || reduceMotion.matches) meadow.dusk=targetDusk;
    else meadow.dusk += (targetDusk - meadow.dusk)*.16;
    if (Math.abs(meadow.dusk-targetDusk) > .005)
      drawSkyBackground(ctx,w,h,meadow.dusk);
    else ctx.clearRect(0,0,w,h);

    const ids = activePetIds();
    const unit = Math.min(3.7,(h - 116) / (ids.length===1?196:234),w / [0,280,375,510][ids.length]);
    const baseY = h * .745;
    const slots = ids.length===1 ? [w*.5] : ids.length===2 ? [w*.34,w*.66] : [w*.244,w*.516,w*.756];
    if (meadow.width!==w || meadow.height!==h) {
      meadow.width=w; meadow.height=h; meadow.pets={}; meadow.firefly=null;
    }
    if (meadow.firefly && (t - meadow.firefly.born > 5.2 || (meadow.firefly.caughtAt && t - meadow.firefly.caughtAt > 0.75))) {
      meadow.firefly = null;
    }

    if (meadow.firefly) {
      const f = meadow.firefly;
      const fx = f.x + Math.sin((t - f.born) * 4.2) * 10;
      const fy = f.y + Math.cos((t - f.born) * 3.1) * 7;
      if (f.caughtAt) {
        const u = Math.min(1, (t - f.caughtAt) / 0.75);
        for (let k = 0; k < 5; k++) {
          const ang = k * Math.PI * 0.4 + u;
          drawStageStar(ctx, fx + Math.cos(ang) * 28 * u, fy + Math.sin(ang) * 22 * u, 6 * (1 - u), 1 - u);
        }
      } else {
        const g = ctx.createRadialGradient(fx, fy, 1, fx, fy, 20);
        g.addColorStop(0, '#ffffff');
        g.addColorStop(0.35, 'rgba(255,239,133,0.88)');
        g.addColorStop(1, 'rgba(255,219,56,0)');
        ctx.fillStyle = g; ctx.beginPath(); ctx.arc(fx, fy, 20, 0, Math.PI * 2); ctx.fill();
      }
    }

    const actU = (meadow.act && meadow.actDur > 0) ? (t - meadow.actStart) / meadow.actDur : 0;
    if (actU >= 1) meadow.act = 0;

    ids.forEach((id, idx) => {
      const p = PETS[id];
      if (!meadow.pets[id]) meadow.pets[id] = { x: slots[idx], y: baseY, facing: id === 1 ? -1 : 1, stride: id * 1.4 };
      const st = meadow.pets[id];
      let targetX = slots[idx], targetY = baseY, chasing = false;

      if (meadow.firefly && !meadow.firefly.caughtAt) {
        const offset = (idx - (ids.length - 1) * 0.5) * 62 * unit;
        targetX = Math.max(82 * unit, Math.min(w - 82 * unit, meadow.firefly.x + offset));
        targetY = Math.max(h * 0.44, 88+142 * unit, Math.min(baseY + 12, meadow.firefly.y + 42 * unit));
        chasing = true;
      }
      const dx = targetX - st.x, dy = targetY - st.y;
      const dist = Math.hypot(dx, dy);
      const speed = reduceMotion.matches ? 1 : (chasing ? 0.19 : 0.11);
      if (dist > 1.5) {
        st.x += dx * speed; st.y += dy * speed;
        if (Math.abs(dx)>2) {
          const facing=dx>0?1:-1;
          if (st.facing!==facing) st.turnAt=t;
          st.facing=facing;
        }
        st.stride += 0.24 * (chasing ? 1.35 : 0.9);
      }
      if (chasing && idx === 0 && dist < 24 && !meadow.firefly.caughtAt) meadow.firefly.caughtAt = t;

      const scale = unit * p.ratio;
      let shot;
      if (meadow.act && actU > 0 && actU < 1) {
        shot = meadow.act===7
          ? { frame: [2,3,3,2][Math.floor(actU*12)%4], size:109, facing:1, x:0, lift:0 }
          : sampleActivityFrame(meadow.act, id, actU, st.facing);
      } else if (meadow.firefly && meadow.firefly.caughtAt && t - meadow.firefly.caughtAt < 0.5) {
        const lu = (t - meadow.firefly.caughtAt) / 0.5;
        shot = { frame: 33, size: 112, facing: st.facing, x: 0, lift: 22 * Math.sin(lu * Math.PI) };
      } else if (dist > 7) {
        const phase = (st.stride / (Math.PI * 2)) % 1;
        const running = dist > 55;
        shot = { frame: gaitFrame(phase,running), size: running ? 130 : 124, facing: st.facing, x: 0, lift: Math.pow(Math.sin(st.stride), 2) * (running ? 9 : 2.5) };
        if (appState.expandedMotion && !reduceMotion.matches && t-st.turnAt<.198) {
          const angle=Math.floor((t-st.turnAt)*14/.198)-7, index=Math.min(6,Math.abs(angle));
          shot.frame=(id?[36,61,37,60,38,59,58]:[36,61,37,38,60,59,58])[index];
          shot.facing*=angle<0?-1:1; shot.size=107+index*2; shot.lift=0;
        }
      } else if (appState.focus.active && !appState.focus.paused) {
        shot = { frame: appState.autoGlasses ? 47 : (id === 0 ? 49 : 11), size: 115, facing: id === 2 ? 1 : -1, x: 0, lift: 0 };
      } else {
        const blinkPeriod = [4.31, 3.83, 5.23][id];
        const breath = reduceMotion.matches ? 0 : 0.5 * (1 - Math.cos(t * [2.18, 2.51, 1.87][id]));
        const blink = !reduceMotion.matches && ((t + id * 1.1) % blinkPeriod) < (id === 2 ? 0.17 : 0.11);
        shot = { frame: blink ? 1 : 0, size: 107 + breath, facing: id === 1 ? -1 : 1, x: 0, lift: 0 };
      }

      drawGrounding(ctx,st.x+shot.x*scale,st.y-2,scale,shot.lift);
      st.moving = dist>1.5;
      drawDressed(ctx, p.id, shot.frame, st.x + shot.x * scale, st.y - shot.lift * scale, shot.size * scale, shot.facing, desktopLook(p.id));
      if (meadow.act && actU > 0 && actU < 1) drawStageActivityFX(ctx, id, meadow.act, actU, st.x, st.y, scale);
    });
    ctx.restore();
  }

  // Detail modal showcase canvas
  const dCanvas = document.getElementById('detail-canvas');
  if (detailPet !== null && detailTab === 'showcase' && dCanvas && dCanvas.offsetParent !== null) {
    if (detailAutoplay && t - detailAutoTimer > 2.4) {
      detailAutoTimer = t; detailActivity = 0; detailAction = (detailAction + 1) % BASE_ACTIONS.length;
      updateDetailActionButtons();
    }
    const dpr = window.devicePixelRatio || 1;
    const cw = Math.max(1, Math.round(dCanvas.clientWidth * dpr));
    const ch = Math.max(1, Math.round(dCanvas.clientHeight * dpr));
    if (dCanvas.width !== cw || dCanvas.height !== ch) { dCanvas.width = cw; dCanvas.height = ch; }
    const ctx = dCanvas.getContext('2d');
    const w = dCanvas.clientWidth, h = dCanvas.clientHeight;
    ctx.save(); ctx.scale(dpr, dpr);
    drawSkyBackground(ctx, w, h, isNightNow()?1:0);
    const p = PETS[detailPet];
    const scale = Math.min(w / 340, h / 215) * (p.dog ? 1.18 : 1.04);
    const cx = w * 0.5, footY = h - 28;
    let shot = { frame: 0, size: 107, facing: 1, x: 0, lift: 0 };
    const actDef = ACTIVITIES.find(a => a.id === detailActivity);
    const actU = actDef ? (t - detailActStart) / actDef.dur : 0;
    if (actDef && actU > 0 && actU < 1) shot = sampleActivityFrame(detailActivity, detailPet, actU, 1);
    else {
      if (actDef && actU >= 1) { detailActivity = 0; updateDetailActionButtons(); }
      if (detailAction === 0) shot = { frame: (t % 4.1) < 0.14 ? 1 : 0, size: 107 + 0.5 * (1 - Math.cos(t * 2.2)), facing: 1, x: 0, lift: 0 };
      else if (detailAction === 1) shot = { frame: gaitFrame(t*2,true), size: 128, facing: 1, x: 0, lift: 7 * Math.abs(Math.sin(t * Math.PI * 2)) };
      else if (detailAction === 2) shot = { frame: (t % 1.1) < 0.45 ? 3 : 2, size: 108, facing: 1, x: 0, lift: 0 };
      else if (detailAction === 3) { const u = (t % 1.6) / 1.6; shot = { frame: u < 0.25 ? 21 : (u < 0.75 ? 23 : 10), size: 116, facing: u < 0.5 ? 1 : -1, x: 6 * Math.sin(u * Math.PI * 2), lift: 0 }; }
      else if (detailAction === 4) shot = { frame: (t * 6) % 2 < 1 ? 8 : 9, size: 103, facing: 1, x: 0, lift: 0 };
      else if (detailAction === 5) shot = { frame: detailPet === 0 ? 48 : 11, size: 116, facing: 1, x: 0, lift: 0 };
      else if (detailAction === 6) shot = { frame: (t % 1.2) < 0.65 ? 14 : 0, size: 108, facing: 1, x: 0, lift: 0 };
    }
    drawGrounding(ctx,cx+shot.x*scale,footY-2,scale,shot.lift);
    drawDressed(ctx, p.id, shot.frame, cx + shot.x * scale, footY - shot.lift * scale, shot.size * scale, shot.facing, desktopLook(p.id));
    if (actDef && actU > 0 && actU < 1) drawStageActivityFX(ctx, detailPet, detailActivity, actU, cx, footY, scale);
    ctx.restore();
  }
  const idle=currentPage==='home' && !meadow.act && !meadow.firefly &&
    Math.abs(meadow.dusk-Number(isNightNow()))<.005 && activePetIds().every(id=>!meadow.pets[id]?.moving);
  // The idle animation needs only a blink and a slow breath.
  if (idle) {
    if (!reduceMotion.matches) stageTimer=setTimeout(wakeStage,80);
  } else wakeStage();
}
