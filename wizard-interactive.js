'use strict';
// Steps 1-4: 100% client-identical interactive modules
// Step 1: Meadow (stage.js fidelity)
// Step 2: Wardrobe (real 60-frame WebP atlases + runway scoring)
// Step 3: Stickers (real 48-frame poses + eye moods + 15 effects + PawGIF export)
// Step 4: Focus (circular 60-tick dial + auto-glasses on real meadow canvas)
(() => {
  const E = window.PawEngine;
  if (!E) return;
  const {
    icon, PETS, ACTIVITIES, state,
    loadBase, ensurePetArt, getLook, desktopLook, setLook, activePetIds, gaitFrame,
    drawDressed, drawGrounding, drawSkyBackground, drawAvatar,
    sampleActivityFrame, drawStageHeart, drawStageStar, drawStageActivityFX,
    playVoice, showToast, downloadBlob, onArtChanged
  } = E;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');

  const outfit = new URLSearchParams(location.search).get('fantuan');
  if (Object.hasOwn(E.starterLooks, outfit)) {
    state.rosterMask = 4;
    state.editPet = 2;
    setLook(2, E.starterLooks[outfit]);
  }
  E.loadSky().catch(() => showToast('草地背景加载失败，请刷新重试'));
  PETS.forEach(({ id }) => { loadBase(id, 0); loadBase(id, 1); });

  function sizeCanvas(canvas) {
    const dpr = window.devicePixelRatio || 1;
    const w = canvas.clientWidth;
    const h = canvas.clientHeight;
    if (!w || !h) return null;
    const cw = Math.round(w * dpr);
    const ch = Math.round(h * dpr);
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }
    const ctx = canvas.getContext('2d');
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.imageSmoothingQuality = 'high';
    return { ctx, w, h };
  }

  function renderPetPickers() {
    document.querySelectorAll('canvas[data-pet-avatar]').forEach(c => {
      drawAvatar(c, Number(c.dataset.petAvatar));
    });
  }
  onArtChanged(renderPetPickers);

  /* ========================================================================
     STEP 1: MEADOW (Client-identical canvas stage)
     ======================================================================== */
  const PawMeadow = (() => {
    const canvas = document.getElementById('meadow-canvas');
    const rosterHost = document.getElementById('meadow-roster');
    const dockHost = document.getElementById('meadow-dock');
    const hintEl = document.getElementById('meadow-hint');
    const skyBtn = document.getElementById('meadow-sky-btn');

    let active = false;
    let rafId = 0;
    let idleTimer = 0;
    let lastMs = 0;
    const m = { pets: {}, firefly: null, pat: null, act: 0, actStart: -100, actDur: 0, dusk: 0, w: 0, h: 0 };

    function mount() {
      const rosterItems = [
        { mask: 7, label: '全队', pet: null },
        { mask: 1, label: '小白', pet: 0 },
        { mask: 2, label: '66', pet: 1 },
        { mask: 4, label: '饭团', pet: 2 }
      ];
      rosterHost.innerHTML = rosterItems.map(item =>
        `<button type="button" data-roster-mask="${item.mask}" aria-pressed="${item.mask === state.rosterMask}">` +
        (item.pet != null ? `<canvas class="roster-avatar" data-pet-avatar="${item.pet}" width="44" height="44" aria-hidden="true"></canvas>` : icon('users', 15)) +
        `<span>${item.label}</span></button>`
      ).join('');
      rosterHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-roster-mask]');
        if (!btn) return;
        state.rosterMask = Number(btn.dataset.rosterMask);
        if (state.rosterMask !== 7) state.editPet = activePetIds()[0];
        syncRoster();
        m.pets = {};
        if (state.rosterMask !== 7) playVoice(activePetIds()[0]);
        hintEl.textContent = state.rosterMask === 7 ? '三位伙伴都在草地上，点草地放一只萤火虫' : `${PETS[activePetIds()[0]].name}留下来陪你值班`;
        wake();
      });

      const dockOrder = [
        { id: 7, title: '打招呼', ico: 'hand' },
        { id: 6, title: '摸摸头', ico: 'heart' },
        { id: 5, title: '喂零食', ico: 'snack' },
        { id: 1, title: '舔鼻子', ico: 'tongue' },
        { id: 4, title: '露肚皮', ico: 'rotate-ccw' },
        { id: 2, title: '伸懒腰', ico: 'stretch' },
        { id: 3, title: '跳扑', ico: 'jump' }
      ];
      dockHost.innerHTML = dockOrder.map(a =>
        `<button type="button" data-meadow-act="${a.id}">${icon(a.ico, 16)}<span>${a.title}</span></button>`
      ).join('');
      dockHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-meadow-act]');
        if (!btn) return;
        const id = Number(btn.dataset.meadowAct);
        triggerActivity(id);
      });

      skyBtn.addEventListener('click', () => {
        window.PawWizard?.toggleTheme();
        syncSkyButton();
        wake();
      });

      canvas.addEventListener('click', e => {
        const rect = canvas.getBoundingClientRect();
        const cx = e.clientX - rect.left;
        const cy = e.clientY - rect.top;
        const now = performance.now() / 1000;
        const ids = activePetIds();
        const unit = Math.min(3.5, (m.h - 110) / (ids.length === 1 ? 196 : 230), m.w / [0, 270, 365, 495][ids.length]);
        let hitPet = -1;
        for (let i = ids.length - 1; i >= 0; i--) {
          const id = ids[i];
          const st = m.pets[id];
          if (!st) continue;
          const sc = unit * PETS[id].ratio;
          const rX = 44 * sc, hY = 104 * sc;
          if (Math.abs(cx - st.x) <= rX && cy <= st.y + 8 && cy >= st.y - hY) {
            hitPet = id;
            break;
          }
        }
        state.playCount++;
        window.PawFocus?.updateStats();
        if (hitPet >= 0) {
          m.act = 0;
          m.firefly = null;
          m.pat = { id: hitPet, start: now, dur: 1.85 };
          playVoice(hitPet);
          hintEl.textContent = `摸了摸${PETS[hitPet].name}的小脑袋，它开心地蹭了蹭你`;
          wake();
          return;
        }
        m.act = 0;
        m.pat = null;
        m.firefly = { x: cx, y: cy, born: now, caughtAt: 0 };
        hintEl.textContent = ids.length === 1 ? PETS[ids[0]].name + '跑去追萤火虫啦！' : '萤火虫飞出来了，大家一起追！';
        wake();
      });

      syncSkyButton();
      renderPetPickers();
      // Preload hunt + flow + between sheets softly for smooth running & turning
      [0, 1, 2].forEach(id => { loadBase(id, 2); loadBase(id, 3); loadBase(id, 6); });
    }

    function syncRoster() {
      rosterHost.querySelectorAll('[data-roster-mask]').forEach(btn => {
        btn.setAttribute('aria-pressed', String(Number(btn.dataset.rosterMask) === state.rosterMask));
      });
      renderPetPickers();
    }

    function syncSkyButton() {
      skyBtn.innerHTML = `${icon(state.night ? 'sun' : 'moon', 15)}<span>${state.night ? '切换白昼草地' : '切换星夜草地'}</span>`;
    }

    function triggerActivity(id) {
      m.firefly = null;
      m.pat = null;
      m.act = id;
      m.actStart = performance.now() / 1000;
      m.actDur = id === 7 ? 1.55 : (ACTIVITIES[id - 1]?.dur || 1.6);
      state.playCount++;
      window.PawFocus?.updateStats();
      const firstPet = activePetIds()[0];
      if (id === 7 || id === 5 || id === 6) playVoice(firstPet);
      const titles = { 7: '嗨，挥个爪！', 6: '轻轻摸了摸头，开心得冒出爱心', 5: '抛出一颗小零食！', 1: '舔了舔鼻子', 4: '翻身露出软软的肚皮', 2: '舒舒服服伸了个大懒腰', 3: '蓄力起跳扑了过去！' };
      hintEl.textContent = titles[id] || '';
      dockHost.querySelectorAll('button').forEach(b => b.classList.toggle('active', Number(b.dataset.meadowAct) === id));
      setTimeout(() => {
        if (m.act === 0) dockHost.querySelectorAll('button').forEach(b => b.classList.remove('active'));
      }, m.actDur * 1000 + 80);
      wake();
    }

    function wake() {
      clearTimeout(idleTimer);
      if (active && !rafId && !document.hidden) {
        rafId = requestAnimationFrame(render);
      }
    }

    function render(nowMs) {
      rafId = 0;
      if (!active || document.hidden) return;
      if (nowMs - lastMs < 24) { wake(); return; }
      lastMs = nowMs;
      const box = sizeCanvas(canvas);
      if (!box) return;
      const { ctx, w, h } = box;
      const t = nowMs * 0.001;

      const targetDusk = state.night ? 1 : 0;
      if (!m.w || reduced.matches) m.dusk = targetDusk;
      else m.dusk += (targetDusk - m.dusk) * 0.14;
      drawSkyBackground(ctx, w, h, m.dusk);

      // Gentle ambient golden fireflies drifting in night grass
      if (m.dusk > 0.35 && !reduced.matches) {
        ctx.save();
        for (let k = 0; k < 7; k++) {
          const fx = w * (0.1 + ((k * 0.147 + Math.sin(t * 0.35 + k * 1.9) * 0.04 + 1) % 0.82));
          const fy = h * (0.42 + (k % 3) * 0.14) + Math.cos(t * 0.9 + k * 2.1) * 14;
          const glow = (0.35 + 0.65 * Math.pow(0.5 + 0.5 * Math.sin(t * 1.8 + k * 1.7), 2)) * m.dusk;
          const rg = ctx.createRadialGradient(fx, fy, 0.5, fx, fy, 9);
          rg.addColorStop(0, `rgba(255, 246, 178, ${(0.85 * glow).toFixed(2)})`);
          rg.addColorStop(1, 'rgba(255, 224, 102, 0)');
          ctx.fillStyle = rg;
          ctx.beginPath();
          ctx.arc(fx, fy, 9, 0, Math.PI * 2);
          ctx.fill();
        }
        ctx.restore();
      }

      const ids = activePetIds();
      const unit = Math.min(3.5, (h - 110) / (ids.length === 1 ? 196 : 230), w / [0, 270, 365, 495][ids.length]);
      const baseY = h * 0.78;
      const slots = ids.length === 1 ? [w * 0.5] : ids.length === 2 ? [w * 0.34, w * 0.66] : [w * 0.25, w * 0.515, w * 0.755];
      if (m.w !== w || m.h !== h) {
        m.w = w; m.h = h; m.pets = {}; m.firefly = null;
      }

      if (m.firefly && (t - m.firefly.born > 5.2 || (m.firefly.caughtAt && t - m.firefly.caughtAt > 0.75))) {
        m.firefly = null;
      }
      if (m.firefly) {
        const f = m.firefly;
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
          g.addColorStop(0.35, 'rgba(255,239,133,0.92)');
          g.addColorStop(1, 'rgba(255,219,56,0)');
          ctx.fillStyle = g;
          ctx.beginPath();
          ctx.arc(fx, fy, 20, 0, Math.PI * 2);
          ctx.fill();
        }
      }

      const actU = (m.act && m.actDur > 0) ? (t - m.actStart) / m.actDur : 0;
      if (actU >= 1) {
        m.act = 0;
        dockHost.querySelectorAll('button').forEach(b => b.classList.remove('active'));
      }
      const patU = m.pat ? (t - m.pat.start) / m.pat.dur : 0;
      if (patU >= 1) m.pat = null;

      ids.forEach((id, idx) => {
        const p = PETS[id];
        if (!m.pets[id]) m.pets[id] = { x: slots[idx], y: baseY, facing: id === 1 ? -1 : 1, stride: id * 1.4, turnAt: -10 };
        const st = m.pets[id];
        let targetX = slots[idx], targetY = baseY, chasing = false;

        if (m.firefly && !m.firefly.caughtAt) {
          const offset = (idx - (ids.length - 1) * 0.5) * 62 * unit;
          targetX = Math.max(70 * unit, Math.min(w - 70 * unit, m.firefly.x + offset));
          targetY = Math.max(h * 0.48, Math.min(baseY + 12, m.firefly.y + 42 * unit));
          chasing = true;
        }
        const dx = targetX - st.x, dy = targetY - st.y;
        const dist = Math.hypot(dx, dy);
        const speed = reduced.matches ? 1 : (chasing ? 0.18 : 0.11);
        if (dist > 1.5) {
          st.x += dx * speed;
          st.y += dy * speed;
          if (Math.abs(dx) > 2) {
            const facing = dx > 0 ? 1 : -1;
            if (st.facing !== facing) st.turnAt = t;
            st.facing = facing;
          }
          st.stride += 0.24 * (chasing ? 1.35 : 0.9);
        }
        if (chasing && idx === 0 && dist < 24 && !m.firefly.caughtAt) {
          m.firefly.caughtAt = t;
          playVoice(id);
        }

        const scale = unit * p.ratio;
        let shot;
        if (m.act && actU > 0 && actU < 1) {
          shot = m.act === 7
            ? { frame: [2, 3, 3, 2][Math.floor(actU * 12) % 4], size: 109, facing: 1, x: 0, lift: 0 }
            : sampleActivityFrame(m.act, id, actU, st.facing);
        } else if (m.pat && m.pat.id === id && patU > 0 && patU < 1) {
          shot = sampleActivityFrame(6, id, patU, st.facing);
        } else if (m.firefly && m.firefly.caughtAt && t - m.firefly.caughtAt < 0.5) {
          const lu = (t - m.firefly.caughtAt) / 0.5;
          shot = { frame: 33, size: 112, facing: st.facing, x: 0, lift: 22 * Math.sin(lu * Math.PI) };
        } else if (dist > 7) {
          const phase = (st.stride / (Math.PI * 2)) % 1;
          const running = dist > 55;
          shot = { frame: gaitFrame(phase, running), size: running ? 130 : 124, facing: st.facing, x: 0, lift: Math.pow(Math.sin(st.stride), 2) * (running ? 9 : 2.5) };
          if (state.expandedMotion && !reduced.matches && t - st.turnAt < 0.198) {
            const angle = Math.floor((t - st.turnAt) * 14 / 0.198) - 7;
            const index = Math.min(6, Math.abs(angle));
            shot.frame = (id ? [36, 61, 37, 60, 38, 59, 58] : [36, 61, 37, 38, 60, 59, 58])[index];
            shot.facing *= angle < 0 ? -1 : 1;
            shot.size = 107 + index * 2;
            shot.lift = 0;
          }
        } else if (state.focus.active && !state.focus.paused) {
          shot = { frame: state.autoGlasses ? 47 : (id === 0 ? 49 : 11), size: 115, facing: id === 2 ? 1 : -1, x: 0, lift: 0 };
        } else {
          const blinkPeriod = [4.31, 3.83, 5.23][id];
          const breath = reduced.matches ? 0 : 0.5 * (1 - Math.cos(t * [2.18, 2.51, 1.87][id]));
          const blink = !reduced.matches && ((t + id * 1.1) % blinkPeriod) < (id === 2 ? 0.17 : 0.11);
          shot = { frame: blink ? 1 : 0, size: 107 + breath, facing: id === 1 ? -1 : 1, x: 0, lift: 0 };
        }

        drawGrounding(ctx, st.x + shot.x * scale, st.y - 2, scale, shot.lift);
        st.moving = dist > 1.5;
        drawDressed(ctx, p.id, shot.frame, st.x + shot.x * scale, st.y - shot.lift * scale, shot.size * scale, shot.facing, desktopLook(p.id));
        if (m.act && actU > 0 && actU < 1) drawStageActivityFX(ctx, id, m.act, actU, st.x, st.y, scale);
        else if (m.pat && m.pat.id === id && patU > 0 && patU < 1) drawStageActivityFX(ctx, id, 6, patU, st.x, st.y, scale);
      });

      const idle = !m.act && !m.pat && !m.firefly && Math.abs(m.dusk - targetDusk) < 0.005 && activePetIds().every(id => !m.pets[id]?.moving);
      if (idle) {
        if (!reduced.matches) idleTimer = setTimeout(wake, m.dusk > 0.35 ? 55 : 85);
      } else {
        wake();
      }
    }

    onArtChanged(() => { if (active) wake(); });
    mount();

    return {
      enter() { active = true; syncRoster(); syncSkyButton(); wake(); },
      leave() { active = false; cancelAnimationFrame(rafId); rafId = 0; clearTimeout(idleTimer); },
      resume() { if (active) wake(); },
      refresh() { syncSkyButton(); if (active) wake(); }
    };
  })();

  /* ========================================================================
     STEP 2: WARDROBE (Real 60-frame WebP garment atlases + runway scoring)
     ======================================================================== */
  const PawWardrobe = (() => {
    const slots = [[1, 8], [9, 13], [14, 17], [18, 24]];
    const empty = [0, 0, 0, 0];
    const styles = ['暖绒软萌', '学院乖巧', '街头酷盖', '法式优雅', '元气出游', '皇家贵气'];
    const pieces = [
      null,
      ['焦糖麻花毛衣', 0, 3], ['羊羔绒小熊衫', 0, 4], ['海军水手服', 4, 1], ['薄荷连帽卫衣', 2, 0],
      ['牛仔背带装', 4, 2], ['丝绒小红斗篷', 5, 3], ['学院格纹马甲', 1, 3], ['小黄鸭雨衣', 4, 0],
      ['苏格兰围巾', 0, 1], ['英伦丝绒领结', 1, 3], ['金铃铛项圈', 0, 2], ['航海红领巾', 4, 2], ['奶油珍珠链', 5, 3],
      ['金丝圆框镜', 1, 3], ['酷黑墨镜', 2, 4], ['桃心粉墨镜', 0, 3], ['复古飞行镜', 4, 2],
      ['法式贝雷帽', 3, 1], ['暖绒毛线帽', 0, 4], ['夏日草编帽', 4, 0], ['金丝小皇冠', 5, 3],
      ['丝绒蝴蝶结', 0, 3], ['主厨小高帽', 0, 1], ['冬日小红帽', 0, 5]
    ];
    const presets = [
      ['软萌小熊', [2, 11, 0, 22]], ['学院小学霸', E.starterLooks.scholar],
      ['法式小画家', [1, 9, 0, 18]], ['夏日航海家', E.starterLooks.sailor],
      ['街头酷盖', [4, 11, 15, 0]], ['皇家小殿下', E.starterLooks.royal],
      ['雨天小可爱', [8, 0, 0, 22]], ['牛仔飞行员', [5, 0, 17, 19]]
    ];
    const squads = [
      ['航海小分队', [[3, 12, 0, 20], [3, 12, 15, 0], [3, 10, 0, 18]]],
      ['学院三剑客', [[7, 10, 14, 18], [1, 9, 14, 0], [7, 10, 14, 22]]],
      ['暖绒毛衣团', [[1, 9, 0, 19], [2, 11, 0, 22], [4, 11, 0, 0]]],
      ['皇家小卫队', [[6, 13, 0, 21], [6, 10, 16, 18], [2, 9, 0, 21]]]
    ];
    const themes = [
      ['法式咖啡馆漫步', 3, 0], ['图书馆学霸陪工', 1, 3], ['夏日海风露营派对', 4, 0],
      ['潮流街头出片日', 2, 4], ['皇家下午茶舞会', 5, 3], ['雪夜壁炉暖冬夜', 0, 5]
    ];
    const categories = [
      ['套装', 'grid'], ['全队', 'users'], ['衣服', 'shirt', 0], ['头饰', 'crown', 3],
      ['眼镜', 'glasses', 2], ['颈饰', 'medal', 1]
    ];
    const poses = [
      ['待机', 'paw', [0, 1], 0],
      ['奔跑', 'wind', [16, 17, 18, 19], 105],
      ['拍爪', 'hand', [0, 2, 3, 3, 2, 0, 0, 0], 155],
      ['打字', 'keyboard', [8, 9], 145],
      ['睡觉', 'moon', [10, 11, 11, 11, 11], 620]
    ];

    const history = [[], [], []];
    const same = (a, b) => a.every((v, i) => v === b[i]);
    const describe = look => look.filter(Boolean).map(id => pieces[id][0]).join(' · ');

    const root = document.getElementById('wardrobe-studio');
    const pickerHost = document.getElementById('wd-picker');
    const scoreBadge = document.getElementById('wardrobe-score');
    const goStickerBtn = document.getElementById('wd-go-sticker');

    let mirror, list, observer;
    let active = false, pet = 0, category = 0, pose = 0, night = false;
    let theme = 0, runway = null, celebrateUntil = 0, poseStart = 0, saving = false;
    let frame = 0, timer = 0, thumbnailsDirty = false;
    let tiles = [];

    const find = sel => root.querySelector(sel);
    const ctrl = action => find(`[data-wd="${action}"]`);

    function mount() {
      pickerHost.innerHTML = PETS.map(p =>
        `<button type="button" data-wd-pet="${p.id}" aria-pressed="${p.id === pet}">` +
        `<canvas class="roster-avatar" data-pet-avatar="${p.id}" width="44" height="44" aria-hidden="true"></canvas>` +
        `<span>${p.name}</span></button>`
      ).join('');
      pickerHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-wd-pet]');
        if (!btn) return;
        pet = Number(btn.dataset.wdPet);
        state.editPet = pet;
        if (state.rosterMask !== 7) state.rosterMask = 1 << pet;
        stopRunway();
        pose = 0;
        poseStart = performance.now();
        syncPicker();
        updateCatalog(true);
      });

      goStickerBtn.addEventListener('click', () => {
        state.editPet = pet;
        window.PawWizard?.goTo(2);
      });

      root.innerHTML = `
        <section class="wd-left" aria-label="试衣镜">
          <div class="wd-scene">
            <canvas class="wd-mirror" role="img"></canvas>
            <div class="wd-top">
              <span class="wd-summary glass" hidden></span>
              <div class="wd-result glass" hidden>
                <strong></strong><span role="status"></span>
                <button type="button" class="icon-btn" data-wd="close" aria-label="关闭评分">${icon('x', 14)}</button>
              </div>
              <div class="wd-tools glass">
                <button type="button" class="icon-btn" data-wd="picture" aria-label="保存定妆照" title="保存定妆照 PNG">${icon('camera', 17)}</button>
                <button type="button" class="icon-btn" data-wd="sky" aria-label="切换试衣镜日夜" title="切换试衣镜日夜">${icon('sun', 17)}</button>
              </div>
            </div>
            <div class="wd-poses glass" role="group" aria-label="动态试穿姿势">
              ${poses.map(([label, glyph], i) => `<button type="button" data-wd="pose${i}" aria-pressed="${i === 0}">${icon(glyph, 15)}<span>${label}</span></button>`).join('')}
            </div>
          </div>
          <div class="wd-footer">
            <div class="wd-tools glass">
              <button type="button" class="icon-btn" data-wd="undo" aria-label="撤销换装" title="撤销换装">${icon('undo', 17)}</button>
              <button type="button" class="icon-btn" data-wd="dice" aria-label="随机搭配" title="随机搭配">${icon('dice', 17)}</button>
              <button type="button" class="icon-btn" data-wd="clear" aria-label="脱下全部穿搭" title="脱下全部穿搭">${icon('hanger', 17)}</button>
            </div>
            <span class="wd-sync">${icon('check', 15)}穿搭已同步到草地与表情包</span>
          </div>
        </section>
        <section class="wd-catalog panel" aria-label="衣橱列表">
          <div class="wd-theme">
            ${icon('sparkles', 19)}
            <div class="wd-goal"><strong></strong><span></span></div>
            <button type="button" class="icon-btn" data-wd="theme" aria-label="换个走秀主题" title="换个走秀主题">${icon('refresh', 17)}</button>
            <button type="button" class="btn-primary wd-run" data-wd="run">${icon('walk', 16)}<span>走秀评分</span></button>
          </div>
          <div class="wd-categories" role="group" aria-label="换装分类">
            ${categories.map(([label, glyph], i) => `<button type="button" data-wd="cat${i}" aria-pressed="${i === 0}">${icon(glyph, 14)}<span>${label}</span></button>`).join('')}
          </div>
          <div class="wd-tiles" role="group"></div>
        </section>`;

      mirror = find('.wd-mirror');
      list = find('.wd-tiles');
      root.addEventListener('click', handleClick);
      list.addEventListener('scroll', () => queuePaint(true), { passive: true });
      observer = new ResizeObserver(() => queuePaint(true));
      updateScore();
    }

    function syncPicker() {
      pickerHost.querySelectorAll('[data-wd-pet]').forEach(b => {
        b.setAttribute('aria-pressed', String(Number(b.dataset.wdPet) === pet));
      });
      renderPetPickers();
    }

    function updateScore() {
      scoreBadge.innerHTML = `${icon('star', 15)}<span>时尚值 ${state.fashionPoints}</span>`;
      window.PawFocus?.updateStats();
    }

    function updateControls() {
      const look = getLook(pet);
      const isEmpty = same(look, empty);
      ctrl('clear').disabled = isEmpty;
      ctrl('undo').disabled = !history[pet].length;
      ctrl('picture').disabled = saving;
      ctrl('sky').innerHTML = icon(night ? 'moon' : 'sun', 17);
      find('.wd-scene').classList.toggle('wd-night', night);
      const summary = find('.wd-summary');
      summary.hidden = isEmpty || !find('.wd-result').hidden;
      summary.textContent = describe(look);
      mirror.setAttribute('aria-label', `${PETS[pet].name} · ${describe(look) || '原生态'}`);
      const [title, main, second] = themes[theme];
      find('.wd-goal strong').textContent = title;
      find('.wd-goal span').textContent = `${styles[main]} · ${styles[second]}`;
      ctrl('run').disabled = !!runway;
      ctrl('run').querySelector('span').textContent = runway ? '走秀中…' : '走秀评分';
      poses.forEach((_, i) => ctrl(`pose${i}`).setAttribute('aria-pressed', String(i === pose)));
      categories.forEach((_, i) => ctrl(`cat${i}`).setAttribute('aria-pressed', String(i === category)));
    }

    function buildCatalogData() {
      const current = getLook(pet);
      if (category === 1) {
        const ids = [0, 1, 2];
        return squads.map(([name, looks]) => ({
          name, ids, looks, selected: ids.every((id, i) => same(getLook(id), looks[i]))
        }));
      }
      const item = (name, look) => ({ name, ids: [pet], looks: [look], selected: same(look, current) });
      if (category === 0) return presets.map(([name, look]) => item(name, look));
      const slot = categories[category][2];
      const [first, last] = slots[slot];
      return Array.from({ length: last - first + 1 }, (_, i) => {
        const id = first + i;
        const look = current.slice();
        look[slot] = id;
        return item(pieces[id][0], look);
      });
    }

    function updateCatalog(reset = false) {
      updateControls();
      const top = reset ? 0 : list.scrollTop;
      list.classList.toggle('wd-team', category === 1);
      tiles = buildCatalogData();
      list.replaceChildren(...tiles.map((tile, idx) => {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'wd-tile' + (tile.selected ? ' selected' : '');
        button.dataset.wd = 'tile' + idx;
        button.setAttribute('aria-pressed', String(tile.selected));
        button.innerHTML = `<canvas aria-hidden="true"></canvas><span class="wd-caption">${tile.name}</span>` +
          (tile.selected ? `<span class="wd-check">${icon('check', 11)}</span>` : '');
        tile.canvas = button.querySelector('canvas');
        return button;
      }));
      list.scrollTop = top;
      queuePaint(true);
    }

    function apply(id, look, remember = true) {
      const prev = getLook(id);
      if (same(prev, look)) return;
      if (remember) {
        history[id].push(prev.slice());
        if (history[id].length > 24) history[id].shift();
      }
      setLook(id, look.slice());
      state.playCount++;
      window.PawFocus?.updateStats();
    }

    function stopRunway() {
      if (runway) pose = 0;
      runway = null;
      const res = find('.wd-result');
      if (res) res.hidden = true;
    }

    function finishRunway() {
      const ids = runway.look.filter(Boolean);
      const [, main, second] = themes[theme];
      const tags = ids.flatMap(id => pieces[id].slice(1));
      const raw = tags.reduce((sc, tag) => sc + (tag === main ? 14 : tag === second ? 7 : 0), 56);
      const score = ids.length ? Math.min(100, raw + 4 * Math.min(ids.length, 3)) : 58;
      const [grade, reward] = score >= 95 ? ['S+', 35] : score >= 85 ? ['S', 25] : score >= 74 ? ['A', 15] : ['B', ids.length ? 10 : 5];
      state.fashionPoints += reward;
      updateScore();
      playVoice(pet);
      runway = null;
      pose = 0;
      celebrateUntil = performance.now() + 1800;
      const result = find('.wd-result');
      result.hidden = false;
      result.querySelector('strong').textContent = grade;
      result.querySelector('span').textContent = `${score} 分 · +${reward} 时尚值`;
      updateControls();
    }

    function drawTiles() {
      const height = list.clientHeight;
      const top = list.scrollTop;
      for (const { canvas, ids, looks } of tiles) {
        const tile = canvas.parentElement;
        if (tile.offsetTop > top + height + 260 || tile.offsetTop + tile.offsetHeight < top - 120) continue;
        const box = sizeCanvas(canvas);
        if (!box) continue;
        const { ctx, w, h } = box;
        ctx.clearRect(0, 0, w, h);
        const sz = Math.min(h * 1.03, (w / ids.length) * 1.38);
        const foot = (h + sz * 0.94) / 2;
        ids.forEach((id, i) => {
          drawDressed(ctx, id, 0, w * (i + 0.5) / ids.length, foot, sz, 1, looks[i]);
        });
      }
    }

    function drawScene(ctx, w, h, id, look, dusk, cell, offset = 0, facing = 1, portrait = false) {
      drawSkyBackground(ctx, w, h, dusk);
      const moving = (cell >= 4 && cell <= 7) || (cell >= 16 && cell <= 19);
      const sz = Math.min(h * (portrait ? 0.74 : moving ? 0.65 : 0.58), w * 0.72);
      const x = w / 2 + Math.min(w * 0.17, (w - sz) / 2) * offset;
      const foot = h * (portrait ? 0.83 : 0.74);
      ctx.save();
      ctx.translate(x, foot);
      ctx.scale(sz * (moving || cell === 11 ? 0.44 : 0.31), sz * 0.045);
      const shade = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
      shade.addColorStop(0, 'rgba(29,23,16,.32)');
      shade.addColorStop(1, 'rgba(29,23,16,0)');
      ctx.fillStyle = shade;
      ctx.fillRect(-1, -1, 2, 2);
      ctx.restore();
      drawDressed(ctx, id, cell, x, foot, sz, facing, look);
    }

    function paint(now) {
      frame = 0;
      clearTimeout(timer);
      if (!active || document.hidden) return;
      const box = sizeCanvas(mirror);
      if (!box) return;
      const { ctx, w, h } = box;
      if (thumbnailsDirty) {
        thumbnailsDirty = false;
        drawTiles();
      }
      if (runway && now - runway.start >= 2300) finishRunway();
      const elapsed = Math.max(0, now - poseStart);
      const [, , cells, duration] = poses[pose];
      let cell = 0, offset = 0, facing = 1, delay = 0;
      if (reduced.matches) {
        cell = [0, 16, 3, 8, 11][pose];
        if (runway) delay = 2300 - elapsed;
      } else if (runway) {
        if (elapsed < 1700) {
          const angle = (elapsed / 1700) * Math.PI * 2;
          offset = Math.sin(angle);
          facing = Math.cos(angle) < 0 ? -1 : 1;
          cell = 4 + Math.floor(elapsed / 115) % 4;
          delay = 33;
        } else {
          cell = [2, 3, 3, 2, 0][Math.floor((elapsed - 1700) / 120)] ?? 0;
          delay = 120;
        }
      } else if (pose === 0) {
        const phase = elapsed % 4200;
        cell = phase < 4060 ? 0 : 1;
        delay = (cell ? 4200 : 4060) - phase;
      } else {
        cell = cells[Math.floor(elapsed / duration) % cells.length];
        delay = duration - (elapsed % duration);
      }
      drawScene(ctx, w, h, pet, getLook(pet), +night, cell, offset, facing);
      if (now < celebrateUntil && !reduced.matches) {
        const u = 1 - (celebrateUntil - now) / 1800;
        const alpha = Math.sin(u * Math.PI);
        for (let i = 0; i < 6; i++) {
          const ang = -Math.PI * 0.85 + i * (Math.PI * 0.7 / 5);
          const dist = 55 + u * 95 + (i % 2) * 20;
          const sx = w * 0.5 + Math.cos(ang) * dist;
          const sy = h * 0.42 + Math.sin(ang) * dist * 0.7 - u * 18;
          if (i % 2 === 0) drawStageStar(ctx, sx, sy, 8 * alpha, alpha);
          else drawStageHeart(ctx, sx, sy, 0.85 * alpha, alpha);
        }
        delay = Math.min(delay || 33, 33);
      }
      if (delay > 0) timer = setTimeout(() => queuePaint(), Math.max(16, delay));
    }

    function queuePaint(alsoTiles = false) {
      if (!active || document.hidden) return;
      thumbnailsDirty ||= alsoTiles;
      if (!frame) frame = requestAnimationFrame(paint);
    }

    async function takePhoto() {
      if (saving) return;
      saving = true;
      ctrl('picture').disabled = true;
      const id = pet, look = getLook(pet).slice(), dusk = +night;
      try {
        await ensurePetArt(id, look);
        const photo = document.createElement('canvas');
        photo.width = 1200;
        photo.height = 960;
        drawScene(photo.getContext('2d'), photo.width, photo.height, id, look, dusk, 0, 0, 1, true);
        const blob = await new Promise(resolve => photo.toBlob(resolve, 'image/png'));
        if (blob) {
          downloadBlob(blob, `爪爪定妆照-${PETS[id].name}.png`);
          showToast(`已保存 ${PETS[id].name} 的定妆照 PNG`);
        }
      } catch {
        showToast('定妆照保存失败，请重试');
      } finally {
        saving = false;
        ctrl('picture').disabled = false;
      }
    }

    function handleClick(e) {
      const btn = e.target.closest('button[data-wd]');
      if (!active || !btn || btn.disabled) return;
      const action = btn.dataset.wd;
      if (action.startsWith('tile')) {
        const tile = tiles[Number(action.slice(4))];
        if (!tile) return;
        if (category === 1) {
          stopRunway();
          tile.ids.forEach((id, i) => apply(id, tile.looks[i]));
          showToast(`全队已换上「${tile.name}」`);
          updateCatalog();
          return;
        }
        const next = tile.looks[0].slice();
        const slot = categories[category][2];
        if (tile.selected && slot != null) next[slot] = 0;
        stopRunway();
        apply(pet, next);
        updateCatalog();
        return;
      }
      if (action.startsWith('cat')) {
        category = Number(action.slice(3));
        return updateCatalog(true);
      }
      if (action.startsWith('pose')) {
        stopRunway();
        pose = Number(action.slice(4));
        poseStart = performance.now();
        updateControls();
        queuePaint();
        return;
      }
      if (action === 'picture') return takePhoto();
      if (action === 'sky') { night = !night; updateControls(); queuePaint(); return; }
      if (action === 'clear') { stopRunway(); apply(pet, empty); updateCatalog(); return; }
      if (action === 'undo') {
        const prev = history[pet].pop();
        if (prev) { stopRunway(); apply(pet, prev, false); updateCatalog(); }
        return;
      }
      if (action === 'dice') {
        stopRunway();
        const rand = slots.map(([first, last], i) => (i === 2 || i === 3) && Math.random() < 0.45 ? 0 : first + Math.floor(Math.random() * (last - first + 1)));
        apply(pet, rand);
        updateCatalog();
        return;
      }
      if (action === 'theme') {
        stopRunway();
        theme = (theme + 1) % themes.length;
        updateControls();
        return;
      }
      if (action === 'close') { stopRunway(); updateControls(); queuePaint(); return; }
      if (action === 'run') {
        stopRunway();
        pose = 1;
        poseStart = performance.now();
        runway = { start: poseStart, look: getLook(pet).slice() };
        updateControls();
        queuePaint();
      }
    }

    onArtChanged(() => { if (active) queuePaint(true); });
    mount();

    return {
      enter() {
        pet = state.editPet;
        night = state.night;
        active = true;
        observer.observe(root);
        stopRunway();
        pose = 0;
        poseStart = performance.now();
        syncPicker();
        updateScore();
        updateCatalog(true);
      },
      leave() {
        active = false;
        clearTimeout(timer);
        cancelAnimationFrame(frame);
        frame = 0;
        stopRunway();
        observer.disconnect();
      },
      syncTheme(isNight) {
        night = isNight;
        if (active) { updateControls(); queuePaint(); }
      },
      resume() {
        if (active) queuePaint(true);
      }
    };
  })();

  /* ========================================================================
     STEP 3: ANIMATED STICKER STUDIO (Client-identical 48-frame + PawGIF)
     ======================================================================== */
  const PawStickers = (() => {
    const SIZE = 480, TAU = Math.PI * 2;
    const colors = {
      橙色: ['#fff0ce', '#ffd59d', '#d35820'], 粉色: ['#ffe6ed', '#ffbfd3', '#d32c58'],
      绿色: ['#e0f8eb', '#a0e3d4', '#136e67'], 蓝色: ['#e1f7ff', '#a9d8fa', '#255da6'],
      紫色: ['#f3eaff', '#c9b5ff', '#7c46c6'], 红色: ['#ffeedb', '#ff8f80', '#b62c3d'],
      黄色: ['#fff6bf', '#ffd761', '#d74520'], 夜空: ['#34315f', '#746ab0', '#ffdb87'],
      白色: ['#ffffff', '#ffffff', '#8861b6'], 黑色: ['#191628', '#080911', '#ffc774']
    };
    const poses = {
      挥爪:[3,2,3,2,0,1,0,2], 眨眼:[1,1,0,0,0,0,1,0], 歪头:[0,0,1,0,0,0,1,0],
      点头:[1,0,0,1,1,0,0,0], 摇头:[0,0,1,0,0,0,1,0], 鞠躬:[40,40,21,13,39,13,40,40],
      鼓掌:[2,3,2,0,2,3,2,0], 跳舞:[3,2,0,14,3,2,0,14], 转圈:[37,38,39,4,5,38,37,36],
      比心:[3,3,2,0,1,0,2,3], 飞吻:[15,15,0,1,0,1,0,15], 吐舌:[15,15,0,0,1,0,14,15],
      作揖:[43,43,45,2,1,0,2,43], 大叫:[14,14,0,1,14,0,0,14], 打字:[8,9,8,9,8,9,8,9],
      奔跑:[17,18,19,16,17,18,19,16], 散步:[5,6,7,4,5,6,7,4], 起跳:[22,22,42,40,21,28,41,22],
      跳扑:[29,30,31,24,25,28,41,29], 飞翔:[35,34,35,29,35,34,35,29], 伸懒腰:[20,20,20,13,39,40,21,20],
      打滚:[23,23,46,10,46,23,23,23], 露肚皮:Array(8).fill(23), 睡觉:Array(8).fill(11),
      趴下:[10,10,46,46,21,46,10,10], 潜行:[25,24,25,26,27,24,25,24], 拍打:[26,27,24,26,27,44,45,24],
      嗅嗅:[31,30,31,24,31,31,24,30], 探头:[0,1,0,0,1,0,0,0], 发呆:[0,0,0,1,0,0,0,0],
      跺脚:[36,36,3,36,36,36,3,36], 发抖:[0,0,1,0,0,1,0,0], 吃东西:[15,14,15,0,1,0,14,15],
      坐下:[0,0,1,0,36,0,0,0], 抬头:[32,32,33,34,32,47,12,32]
    };
    const moods = '自然 开心 害羞 心动 流泪 委屈 生气 疑惑 震惊 紧张 酷酷 困倦 调皮 晕乎乎 得意'.split(' ');
    const effects = '无特效 爱心 星星 彩带 音符 火焰 下雨 下雪 泡泡 花瓣 速度线 闪电 问号 感叹号 呼噜'.split(' ');
    const props = { 无道具:'', 小鱼:'🐟', 小球:'🎾', 蛋糕:'🎂', 鲜花:'🌹', 礼物:'🎁', 咖啡:'☕', 红包:'🧧', 星星棒:'🪄' };
    const speeds = { 慢: 20, 正常: 13, 快: 8 };
    const shelves = ['常用', '心情', '日常'];
    const classics = [[3,2,3,2,0,1,0,2], [15,0,1,0,15,0], [8,9,8,9,8,9], [14,14,0,1,0,14], poses.奔跑, poses.睡觉];
    const baiWave = [3,3,0,3,3,0,1,0];
    const classicDelays = [17, 21, 14, 17, 11, 26];
    const examples = [
      '开心地转圈，再比心，粉色背景', '委屈地趴下，眼泪汪汪，天上下雨', '生气地跺脚，头顶冒火',
      '一脸疑惑地歪头，冒出问号', '害羞地探头，送你一朵花', '疯狂跳舞，周围飘着音符',
      '先愣住，震惊地往左逃跑，速度线', '认真鞠躬，周围闪着星星', '困倦地伸懒腰，然后躺平，紫色背景',
      '开心地打滚，露肚皮，绿色背景', '得意地鼓掌，满天彩带', '调皮地吐舌头，眨眨眼，吹泡泡'
    ];
    const featured = [
      ['收到！','挥爪','自然','橙色','感叹号'], ['贴贴','比心','自然','粉色','爱心'],
      ['在敲了','打字','自然','绿色','无特效'], ['好耶！','起跳','自然','黄色','彩带'],
      ['我先溜了','奔跑','自然','蓝色','速度线'], ['晚安啦','睡觉','自然','夜空','呼噜','慢'],
      ['送你一颗心','转圈 比心','开心','粉色','爱心'], ['哄哄我嘛','趴下','委屈','蓝色','下雨','慢'],
      ['我生气了！','跺脚','生气','红色','火焰'], ['啊？','歪头','疑惑','紫色','问号'],
      ['偷偷想你','探头','害羞','粉色','花瓣','正常','鲜花'], ['嗨起来！','跳舞','开心','黄色','音符','快'],
      ['打扰了','发呆 奔跑','震惊','蓝色','速度线','快','无道具',true], ['谢谢老板','鞠躬','得意','橙色','星星'],
      ['先歇一会','伸懒腰 趴下','困倦','紫色','呼噜','慢'], ['求摸摸','打滚 露肚皮','开心','绿色','爱心'],
      ['太厉害了','鼓掌','得意','黄色','彩带'], ['略略略','吐舌 眨眼','调皮','绿色','泡泡']
    ].map(([caption, moves, mood, color, effect, speed = '正常', prop = '无道具', left = false], i) => ({
      caption, original: caption, color, effect, speed, prop, left, prompt: examples[i - 6] || '',
      beats: moves.split(' ').map(move => ({ move, mood })), classic: i < 6 ? i : null
    }));

    // Eye landmarks from real client PawWardrobe.swift
    const eyes = [
      [
        [181,89,37,-0.23],[181,90,37,-0.23],[176,88,37,-0.23],[172,86,37,-0.23],[267,138,-32,0.05],[266,135,-32,0.05],
        [267,144,-32,0.05],[266,136,-32,0.05],[169,94,41,-0.24],[164,94,41,-0.24],[104,206,44,-0.22],null,
        [221,81,29,-0.26],[240,84,31,-0.22],[176,55,36,-0.17],[174,77,37,-0.18],[268,138,-31,0],[269,136,-30,-0.09],
        [260,171,-28,0],[269,153,-30,0.03],[220,235,-28,0.14],[244,200,24,-0.18],[153,37,-25,-0.59],null,
        [257,160,-31,0.68],[261,209,-29,0.65],[255,171,-31,0.73],[243,222,-27,0.61],[270,265,-27,0.61],[250,203,-28,0.51],
        [253,253,-31,0.82],[261,269,-31,0.75],[247,44,-30,-0.42],[201,106,-25,-0.33],[190,43,-26,-0.35],[203,44,-26,-0.4],
        [172,116,28,0],[219,111,24,-0.08],[246,99,-31,0.19],[274,114,-28,0.14],[275,187,-31,0.35],[277,156,-28,0.21],
        [278,209,-27,0.54],[269,56,-30,-0.1],[253,192,-29,0.72],[260,249,-30,0.73],[260,183,-30,0.12],[255,77,-34,0.16]
      ],
      [
        [124,79,38,-0.08],[124,80,38,-0.08],[127,83,38,-0.18],[125,82,38,-0.18],[287,181,-20,0.1],[287,181,-20,0.1],
        [287,181,-20,0.1],[287,181,-20,0.1],[159,95,46,-0.09],[154,97,46,-0.09],[88,238,43,-0.16],null,
        [225,75,28,-0.11],[274,106,33,-0.11],[151,54,31,-0.17],[166,77,36,-0.13],[287,187,-19,0.09],[268,190,-19,-0.02],
        [273,205,-17,0.12],[282,194,-20,0.1],[224,231,-25,-0.07],[277,230,23,-0.14],[193,36,-20,-0.51],null,
        [257,165,-27,0.59],[264,231,-23,0.42],[255,165,-27,0.59],[250,240,-21,0.49],[268,277,-22,0.38],[256,230,-21,0.45],
        [246,256,-28,0.47],[253,275,-27,0.59],[275,56,-24,-0.42],[220,139,-19,-0.28],[190,34,-20,-0.44],[213,47,-21,-0.52],
        [174,118,29,0],[227,114,27,-0.08],[264,103,-25,0.14],[287,117,-20,0.07],[285,171,-23,0.21],[289,174,-20,0.09],
        [276,225,-20,0.07],[282,85,-22,0.03],[264,196,-24,0.47],[266,249,-27,0.52],[264,173,-27,0.17],[255,68,-30,0.24]
      ],
      [
        [198,93,46,-0.11],[188,96,46,-0.11],[186,94,46,-0.11],[177,92,46,-0.15],[281,180,-25,0.16],[281,176,-25,0.16],
        [271,182,-24,0.14],[281,179,-25,0.16],[183,102,51,-0.11],[176,100,51,-0.02],[227,179,52,-0.13],null,
        [230,80,32,-0.14],[268,104,35,-0.05],[173,56,35,-0.11],[170,86,40,-0.11],[284,177,-23,0.09],[283,178,-23,0.03],
        [270,196,-19,0.14],[284,184,-22,0.14],[207,204,-25,-0.09],[257,228,29,-0.14],[192,48,-20,-0.44],null,
        [258,166,-27,0.59],[266,224,-24,0.56],[253,168,-27,0.72],[242,231,-21,0.56],[270,278,-21,0.59],[262,211,-21,0.4],
        [248,256,-29,0.61],[259,276,-27,0.59],[273,56,-23,-0.42],[218,120,-20,-0.38],[192,35,-20,-0.4],[208,45,-21,-0.44],
        [170,122,27,0],[222,118,25,-0.09],[264,109,-25,0.19],[284,118,-23,0.21],[282,156,-22,0.12],[284,167,-20,0.05],
        [274,209,-20,0.28],[275,62,-24,0.09],[253,194,-27,0.59],[257,246,-28,0.63],[270,182,-25,0.17],[250,71,-28,0.26]
      ]
    ];

    const glimmer = new Path2D('M 0 -1 C .05 -.26 .27 -.05 .88 0 Q .08 .06 0 1 Q -.08 .06 -.88 0 Q -.08 -.06 0 -1 Z');
    const heart = new Path2D('M 0 -.43 C -.54 -1.3 -1.94 -.39 0 1 C 1.94 -.39 .54 -1.3 0 -.43 Z');
    const drop = new Path2D('M 0 -1 C -.25 -.46 -1.1 .91 0 1 C 1.1 .91 .25 -.46 0 -1 Z');
    const makeCanvas = (w, h = w) => { const c = document.createElement('canvas'); c.width = w; c.height = h; return c; };
    const describe = card => card.beats.map(b => (b.mood === '自然' ? '' : b.mood) + b.move).join(' → ');
    const lengthOf = card => card.classic == null ? card.beats.length * 8 : classics[card.classic].length;
    const delayOf = card => card.classic == null ? speeds[card.speed] : classicDelays[card.classic];

    function line(ctx, x, y, dx, dy, color, width = 10) {
      ctx.strokeStyle = color; ctx.lineWidth = width; ctx.lineCap = 'round';
      ctx.beginPath(); ctx.moveTo(x, y); ctx.lineTo(x + dx, y + dy); ctx.stroke();
    }
    function oval(ctx, x, y, rx, ry, color) {
      ctx.fillStyle = color; ctx.beginPath(); ctx.ellipse(x, y, rx, ry, 0, 0, TAU); ctx.fill();
    }
    function shape(ctx, path, x, y, size, color, angle = 0) {
      ctx.save(); ctx.translate(x, y); ctx.rotate(angle); ctx.scale(size, size);
      ctx.fillStyle = color; ctx.fill(path); ctx.restore();
    }
    function symbol(ctx, value, x, y, size, color = '', angle = 0) {
      ctx.save(); ctx.translate(x, y); ctx.rotate(angle);
      ctx.font = color ? `900 ${size}px "PingFang SC", "Microsoft YaHei", sans-serif` : `${size}px "Apple Color Emoji", "Segoe UI Emoji", sans-serif`;
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillStyle = color || '#342337';
      if (color) {
        ctx.strokeStyle = '#fff'; ctx.lineJoin = 'round'; ctx.lineWidth = size * 0.105;
        ctx.strokeText(value, 0, 0);
      }
      ctx.fillText(value, 0, 0); ctx.restore();
    }

    function face(ctx, mark, mood) {
      if (!mark || mood === '自然') return;
      const [x, y, spread, angle] = mark;
      ctx.save(); ctx.translate(x, y); ctx.rotate(angle);
      ctx.scale(Math.abs(spread), Math.abs(spread));
      if (mood === '酷酷' && spread > 0) line(ctx, -0.3, 0, 0.6, 0, '#212235', 0.1);
      for (const side of spread > 0 ? [-1, 1] : [0]) {
        const ex = side / 2, sign = side || -1;
        if (['开心', '害羞', '心动', '调皮', '得意'].includes(mood)) {
          const cheek = ex + sign * 0.19;
          oval(ctx, cheek, 0.285, 0.26, 0.105, mood === '害羞' ? '#ff5573ba' : '#ff55737e');
          for (const d of [-0.1, 0, 0.1]) line(ctx, cheek + d - 0.025, 0.33, 0.05, -0.09, '#fff6e9', 0.032);
          if (mood === '心动') shape(ctx, heart, ex, 0, 0.215, '#ed3863');
        } else if (mood === '委屈' || mood === '流泪') {
          const r = mood === '流泪' ? 0.28 : 0.19;
          shape(ctx, drop, ex, 0.08 + r, r, '#53c8ff');
          oval(ctx, ex - 0.04, 0.05 + r * 1.5, 0.03, 0.04, '#fff');
        } else if (mood === '酷酷') {
          oval(ctx, ex, 0, 0.405, 0.28, '#202235'); line(ctx, ex - 0.2, 0.02, 0.12, -0.13, '#999daf', 0.05);
        } else if (mood === '困倦') {
          oval(ctx, ex, 0.18, 0.2, 0.05, '#4c4d9a88');
        } else if (mood === '晕乎乎') {
          ctx.beginPath(); ctx.moveTo(ex, 0);
          for (let i = 1; i <= 36; i++) ctx.lineTo(ex + 0.007 * i * Math.cos(i * 0.35), 0.007 * i * Math.sin(i * 0.35));
          ctx.strokeStyle = '#402a53'; ctx.lineWidth = 0.06; ctx.stroke();
        } else {
          const dy = (mood === '生气' ? -0.19 : mood === '紧张' ? 0.12 : 0) * sign;
          const top = mood === '疑惑' && side > 0 ? -0.4 : -0.25;
          for (const [ink, w] of [['#fff', 0.1], ['#422734', 0.06]]) {
            ctx.beginPath(); ctx.moveTo(ex - 0.21, top - dy / 2);
            ctx.quadraticCurveTo(ex, top - (mood === '生气' ? 0 : 0.13), ex + 0.21, top + dy / 2);
            ctx.strokeStyle = ink; ctx.lineWidth = w; ctx.stroke();
          }
        }
      }
      ctx.restore();
    }

    function portrait(art, frame, mood) {
      const key = frame + mood;
      if (art.sprites.has(key)) return art.sprites.get(key);
      const layer = makeCanvas(512), pen = layer.getContext('2d', { willReadFrequently: true });
      pen.save();
      drawDressed(pen, art.pet, frame, 256, 448, 320, 1, art.look);
      pen.restore();
      pen.translate(96, 146);
      if (mood !== '酷酷' || !art.look[2]) face(pen, eyes[art.pet][frame], mood);
      pen.resetTransform();
      const rgba = pen.getImageData(0, 0, 512, 512).data;
      let l = 512, t = 512, r = -1, b = -1;
      for (let i = 0; i < 512 * 512; i++) {
        if (rgba[i * 4 + 3] < 40) continue;
        const x = i & 511, y = i >> 9;
        l = Math.min(l, x); r = Math.max(r, x); t = Math.min(t, y); b = y;
      }
      if (r < 0) throw new Error('未能读取宠物动作');
      const output = makeCanvas(r - l + 21, b - t + 21), edge = output.getContext('2d');
      const dx = 10 - l, dy = 10 - t;
      for (let i = 0; i < 12; i++) {
        const a = i * TAU / 12;
        edge.drawImage(layer, dx + 5 * Math.cos(a), dy + 5 * Math.sin(a));
      }
      edge.globalCompositeOperation = 'source-in';
      edge.fillStyle = 'white'; edge.fillRect(0, 0, output.width, output.height);
      edge.globalCompositeOperation = 'source-over';
      edge.drawImage(layer, dx, dy);
      if (art.sprites.size >= 32) art.sprites.delete(art.sprites.keys().next().value);
      art.sprites.set(key, output);
      return output;
    }

    function background(ctx, card, phase) {
      const [top, bottom, ink] = colors[card.color];
      const wash = ctx.createLinearGradient(0, 0, 0, SIZE);
      wash.addColorStop(0, top); wash.addColorStop(1, bottom);
      ctx.fillStyle = wash; ctx.fillRect(0, 0, SIZE, SIZE);
      const pulse = Math.sin(phase);
      const star = (x, y, r, color = ink) => shape(ctx, glimmer, x, y, r, color);
      if (card.classic === 0) {
        for (let i = 0; i < 3; i++) {
          const a = i * 0.55 + 0.16, u = Math.cos(a), v = -Math.sin(a);
          line(ctx, 349 + 46 * u, 132 + 46 * v, (27 + 6 * pulse) * u, (27 + 6 * pulse) * v, ink);
        }
        star(72, 125, 26 + 5 * pulse); star(48, 170, 15, '#fff');
      } else if (card.classic === 2) {
        for (const s of [-1, 1]) {
          const x = 240 + s * (154 + pulse * 6);
          line(ctx, x, 112, s * 27, 25, ink); line(ctx, x + s * 27, 137, -s * 27, 25, ink);
        }
        for (let i = 0; i < 3; i++) {
          ctx.globalAlpha = 0.45 + 0.4 * Math.cos(phase - i * 1.2);
          oval(ctx, 357 + 29 * i, 273, 7.5, 7.5, ink);
        }
        ctx.globalAlpha = 1;
      } else if (card.effect === '爱心') {
        const tint = card.classic === 1 ? ink : '#e93a66';
        shape(ctx, heart, 75, 114 - 9 * pulse, 40 + 3 * pulse, tint, -0.26);
        shape(ctx, heart, 404, 157 + 8 * pulse, 30 - 4 * pulse, tint, 0.25);
        shape(ctx, heart, 374, 75 - 10 * pulse, 18, tint, 0.38);
        star(48, 206, 15, '#fff');
      } else if (card.effect === '彩带') {
        for (let i = 0; i < 12; i++) {
          line(ctx, (i < 6 ? 51 : 400) + 23 * Math.sin(i * 2.41), 335 - (i % 6) * 49 - 9 * Math.sin(phase + i),
            13 * Math.cos(i + phase), -16, [ink, '#fff', '#198e83'][i % 3]);
        }
        star(100, 57, 22 + 3 * pulse, '#fff'); star(375, 86, 26 - 3 * pulse);
      } else if (card.effect === '速度线') {
        ctx.save();
        if (card.left) { ctx.translate(SIZE, 0); ctx.scale(-1, 1); }
        [111, 64, 88].forEach((w, i) => line(ctx, 46 + 10 * Math.sin(phase + i), 91 + 27 * i, w, 0, ink));
        star(414, 91, 19 + 4 * pulse, '#fff'); ctx.restore();
      } else if (card.effect === '呼噜') {
        ctx.fillStyle = ink; ctx.beginPath(); ctx.arc(372, 98, 44, 0.02, 4.84);
        ctx.quadraticCurveTo(356, 114, 416, 98); ctx.fill();
        star(78, 95, 24 + 6 * pulse); star(289, 110, 15 - 3 * pulse, '#fff');
        for (const offset of [0, 0.5]) {
          const t = (phase / TAU + offset) % 1, x = 125 + 93 * t, y = 137 - 84 * t, s = 11 + 22 * t;
          ctx.globalAlpha = Math.sin(Math.PI * t);
          const color = card.color === '夜空' ? '#fff1c9' : ink;
          line(ctx, x, y - s, s, 0, color, 4 + 3 * t); line(ctx, x + s, y - s, -s, s, color, 4 + 3 * t); line(ctx, x, y, s, 0, color, 4 + 3 * t);
        }
        ctx.globalAlpha = 1;
      } else if (card.effect === '感叹号' || card.effect === '问号') {
        const mark = card.effect === '感叹号' ? '!' : '?';
        symbol(ctx, mark, 72, 112 + 6 * pulse, 91, ink, -0.23);
        symbol(ctx, mark, 392, 78 - 8 * pulse, 70, ink, 0.17);
        symbol(ctx, mark, 422, 148 + 5 * pulse, 40, ink, 0.4);
      } else if (card.effect === '火焰' || card.effect === '闪电') {
        for (let i = 0; i < 3; i++) {
          symbol(ctx, card.effect === '火焰' ? '🔥' : '⚡', [72, 414, 387][i], [142, 198, 74][i] + 10 * pulse, [80, 60, 90][i] + 6 * pulse, '', i * 0.21 - 0.2);
        }
      } else if (card.effect !== '无特效') {
        for (let i = 0; i < 16; i++) {
          const p = phase + i * 2.31, f = (i * 0.384 + phase / TAU) % 1;
          const x = (i % 2 ? 409 : 71) + 40 * Math.sin(i * 5.2) + 8 * Math.sin(p);
          const y = 38 + 310 * (card.effect === '泡泡' ? 1 - f : f);
          const r = 7 + (i % 4) * 4;
          switch (card.effect) {
            case '星星': star(x, 50 + i * 20, r + 6 * Math.cos(p), i % 3 ? ink : '#fff'); break;
            case '下雨': line(ctx, x, y, 6, -18, '#509ddaca', 5); break;
            case '下雪': oval(ctx, x, y, r / 2, r / 2, '#fff'); break;
            case '音符': if (i % 3 === 0) symbol(ctx, i % 2 ? '♪' : '♫', x, 55 + i * 20 + 12 * Math.cos(p), 44 + i, ink, 0.25 * Math.sin(p)); break;
            case '花瓣': ctx.save(); ctx.translate(x, y); ctx.rotate(p); oval(ctx, 0, 0, 6, 14, i % 3 ? '#ff94b8' : '#fff'); ctx.restore(); break;
            case '泡泡': oval(ctx, x, y, r, r, '#fffffe52'); ctx.strokeStyle = '#fff'; ctx.lineWidth = 3; ctx.stroke(); oval(ctx, x - r * 0.34, y - r * 0.34, r * 0.19, r * 0.19, '#fff'); break;
          }
        }
      }
    }

    function motion(move, i, phase) {
      const swing = Math.sin(phase), beat = Math.cos(phase), fast = Math.cos(phase * 2);
      let x = 0, y = 0, tilt = 0, scale = 1, flip = false;
      switch (move) {
        case '转圈': x = 36 * swing; y = -24 + beat * 23; scale = 0.84 + 0.12 * beat; flip = i >= 4 && i <= 6; tilt = swing * 0.08; break;
        case '起跳': case '跳扑': {
          const t = ((i + 2) % 8) / 4;
          y = 14 - (move === '起跳' ? 68 : 49) * Math.max(0, 4 * t * (1 - t)); scale = 0.88;
          x = move === '起跳' ? 0 : 44 * swing; break;
        }
        case '飞翔': x = 38 * swing; y = -18 * beat; scale = 0.9; tilt = 0.09 * swing; break;
        case '跳舞': case '鼓掌': x = 24 * beat; y = -7 - 11 * fast; tilt = 0.15 * beat; flip = i >= 4; scale = 0.93; break;
        case '打滚': tilt = phase; scale = 0.78; x = -30 * swing; break;
        case '露肚皮': tilt = -beat * 0.13; x = 12 * beat; break;
        case '歪头': tilt = -0.23 * beat; x = -14 * beat; scale = 0.91; break;
        case '点头': case '作揖': y = 12 * fast; tilt = -0.036 * fast; scale = 0.95 + 0.03 * fast; break;
        case '跺脚': y = -12 + 14 * fast; tilt = -0.065 * beat; scale = 0.92; break;
        case '摇头': x = 15 * fast; tilt = -fast * 0.09; break;
        case '发抖': x = i % 2 ? -6 : 6; tilt = -0.025 * fast; break;
        case '探头': x = 78 - 50 * beat; y = 28 - 36 * beat; tilt = -0.21; scale = 0.89; break;
        case '奔跑': case '散步': case '潜行': x = (move === '奔跑' ? 25 : 15) * swing; y = -4 * fast; scale = 0.92; break;
        case '嗅嗅': case '拍打': x = 13 * fast; y = -5 * fast; break;
        case '鞠躬': case '伸懒腰': tilt = 0.08 * beat; y = 6 * beat; break;
        case '趴下': case '睡觉': scale = 0.975 + 0.025 * beat; break;
        case '大叫': case '飞吻': case '发呆': case '比心': scale = 0.946 + 0.054 * beat; y = -5 * beat; break;
        case '吃东西': case '吐舌': y = -6 * fast; tilt = -0.044 * fast; break;
        default: y = -4 * swing; tilt = move === '眨眼' ? -0.1 * beat : 0;
      }
      return { x, y, tilt, scale, flip };
    }

    function drawLabel(ctx, value) {
      ctx.save(); ctx.translate(240, 425);
      ctx.font = '900 60px "Hiragino Maru Gothic ProN", "PingFang SC", "Microsoft YaHei", sans-serif';
      const metrics = ctx.measureText(value);
      const width = (metrics.actualBoundingBoxLeft + metrics.actualBoundingBoxRight) || metrics.width;
      const height = (metrics.actualBoundingBoxAscent + metrics.actualBoundingBoxDescent) || 60;
      const factor = Math.min(1, 406 / width, 76 / height);
      ctx.scale(factor, factor);
      const x = (metrics.actualBoundingBoxLeft || 0) - width / 2;
      const y = ((metrics.actualBoundingBoxAscent || 50) - (metrics.actualBoundingBoxDescent || 10)) / 2;
      ctx.lineJoin = 'round'; ctx.lineWidth = 14; ctx.strokeStyle = '#fff';
      ctx.strokeText(value, x, y);
      ctx.lineWidth = 1.5; ctx.fillStyle = ctx.strokeStyle = '#342337';
      ctx.strokeText(value, x, y); ctx.fillText(value, x, y);
      ctx.restore();
    }

    function spriteAt(art, card, step) {
      const beat = card.beats[Math.floor(step / 8)];
      const cells = card.classic == null ? poses[beat.move] : (card.classic === 0 && art.pet === 0 ? baiWave : classics[card.classic]);
      return portrait(art, cells[step % 8], beat.mood);
    }

    function drawStickerFrame(ctx, art, card, step, sprite = spriteAt(art, card, step)) {
      const classic = card.classic, i = step % 8;
      const { move, mood } = card.beats[Math.floor(step / 8)];
      const phase = i * TAU / (classic == null ? 8 : classics[classic].length), pulse = Math.cos(phase);
      const caption = card.caption.trim();
      background(ctx, card, phase);
      const sign = card.left ? -1 : 1;
      const pos = classic == null ? motion(move, i, phase) : {
        x: classic === 4 ? 10 * Math.sin(phase) : 0,
        y: classic === 3 ? -22 * Math.max(0, pulse) : classic === 2 || classic === 5 ? 0 : -5 * Math.sin(phase),
        tilt: 0, scale: 1, flip: false
      };
      const w = classic === 4 || classic === 5 ? 431 : 404;
      const h = classic === 5 ? 220 : caption ? 333 : 392;
      const scale = Math.min(w / sprite.width, h / sprite.height) * pos.scale;
      const cx = 240 + sign * pos.x;
      let cy = (caption ? 205 : 240) + pos.y;
      if (classic != null) cy = (caption ? 371 : 408) - (h - sprite.height * scale) * 0.36 - sprite.height * scale / 2 + pos.y;
      ctx.save();
      if (caption) { ctx.beginPath(); ctx.rect(0, 0, 480, 385); ctx.clip(); }
      ctx.translate(cx, cy); ctx.scale((pos.flip ? -1 : 1) * sign * scale, scale); ctx.rotate(pos.tilt);
      ctx.shadowColor = '#39203547'; ctx.shadowBlur = 8; ctx.shadowOffsetY = 6;
      ctx.drawImage(sprite, -sprite.width / 2, -sprite.height / 2);
      ctx.restore();
      if (classic == null) {
        if (move === '比心') shape(ctx, heart, cx, 271 - 8 * pulse, 49 + 7 * pulse, '#ee3865', 0.12 * Math.sin(phase));
        if (move === '飞吻') shape(ctx, heart, 240 + sign * (74 + i * 14), 172 - i * 11, 28 + i * 2, '#ee3865', -0.18);
        if (move === '鼓掌') for (const s of [-1, 1]) shape(ctx, glimmer, 240 + s * 82, 248 - 12 * pulse, 20 + 9 * Math.cos(2 * phase), '#ffc600');
        if (move === '转圈') {
          ctx.save(); ctx.setLineDash([35, 9, 7, 9]); ctx.lineDashOffset = -phase * 14;
          ctx.beginPath(); ctx.moveTo(52, 248); ctx.bezierCurveTo(40, 354, 456, 315, 428, 228);
          ctx.lineWidth = 5; ctx.strokeStyle = '#ffffffe6'; ctx.stroke(); ctx.restore();
        }
        if (mood === '生气' || mood === '紧张') symbol(ctx, mood === '生气' ? '💢' : '💦', 332, 118 + 6 * pulse, 54);
        if (props[card.prop]) {
          const ball = card.prop === '小球';
          symbol(ctx, props[card.prop], ball ? 240 + sign * (145 + 40 * Math.sin(phase)) : cx + sign * 65,
            ball ? 339 - 86 * (1 - pulse) : (move === '吃东西' ? 227 : 292) + 8 * pulse, ball ? 70 : 86, '', 0.1 * pulse);
        }
      }
      if (caption) drawLabel(ctx, caption);
    }

    function interpret(input, card) {
      const quoted = input.match(/[“"「《]([^”"」》]*)[”"」》]/u);
      let text = input.replace(quoted?.[0] || '', '');
      const aliases = {
        '挥手|招手|打招呼|拜拜':'挥爪', '眨眨眼':'眨眼', '歪着头':'歪头', '点点头':'点头', '摇摇头':'摇头',
        '低头|弯腰|道歉':'鞠躬', '拍手|拍爪':'鼓掌', '蹦迪|跳起舞':'跳舞', '转一圈|转个圈|旋转':'转圈',
        '比个心|比爱心':'比心', '亲亲':'飞吻', '舔鼻子':'吐舌', '拜年':'作揖', '喊叫|汪汪|喵喵':'大叫',
        '敲键盘|写代码|工作':'打字', '逃跑|飞奔|开溜|冲刺|跑起来':'奔跑', '走路|漫步':'散步',
        '跳起来|跳跃|蹦起来':'起跳', '飞扑|扑向':'跳扑', '飞起来':'飞翔', '伸个懒腰':'伸懒腰', '翻滚':'打滚',
        '打盹|入睡':'睡觉', '躺下|躺平|趴着':'趴下', '偷偷走':'潜行', '闻闻':'嗅嗅', '偷看':'探头',
        '愣住|呆住':'发呆', '颤抖':'发抖', '吃饭|干饭':'吃东西', '坐着':'坐下', '仰望':'抬头',
        '难过|伤心|不开心':'委屈', '高兴|快乐|欢快':'开心', '哭|眼泪':'流泪', '愤怒':'生气', '发火|冒火':'火焰',
        '惊讶|吃惊':'震惊', '好奇|困惑':'疑惑', '害怕':'紧张', '困了|犯困':'困倦', '眩晕':'晕乎乎',
        '一朵花|玫瑰|送花':'鲜花', '网球|皮球':'小球', '魔法棒':'星星棒', '飘雪|雪花':'下雪',
        '音乐':'音符', '彩纸|庆祝':'彩带', '雨滴':'下雨', '星光|闪光':'星星', '樱花':'花瓣',
        '打呼':'呼噜', '粉红':'粉色', '薄荷绿':'绿色', '天蓝':'蓝色', '星空|夜晚':'夜空'
      };
      for (const [terms, value] of Object.entries(aliases)) text = text.replace(new RegExp(terms, 'g'), value);
      const hits = words => [...text.matchAll(new RegExp(words.join('|'), 'g'))]
        .filter(m => !/(?:不要|别|别再|不用)$/.test(text.slice(0, m.index)));
      const moves = hits(Object.keys(poses)).slice(0, 3), feelings = hits(moods);
      const color = hits(Object.keys(colors))[0]?.[0], prop = hits(Object.keys(props))[0]?.[0];
      const effect = hits(effects)[0]?.[0];
      const speed = /慢/.test(text) ? '慢' : /快速|快点|飞快|加速|疯狂/.test(text) ? '快' : null;
      const direction = /向左|往左|朝左/.test(text) ? true : /向右|往右|朝右/.test(text) ? false : null;
      const caption = /无配文|去掉配文/.test(text) ? '' : quoted ? quoted[1].slice(0, 12) : null;
      if (!moves.length && !feelings.length && !color && !prop && !effect && !speed && direction == null && caption == null) return false;
      if (moves.length) {
        card.beats = moves.map((m, i) => ({
          move: m[0],
          mood: feelings.filter(f => f.index <= m.index).at(-1)?.[0] || (i === moves.length - 1 ? feelings[0]?.[0] : null) || '自然'
        }));
      } else if (feelings.length) {
        card.beats.forEach(b => { b.mood = feelings[0][0]; });
      }
      card.effect = effect || (moves.length ? { 睡觉: '呼噜', 比心: '爱心', 奔跑: '速度线', 跳舞: '音符' }[moves.at(-1)[0]] || '无特效' : card.effect);
      card.color = color || card.color;
      card.prop = prop || (moves.length ? '无道具' : card.prop);
      card.speed = speed || card.speed;
      card.left = direction ?? card.left;
      card.caption = caption ?? card.caption;
      return true;
    }

    const host = document.getElementById('stickers-studio');
    const pickerHost = document.getElementById('st-picker');
    const formatHost = document.getElementById('sticker-format');
    const goWardrobeBtn = document.getElementById('st-go-wardrobe');

    const collections = [
      structuredClone(featured.slice(0, 6)),
      structuredClone(featured.slice(6, 12)),
      structuredClone(featured.slice(12, 18))
    ];
    let active = false, pet = 0, shelf = 0, idx = [0, 0, 0];
    let edit = null, format = 'GIF', step = 0, timer = 0, art = null, exporting = false;
    const selected = () => collections[shelf][idx[shelf]];
    const displayed = () => edit ? edit.card : selected();

    function mount() {
      pickerHost.innerHTML = PETS.map(p =>
        `<button type="button" data-st-pet="${p.id}" aria-pressed="${p.id === pet}">` +
        `<canvas class="roster-avatar" data-pet-avatar="${p.id}" width="44" height="44" aria-hidden="true"></canvas>` +
        `<span>${p.name}</span></button>`
      ).join('');
      pickerHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-st-pet]');
        if (!btn) return;
        pet = Number(btn.dataset.stPet);
        state.editPet = pet;
        if (state.rosterMask !== 7) state.rosterMask = 1 << pet;
        syncPicker();
        loadArt();
      });

      goWardrobeBtn.addEventListener('click', () => {
        state.editPet = pet;
        window.PawWizard?.goTo(1);
      });

      formatHost.className = 'st-formats glass';
      formatHost.setAttribute('role', 'group');
      formatHost.setAttribute('aria-label', '导出格式');
      formatHost.innerHTML = `
        <button type="button" data-fmt="GIF" aria-pressed="true">${icon('play', 14)}<span>动图 GIF</span></button>
        <button type="button" data-fmt="JPG" aria-pressed="false">${icon('image', 14)}<span>静态 JPG</span></button>`;
      formatHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-fmt]');
        if (!btn) return;
        format = btn.dataset.fmt;
        formatHost.querySelectorAll('[data-fmt]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.fmt === format)));
        renderFooter();
        repaint();
      });

      host.addEventListener('click', handleClick);
      host.addEventListener('input', handleInput);
      host.addEventListener('change', handleChange);
    }

    function syncPicker() {
      pickerHost.querySelectorAll('[data-st-pet]').forEach(b => {
        b.setAttribute('aria-pressed', String(Number(b.dataset.stPet) === pet));
      });
      renderPetPickers();
    }

    function renderPanelBody() {
      if (edit) {
        const c = edit.card;
        const beatCount = c.beats.length;
        const inner = edit.writing ? `
          <div class="st-writer">
            <textarea id="st-prompt" maxlength="160" placeholder="例如：开心地挥爪，粉色背景，配文“早上好”">${c.prompt || ''}</textarea>
            <div class="st-ideas">
              ${[0, 3, 5, 8].map(i => `<button type="button" class="st-idea-btn" data-st="idea${i}">${examples[i]}</button>`).join('')}
            </div>
          </div>` : `
          <div class="st-controls">
            <div class="st-row st-order">
              <strong>动作顺序</strong>
              <span class="st-order-count">${beatCount}/3</span>
              <button type="button" class="icon-btn" data-st="add-beat" aria-label="添加动作" title="添加动作" ${beatCount >= 3 ? 'disabled' : ''}>${icon('plus', 15)}</button>
            </div>
            ${c.beats.map(({ move, mood }, i) => `
              <div class="st-row">
                <span class="st-leading">${i + 1}</span>
                <label class="st-picker">${icon('walk', 14)}
                  <select data-field="move${i}" aria-label="第 ${i + 1} 个动作">${Object.keys(poses).map(m => `<option${m === move ? ' selected' : ''}>${m}</option>`).join('')}</select>
                </label>
                <label class="st-picker">${icon('smile', 14)}
                  <select data-field="mood${i}" aria-label="第 ${i + 1} 个表情">${moods.map(m => `<option${m === mood ? ' selected' : ''}>${m}</option>`).join('')}</select>
                </label>
                <button type="button" class="icon-btn" data-st="rem-beat${i}" aria-label="移除第 ${i + 1} 个动作" title="移除动作" ${beatCount <= 1 ? 'disabled' : ''}>${icon('minus', 15)}</button>
              </div>`).join('')}
            <div class="st-colors" role="group" aria-label="背景颜色">
              <span class="st-leading">${icon('palette', 15)}</span>
              ${Object.entries(colors).map(([name, [a, b]], i) =>
                `<button type="button" class="st-color${name === '夜空' || name === '黑色' ? ' st-deep' : ''}" data-st="color${i}" aria-pressed="${name === c.color}" title="${name}"><span style="background:linear-gradient(${a},${b})">${name === c.color ? icon('check', 13) : ''}</span></button>`
              ).join('')}
            </div>
            <div class="st-row">
              <label class="st-picker">${icon('sparkles', 14)}
                <select data-field="effect" aria-label="特效">${effects.map(ef => `<option${ef === c.effect ? ' selected' : ''}>${ef}</option>`).join('')}</select>
              </label>
              <label class="st-picker">${icon('gift', 14)}
                <select data-field="prop" aria-label="道具">${Object.keys(props).map(pr => `<option${pr === c.prop ? ' selected' : ''}>${pr}</option>`).join('')}</select>
              </label>
            </div>
            <div class="st-row">
              <span class="st-leading">${icon('timer', 15)}</span>
              <div class="st-chips" role="group" aria-label="播放节奏">
                ${Object.keys(speeds).map((sp, i) => `<button type="button" data-st="speed${i}" aria-pressed="${sp === c.speed}">${sp}</button>`).join('')}
              </div>
              <button type="button" class="icon-btn" data-st="flip" aria-pressed="${c.left}" title="左右翻转" aria-label="左右翻转">${icon('arrow-left-right', 16)}</button>
            </div>
          </div>`;
        return `
          <div class="st-heading">
            <div class="st-chips" role="group" aria-label="自定义方式">
              <button type="button" data-st="mode0" aria-pressed="${!edit.writing}">${icon('sliders', 14)}<span>选动作</span></button>
              <button type="button" data-st="mode1" aria-pressed="${edit.writing}">${icon('pencil', 14)}<span>写描述</span></button>
            </div>
            <button type="button" class="icon-btn" data-st="cancel" aria-label="取消编辑" title="取消编辑">${icon('x', 16)}</button>
          </div>
          <div class="st-editor">${inner}</div>`;
      }
      const list = collections[shelf];
      return `
        <div class="st-heading">
          <div class="st-chips" role="group" aria-label="表情分类">
            ${shelves.map((name, i) => `<button type="button" data-st="shelf${i}" aria-pressed="${shelf === i}">${name}</button>`).join('')}
          </div>
          <button type="button" class="ghost-pill glass" data-st="edit">${icon('wand', 14)}<span>自定义</span></button>
        </div>
        <div class="st-gallery">
          <div class="st-grid" role="group" aria-label="表情预设">
            ${list.map((item, i) =>
              `<button type="button" class="st-pick" data-st="pick${i}" aria-pressed="${idx[shelf] === i}" aria-label="${item.caption || describe(item)}"><canvas width="480" height="480"></canvas></button>`
            ).join('')}
          </div>
        </div>`;
    }

    function renderFooter() {
      const f = host.querySelector('.st-footer');
      if (!f) return;
      const c = displayed();
      const status = exporting ? `正在本机编码 480×480 ${format}…` : (c.classic == null ? describe(c) : '480 × 480 像素 · 客户端同款合成引擎');
      if (edit && edit.writing) {
        f.innerHTML = `<span class="st-status">可组合 1–3 个动作，配文放在引号里</span><div class="st-footer-actions"><button type="button" class="btn-primary" data-st="apply-prompt">${icon('sparkles', 15)}生成预览</button></div>`;
      } else {
        const disabled = exporting || !art?.ready ? 'disabled' : '';
        f.innerHTML = `<span class="st-status">${status}</span>
          <div class="st-footer-actions">
            ${edit ? `<button type="button" class="ghost-pill glass" data-st="apply">${icon('check', 14)}应用更改</button>` : ''}
            <button type="button" class="btn-primary" data-st="save" ${disabled}>${icon('download', 15)}保存 ${format}</button>
          </div>`;
      }
    }

    function renderLayout() {
      const c = displayed();
      const hasCap = c.caption.length > 0;
      const canRestore = !hasCap && !!selected().original;
      host.innerHTML = `
        <div class="st-main">
          <section class="st-left" aria-label="表情预览">
            <div class="st-picture">
              <canvas class="st-preview" width="480" height="480" role="img"></canvas>
              <div class="st-loading" ${art?.ready ? 'hidden' : ''}>正在载入 48 帧动作图集…</div>
            </div>
            <div class="st-caption">
              <input type="text" class="st-input" maxlength="12" value="${c.caption.replace(/"/g, '&quot;')}" placeholder="输入配文（最多 12 字）" aria-label="表情配文">
              <span class="st-count">${c.caption.length}/12</span>
              <button type="button" class="icon-btn st-cap-clear" data-st="clear-cap" aria-label="${hasCap ? '去掉配文' : '恢复默认配文'}" title="${hasCap ? '去掉配文' : '恢复默认配文'}" ${!hasCap && !canRestore ? 'disabled' : ''}>${icon(hasCap ? 'x' : 'rotate-ccw', 14)}</button>
            </div>
          </section>
          <section class="st-panel panel">${renderPanelBody()}</section>
        </div>
        <div class="st-footer"></div>`;
      renderFooter();
      repaint(true, true);
      const ta = host.querySelector('#st-prompt');
      if (ta) {
        ta.addEventListener('keydown', e => {
          if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
            e.preventDefault();
            host.querySelector('[data-st="apply-prompt"]')?.click();
          }
        });
      }
    }

    function play() {
      clearTimeout(timer);
      if (!active || !art?.ready || document.hidden) return;
      const card = displayed();
      const target = host.querySelector('.st-preview');
      if (!target) return;
      step %= lengthOf(card);
      drawStickerFrame(target.getContext('2d'), art, card, step);
      target.setAttribute('aria-label', `${PETS[pet].name} · ${card.caption || describe(card)}`);
      if (format === 'GIF' && !reduced.matches) {
        timer = setTimeout(() => { step++; play(); }, delayOf(card) * 10);
      }
    }

    function repaint(reset = true, allTiles = reset) {
      clearTimeout(timer);
      if (reset) step = 0;
      const ld = host.querySelector('.st-loading');
      if (ld) ld.hidden = !!art?.ready;
      if (!art?.ready) return;
      try {
        play();
        if (!edit) {
          host.querySelectorAll('.st-pick canvas').forEach((tile, i) => {
            if (allTiles || i === idx[shelf]) {
              drawStickerFrame(tile.getContext('2d'), art, collections[shelf][i], 0);
            }
          });
        }
      } catch { /* wait for art */ }
    }

    async function loadArt() {
      const current = art = { pet, look: getLook(pet).slice(), sprites: new Map(), ready: false };
      clearTimeout(timer);
      renderLayout();
      try {
        await ensurePetArt(current.pet, current.look);
        if (art !== current) return;
        current.ready = true;
        repaint(true, true);
        renderFooter();
      } catch {
        showToast('动作图集加载失败，请刷新重试');
      }
    }

    async function exportSticker() {
      if (exporting || !art?.ready) return;
      exporting = true;
      renderFooter();
      const card = structuredClone(displayed());
      const source = art;
      try {
        const tmp = makeCanvas(SIZE);
        const ctx = tmp.getContext('2d', { willReadFrequently: true });
        let blob;
        if (format === 'GIF') {
          const sprites = Array.from({ length: lengthOf(card) }, (_, i) => spriteAt(source, card, i));
          blob = await window.PawGIF(SIZE, SIZE, sprites.length, delayOf(card), i => {
            drawStickerFrame(ctx, source, card, i, sprites[i]);
            return ctx.getImageData(0, 0, SIZE, SIZE).data;
          });
        } else {
          drawStickerFrame(ctx, source, card, 0);
          blob = await new Promise(resolve => tmp.toBlob(resolve, 'image/jpeg', 0.94));
        }
        if (blob) {
          const name = (card.caption.trim() || PETS[pet].name).replace(/[\\/:*?"<>|]/g, '');
          downloadBlob(blob, `爪爪-${PETS[pet].name}-${name}.${format.toLowerCase()}`);
          state.playCount++;
          window.PawFocus?.updateStats();
          showToast(`已生成并保存 ${format} 表情包`);
        }
      } catch {
        showToast('导出失败，请稍后重试');
      } finally {
        exporting = false;
        if (active) renderFooter();
      }
    }

    function handleClick(e) {
      const btn = e.target.closest('[data-st]');
      if (!btn || btn.disabled) return;
      const id = btn.dataset.st;
      if (id.startsWith('shelf')) { shelf = Number(id.slice(5)); edit = null; renderLayout(); return; }
      if (id.startsWith('pick')) { idx[shelf] = Number(id.slice(4)); renderLayout(); return; }
      if (id === 'edit') { edit = { card: { ...structuredClone(selected()), classic: null }, writing: false }; renderLayout(); return; }
      if (id === 'apply') {
        if (edit) {
          collections[shelf][idx[shelf]] = structuredClone(edit.card);
          edit = null;
          renderLayout();
          showToast('已更新当前表情包');
        }
        return;
      }
      if (id === 'cancel') { edit = null; renderLayout(); return; }
      if (id === 'clear-cap') {
        const card = displayed();
        card.caption = card.caption ? '' : (selected().original || '');
        const inp = host.querySelector('.st-input');
        if (inp) inp.value = card.caption;
        const cnt = host.querySelector('.st-count');
        if (cnt) cnt.textContent = `${card.caption.length}/12`;
        btn.innerHTML = icon(card.caption ? 'x' : 'rotate-ccw', 14);
        btn.title = card.caption ? '去掉配文' : '恢复默认配文';
        btn.setAttribute('aria-label', btn.title);
        repaint(false, false);
        return;
      }
      if (id === 'add-beat' && edit && edit.card.beats.length < 3) {
        edit.card.beats.push({ move: '挥爪', mood: '开心' });
        renderLayout();
        return;
      }
      if (id.startsWith('rem-beat') && edit && edit.card.beats.length > 1) {
        edit.card.beats.splice(Number(id.slice(8)), 1);
        renderLayout();
        return;
      }
      if (id.startsWith('speed') && edit) {
        edit.card.speed = Object.keys(speeds)[Number(id.slice(5))];
        renderLayout();
        return;
      }
      if (id === 'mode0') { edit.writing = false; renderLayout(); return; }
      if (id === 'mode1') { edit.writing = true; renderLayout(); return; }
      if (id.startsWith('idea')) {
        edit.card.prompt = examples[Number(id.slice(4))];
        const ta = host.querySelector('#st-prompt');
        if (ta) ta.value = edit.card.prompt;
        return;
      }
      if (id === 'apply-prompt') {
        const val = (host.querySelector('#st-prompt')?.value || '').trim();
        edit.card.prompt = val;
        if (!interpret(val, edit.card)) {
          showToast('试试写入「挥爪、跳舞、比心、粉色背景」等词');
          return;
        }
        edit.writing = false;
        renderLayout();
        showToast('已按描述合成动态预览');
        return;
      }
      if (id.startsWith('color')) {
        edit.card.color = Object.keys(colors)[Number(id.slice(5))];
        renderLayout();
        return;
      }
      if (id === 'flip') {
        edit.card.left = !edit.card.left;
        renderLayout();
        return;
      }
      if (id === 'save') { exportSticker(); }
    }

    function handleInput(e) {
      if (e.target.matches('.st-input')) {
        const val = e.target.value.slice(0, 12);
        displayed().caption = val;
        const cnt = host.querySelector('.st-count');
        if (cnt) cnt.textContent = `${val.length}/12`;
        const clr = host.querySelector('[data-st="clear-cap"]');
        if (clr) {
          clr.innerHTML = icon(val ? 'x' : 'rotate-ccw', 14);
          clr.title = val ? '去掉配文' : '恢复默认配文';
          clr.setAttribute('aria-label', clr.title);
          clr.disabled = !val && !selected().original;
        }
        repaint(false, false);
      } else if (e.target.id === 'st-prompt' && edit) {
        edit.card.prompt = e.target.value;
      }
    }

    function handleChange(e) {
      const field = e.target.dataset.field;
      if (!field || !edit) return;
      if (field === 'effect' || field === 'prop') edit.card[field] = e.target.value;
      else {
        const i = Number(field.slice(-1));
        edit.card.beats[i][field.slice(0, -1)] = e.target.value;
      }
      repaint(true, false);
      renderFooter();
    }

    mount();

    return {
      enter() {
        pet = state.editPet;
        active = true;
        syncPicker();
        if (!art || art.pet !== pet || String(art.look) !== String(getLook(pet))) {
          loadArt();
        } else {
          renderLayout();
        }
      },
      leave() {
        active = false;
        clearTimeout(timer);
      },
      resume() {
        if (active && art?.ready) play();
      }
    };
  })();

  /* ========================================================================
     STEP 4: FOCUS COMPANION (Client-identical dial + auto-glasses on meadow)
     ======================================================================== */
  const PawFocus = (() => {
    const canvas = document.getElementById('focus-canvas');
    const rosterHost = document.getElementById('focus-roster');
    const glassesBtn = document.getElementById('focus-glasses-toggle');
    const lessBtn = document.getElementById('focus-less');
    const moreBtn = document.getElementById('focus-more');
    const dialBtn = document.getElementById('focus-dial');
    const stopBtn = document.getElementById('focus-stop');
    const clockEl = document.getElementById('focus-clock');
    const subEl = document.getElementById('focus-sub');
    const progressEl = document.getElementById('focus-progress');
    const ticksEl = document.getElementById('focus-ticks');
    const presetsHost = document.getElementById('focus-presets');

    let active = false;
    let rafId = 0;
    let idleTimer = 0;
    let tickTimer = 0;
    let celebratingUntil = 0;
    let focusDusk = -1;

    function mount() {
      lessBtn.innerHTML = icon('minus', 18);
      moreBtn.innerHTML = icon('plus', 18);
      glassesBtn.querySelector('.switch-icon').innerHTML = icon('glasses', 17);

      // Build 60 dial ticks
      let ticksSvg = '';
      for (let i = 0; i < 60; i++) {
        const ang = (i / 60) * Math.PI * 2;
        const major = i % 5 === 0;
        const r1 = major ? 94 : 98;
        const r2 = 102;
        ticksSvg += `<line x1="${(120 + Math.cos(ang) * r1).toFixed(1)}" y1="${(120 + Math.sin(ang) * r1).toFixed(1)}" x2="${(120 + Math.cos(ang) * r2).toFixed(1)}" y2="${(120 + Math.sin(ang) * r2).toFixed(1)}"/>`;
      }
      ticksEl.innerHTML = ticksSvg;

      const rosterItems = [
        { mask: 7, label: '全队', pet: null },
        { mask: 1, label: '小白', pet: 0 },
        { mask: 2, label: '66', pet: 1 },
        { mask: 4, label: '饭团', pet: 2 }
      ];
      rosterHost.innerHTML = rosterItems.map(item =>
        `<button type="button" data-f-mask="${item.mask}" aria-pressed="${item.mask === state.rosterMask}">` +
        (item.pet != null ? `<canvas class="roster-avatar" data-pet-avatar="${item.pet}" width="44" height="44" aria-hidden="true"></canvas>` : icon('users', 15)) +
        `<span>${item.label}</span></button>`
      ).join('');
      rosterHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-f-mask]');
        if (!btn) return;
        state.rosterMask = Number(btn.dataset.fMask);
        if (state.rosterMask !== 7) state.editPet = activePetIds()[0];
        syncUI();
      });

      glassesBtn.addEventListener('click', () => {
        state.autoGlasses = !state.autoGlasses;
        // Preload gold round glasses (#14) for active pets
        if (state.autoGlasses) [0, 1, 2].forEach(id => E.loadLayer(id, 14));
        syncUI();
      });

      lessBtn.addEventListener('click', () => adjustMinutes(-5));
      moreBtn.addEventListener('click', () => adjustMinutes(5));
      presetsHost.addEventListener('click', e => {
        const btn = e.target.closest('[data-min]');
        if (!btn || state.focus.active) return;
        setMinutes(Number(btn.dataset.min));
      });
      dialBtn.addEventListener('click', toggleFocus);
      stopBtn.addEventListener('click', stopFocus);
      // Preload glasses layer #14 so auto-glasses appears instantly
      [0, 1, 2].forEach(id => E.loadLayer(id, 14));
      syncUI();
    }

    function setMinutes(min) {
      const m = Math.max(5, Math.min(90, min));
      state.focus.minutes = m;
      state.focus.totalSec = m * 60;
      state.focus.remainingSec = m * 60;
      syncUI();
    }

    function adjustMinutes(delta) {
      if (state.focus.active) return;
      setMinutes(state.focus.minutes + delta);
    }

    function toggleFocus() {
      const f = state.focus;
      if (!f.active) {
        f.active = true;
        f.paused = false;
        f.remainingSec = f.totalSec;
        f.endAt = performance.now() + f.remainingSec * 1000;
        startInterval();
        showToast(state.autoGlasses ? '专注开始，伙伴已自动戴上金丝圆框镜' : '专注开始，伙伴会安静陪着你');
      } else if (!f.paused) {
        f.remainingSec = Math.max(0, (f.endAt - performance.now()) / 1000);
        f.paused = true;
        clearInterval(tickTimer);
        tickTimer = 0;
      } else {
        f.paused = false;
        f.endAt = performance.now() + f.remainingSec * 1000;
        startInterval();
      }
      syncUI();
    }

    function stopFocus() {
      const f = state.focus;
      const elapsed = f.active ? Math.max(0, f.totalSec - f.remainingSec) : 0;
      if (elapsed >= 60) f.completedSec += elapsed;
      f.active = false;
      f.paused = false;
      f.remainingSec = f.totalSec;
      clearInterval(tickTimer);
      tickTimer = 0;
      syncUI();
    }

    function startInterval() {
      clearInterval(tickTimer);
      tickTimer = setInterval(() => {
        const f = state.focus;
        if (!f.active || f.paused) return;
        f.remainingSec = Math.max(0, (f.endAt - performance.now()) / 1000);
        if (f.remainingSec <= 0) {
          f.active = false;
          f.paused = false;
          f.completedSec += f.totalSec;
          f.rounds++;
          f.remainingSec = f.totalSec;
          clearInterval(tickTimer);
          tickTimer = 0;
          celebratingUntil = performance.now() + 2600;
          playVoice(activePetIds()[0]);
          showToast('本轮专注完成，起来活动一下吧');
        }
        syncUI();
      }, 250);
    }

    function formatClock(sec) {
      const whole = Math.max(0, Math.ceil(sec));
      const m = Math.floor(whole / 60);
      const s = whole % 60;
      return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
    }

    function updateStats() {
      const f = state.focus;
      const liveElapsed = f.active ? Math.max(0, f.totalSec - f.remainingSec) : 0;
      const totalMin = Math.floor((f.completedSec + liveElapsed) / 60);
      const elMin = document.getElementById('stat-focus-min');
      const elRnd = document.getElementById('stat-focus-rounds');
      const elPlay = document.getElementById('stat-play-count');
      const elFash = document.getElementById('stat-fashion');
      if (elMin) elMin.textContent = `${totalMin} 分钟`;
      if (elRnd) elRnd.textContent = `${f.rounds} 轮`;
      if (elPlay) elPlay.textContent = `${state.playCount} 次`;
      if (elFash) elFash.textContent = String(state.fashionPoints);
    }

    function syncUI() {
      const f = state.focus;
      clockEl.textContent = formatClock(f.remainingSec);
      const pct = f.active ? Math.min(100, Math.max(0, ((f.totalSec - f.remainingSec) / f.totalSec) * 100)) : 0;
      progressEl.setAttribute('stroke-dasharray', `${pct.toFixed(2)} 100`);
      progressEl.style.opacity = pct > 0.05 ? '1' : '0';
      dialBtn.classList.toggle('is-running', f.active && !f.paused);
      subEl.textContent = f.active ? (f.paused ? '已暂停 · 点击继续' : (state.autoGlasses ? '专注中 · 戴镜陪伴' : '专注中 · 安静陪伴')) : '点击开始专注';
      stopBtn.hidden = !f.active;
      lessBtn.disabled = f.active;
      moreBtn.disabled = f.active;
      presetsHost.querySelectorAll('[data-min]').forEach(b => {
        b.disabled = f.active;
        b.setAttribute('aria-pressed', String(Number(b.dataset.min) === f.minutes));
      });
      glassesBtn.setAttribute('aria-checked', String(state.autoGlasses));
      rosterHost.querySelectorAll('[data-f-mask]').forEach(b => {
        b.setAttribute('aria-pressed', String(Number(b.dataset.fMask) === state.rosterMask));
      });
      renderPetPickers();
      updateStats();
      if (active) wakeFocus();
    }

    function wakeFocus() {
      clearTimeout(idleTimer);
      if (active && !rafId && !document.hidden) rafId = requestAnimationFrame(drawLoop);
    }

    function drawLoop(nowMs) {
      rafId = 0;
      if (!active || document.hidden) return;
      const box = sizeCanvas(canvas);
      const targetDusk = state.night ? 1 : 0;
      if (box) {
        const { ctx, w, h } = box;
        const t = nowMs * 0.001;
        if (focusDusk < 0 || reduced.matches) focusDusk = targetDusk;
        else focusDusk += (targetDusk - focusDusk) * 0.16;
        drawSkyBackground(ctx, w, h, focusDusk);
        const ids = activePetIds();
        const compact = w < 520;
        const unit = Math.min(compact ? 1.55 : 2.15, h / (compact ? 295 : 255), w / [0, 260, 360, 480][ids.length]);
        const footY = h * (compact ? 0.94 : 0.92);
        const xs = ids.length === 1 ? [w * 0.5] : ids.length === 2 ? [w * 0.30, w * 0.70] : [w * 0.22, w * 0.50, w * 0.78];
        const focusing = state.focus.active && !state.focus.paused;
        const celebrating = nowMs < celebratingUntil;
        ids.forEach((id, idx) => {
          const p = PETS[id];
          const sc = unit * p.ratio;
          let frame = 0;
          if (celebrating) frame = Math.floor(t * 6) % 2 ? 3 : 2;
          else if (focusing) frame = state.autoGlasses ? 47 : (id === 0 ? 49 : 11);
          else frame = !reduced.matches && ((t + id * 1.3) % 4.4) < 0.14 ? 1 : 0;
          const facing = id === 1 ? -1 : 1;
          const size = focusing ? 114 : 107;
          drawGrounding(ctx, xs[idx], footY - 2, sc, 0);
          drawDressed(ctx, id, frame, xs[idx], footY, size * sc, facing, desktopLook(id));
          if (celebrating) {
            drawStageHeart(ctx, xs[idx], footY - 96 * sc - Math.sin(t * 5 + idx) * 10, sc * 0.95, 0.95);
            drawStageStar(ctx, xs[idx] + 28 * sc, footY - 108 * sc, 6 * sc, 0.9);
          }
        });
      }
      const transitioning = Math.abs(focusDusk - targetDusk) > 0.005;
      const celebrating = nowMs < celebratingUntil;
      if (transitioning || celebrating) {
        rafId = requestAnimationFrame(drawLoop);
      } else if (!reduced.matches) {
        idleTimer = setTimeout(wakeFocus, 90);
      }
    }

    onArtChanged(() => { if (active) wakeFocus(); });
    mount();

    return {
      enter() {
        active = true;
        syncUI();
        wakeFocus();
      },
      leave() {
        active = false;
        clearTimeout(idleTimer);
        cancelAnimationFrame(rafId);
        rafId = 0;
      },
      resume() {
        if (active) wakeFocus();
      },
      updateStats
    };
  })();

  window.PawMeadow = PawMeadow;
  window.PawWardrobe = PawWardrobe;
  window.PawStickers = PawStickers;
  window.PawFocus = PawFocus;
})();
