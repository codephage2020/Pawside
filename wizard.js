'use strict';
// Full-screen 8-step Wizard shell controller + Step 8 closing meadow & OS detection
(() => {
  const E = window.PawEngine;
  if (!E) return;
  const { icon, PETS, state, desktopLook, drawDressed, drawGrounding, drawSkyBackground, drawStageHeart, drawStageStar, playVoice, onArtChanged, notifyArtChanged } = E;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const darkQuery = matchMedia('(prefers-color-scheme: dark)');

  const STEPS = [
    { slug: 'meadow',   label: '草地',     hint: '点头像切换示例宠物', mod: () => window.PawMeadow },
    { slug: 'wardrobe', label: '伙伴衣橱', hint: '换好衣服后可以带着这身去做表情包', mod: () => window.PawWardrobe },
    { slug: 'stickers', label: '动态表情包', hint: 'GIF 会动，JPG 适合做静态贴纸', mod: () => window.PawStickers },
    { slug: 'focus',    label: '专注陪伴', hint: '切换步骤后计时继续', mod: () => window.PawFocus },
    { slug: 'desktop',  label: '桌面玩法', hint: 'Mac 按 Option + P，Windows 按 Alt + P 打开玩耍盘', mod: () => window.PawDemos?.DesktopPlayDemo },
    { slug: 'cursors',  label: '爪爪光标', hint: '点下方图标查看不同指针', mod: () => window.PawDemos?.CursorSetDemo },
    { slug: 'ai',       label: 'AI 互联',  hint: '在桌面端开启本机连接后可接入助手', mod: () => window.PawDemos?.AIBridgeDemo },
    { slug: 'download', label: '下载预览版', hint: '用自己的照片制作桌宠，请点右上角「制作我的桌宠」', mod: () => ClosingMeadow }
  ];

  const views = STEPS.map((_, i) => document.getElementById(`step-${i}`));
  const pills = [...document.querySelectorAll('.step-pill')];
  const counterEl = document.getElementById('wiz-counter');
  const hintEl = document.getElementById('wiz-footer-hint');
  const prevBtn = document.getElementById('btn-prev');
  const nextBtn = document.getElementById('btn-next');
  const soundBtn = document.getElementById('btn-sound');
  const themeBtn = document.getElementById('btn-theme');
  const visited = new Set([0]);
  let current = -1;
  let manualTheme = false;

  /* ---- Step 8 Closing Meadow (all 3 pets waving in their dressed outfits!) ---- */
  const ClosingMeadow = (() => {
    const canvas = document.getElementById('closing-canvas');
    const summaryEl = document.getElementById('closing-summary');
    let active = false;
    let rafId = 0;
    let cheerUntil = 0;

    canvas.addEventListener('click', () => {
      cheerUntil = performance.now() + 1800;
      playVoice(Math.floor(Math.random() * 3));
      if (active && !rafId) rafId = requestAnimationFrame(loop);
    });

    function loop(nowMs) {
      rafId = 0;
      if (!active || document.hidden) return;
      const dpr = window.devicePixelRatio || 1;
      const w = canvas.clientWidth, h = canvas.clientHeight;
      if (w && h) {
        const cw = Math.round(w * dpr), ch = Math.round(h * dpr);
        if (canvas.width !== cw || canvas.height !== ch) { canvas.width = cw; canvas.height = ch; }
        const ctx = canvas.getContext('2d');
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.imageSmoothingQuality = 'high';
        drawSkyBackground(ctx, w, h, state.night ? 1 : 0);
        const t = nowMs * 0.001;
        const cheering = nowMs < cheerUntil;
        const unit = Math.min(2.1, h / 165, w / 390);
        const footY = h * 0.86;
        const xs = [w * 0.25, w * 0.515, w * 0.76];
        [0, 1, 2].forEach((id, i) => {
          const p = PETS[id];
          const sc = unit * p.ratio;
          const wave = cheering || (!reduced.matches && ((t + i * 0.6) % 2.8) < 0.75);
          const frame = wave ? (Math.floor(t * (cheering ? 10 : 7)) % 2 ? 3 : 2) : 0;
          const hop = cheering && !reduced.matches ? Math.abs(Math.sin(t * 7 + i)) * 9 : 0;
          drawGrounding(ctx, xs[i], footY - 2, sc, hop);
          drawDressed(ctx, id, frame, xs[i], footY - hop, 108 * sc, id === 1 ? -1 : 1, desktopLook(id));
          if (cheering) {
            const pU = 1 - (cheerUntil - nowMs) / 1800;
            drawStageHeart(ctx, xs[i], footY - (92 + pU * 22) * sc, sc * 0.88, Math.sin(pU * Math.PI));
            drawStageStar(ctx, xs[i] + (i === 1 ? -24 : 24) * sc, footY - (102 + pU * 14) * sc, 5.5 * sc, Math.sin(pU * Math.PI));
          }
        });
      }
      if (!reduced.matches || nowMs < cheerUntil) rafId = requestAnimationFrame(loop);
    }

    onArtChanged(() => { if (active && !rafId) rafId = requestAnimationFrame(loop); });

    return {
      enter() {
        active = true;
        const dressedCount = state.looks.filter(l => l.some(Boolean)).length;
        const parts = [];
        if (dressedCount) parts.push(`已为 ${dressedCount} 只伙伴换装`);
        if (state.playCount) parts.push(`互动 ${state.playCount} 次`);
        if (state.fashionPoints) parts.push(`时尚值 ${state.fashionPoints}`);
        summaryEl.textContent = parts.length ? `${parts.join(' · ')}` : '内置示例 · 点一下打招呼';
        rafId = requestAnimationFrame(loop);
      },
      leave() {
        active = false;
        cancelAnimationFrame(rafId);
        rafId = 0;
      },
      resume() {
        if (active && !rafId) rafId = requestAnimationFrame(loop);
      }
    };
  })();

  /* ---- OS-aware download emphasis ---- */
  function setupPlatformUI() {
    const platform = navigator.userAgentData?.platform || navigator.platform;
    const windows = /^Win/i.test(platform);
    const mac = /^Mac/i.test(platform) && navigator.maxTouchPoints < 2;
    if (!windows && !mac) return;
    const cards = document.getElementById('download-cards');
    const card = cards.querySelector(windows ? '[data-platform="windows"]' : '[data-platform="mac"]');
    card.classList.add('recommended');
    card.querySelector('.dl-rec').hidden = false;
    if (windows) {
      cards.prepend(card);
      document.getElementById('faq-mac').open = false;
      const faq = document.getElementById('faq-win');
      faq.open = true;
      faq.parentElement.prepend(faq);
    }
  }

  /* ---- Global Theme & Sound ---- */
  function applyTheme(night) {
    state.night = night;
    document.documentElement.toggleAttribute('data-night', night);
    themeBtn.innerHTML = icon(night ? 'sun' : 'moon', 18);
    themeBtn.title = night ? '切换至白昼' : '切换至星夜';
    themeBtn.setAttribute('aria-label', themeBtn.title);
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.content = night ? '#12232c' : '#f7efdb';
    window.PawMeadow?.refresh();
    window.PawWardrobe?.syncTheme?.(night);
    notifyArtChanged();
  }
  function toggleTheme() {
    manualTheme = true;
    applyTheme(!state.night);
  }
  applyTheme(darkQuery.matches);
  darkQuery.addEventListener('change', () => { if (!manualTheme) applyTheme(darkQuery.matches); });
  themeBtn.addEventListener('click', toggleTheme);

  function syncSound() {
    soundBtn.innerHTML = icon(state.audible ? 'speaker' : 'muted', 18);
    soundBtn.setAttribute('aria-pressed', String(state.audible));
    soundBtn.title = state.audible ? '关闭伙伴叫声' : '打开伙伴叫声';
    soundBtn.setAttribute('aria-label', soundBtn.title);
  }
  soundBtn.addEventListener('click', () => {
    state.audible = !state.audible;
    syncSound();
    if (state.audible) playVoice(0);
  });
  syncSound();

  /* ---- Wizard Navigation ---- */
  function goTo(index, updateHash = true) {
    const target = Math.max(0, Math.min(STEPS.length - 1, index));
    if (target === current) return;
    if (current >= 0) {
      STEPS[current].mod()?.leave?.();
    }
    current = target;
    visited.add(current);
    views.forEach((v, i) => { v.hidden = i !== current; });

    pills.forEach((p, i) => {
      p.classList.toggle('visited', visited.has(i) && i !== current);
      if (i === current) p.setAttribute('aria-current', 'step');
      else p.removeAttribute('aria-current');
    });
    pills[current]?.scrollIntoView({ behavior: reduced.matches ? 'auto' : 'smooth', block: 'nearest', inline: 'center' });

    counterEl.textContent = `${String(current + 1).padStart(2, '0')} / ${String(STEPS.length).padStart(2, '0')}`;
    hintEl.textContent = STEPS[current].hint;
    prevBtn.disabled = current === 0;
    if (current === STEPS.length - 1) {
      nextBtn.textContent = '回到第 1 步';
    } else {
      nextBtn.textContent = `下一步：${STEPS[current + 1].label}`;
    }

    if (updateHash) {
      const slug = '#' + STEPS[current].slug;
      if (location.hash !== slug) history.replaceState(null, '', slug);
    }

    STEPS[current].mod()?.enter?.();
    if (window.innerWidth <= 980) window.scrollTo({ top: 0, behavior: 'auto' });
  }

  pills.forEach(p => p.addEventListener('click', () => goTo(Number(p.dataset.step))));
  document.querySelectorAll('[data-jump]').forEach(el => {
    el.addEventListener('click', e => {
      e.preventDefault();
      goTo(Number(el.dataset.jump));
    });
  });
  prevBtn.addEventListener('click', () => goTo(current - 1));
  nextBtn.addEventListener('click', () => {
    if (current === STEPS.length - 1) goTo(0);
    else goTo(current + 1);
  });

  document.addEventListener('keydown', e => {
    if (e.target.closest('input, textarea, select, [contenteditable]')) return;
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === 'ArrowRight' && current < STEPS.length - 1) goTo(current + 1);
    else if (e.key === 'ArrowLeft' && current > 0) goTo(current - 1);
  });

  window.addEventListener('hashchange', () => {
    const slug = location.hash.slice(1);
    const idx = STEPS.findIndex(s => s.slug === slug);
    if (idx >= 0 && idx !== current) goTo(idx, false);
  });

  document.addEventListener('visibilitychange', () => {
    if (!document.hidden && current >= 0) {
      STEPS[current].mod()?.resume?.();
    }
  });

  setupPlatformUI();
  const initSlug = location.hash.slice(1);
  const initIdx = STEPS.findIndex(s => s.slug === initSlug);
  goTo(initIdx >= 0 ? initIdx : 0, false);

  window.PawWizard = { goTo, toggleTheme };
})();
