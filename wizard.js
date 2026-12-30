'use strict';
// Full-screen 8-step Wizard shell controller + Step 8 closing meadow & OS detection
(() => {
  const E = window.PawEngine;
  if (!E) return;
  const { icon, PETS, state, desktopLook, drawDressed, drawGrounding, drawSkyBackground, drawStageHeart, drawStageStar, playVoice, onArtChanged, notifyArtChanged } = E;
  const isWindows = /^Win/i.test(navigator.userAgentData?.platform || navigator.platform);
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const darkQuery = matchMedia('(prefers-color-scheme: dark)');

  const STEPS = [
    { slug: 'meadow',   label: '草地',     hint: '客户端同款实机 · 点击草地放萤火虫或触发 6 种真实互动', mod: () => window.PawMeadow },
    { slug: 'wardrobe', label: '伙伴衣橱', hint: '客户端同款实机 · 24 件真实多帧服装图集，穿搭自动同步全局', mod: () => window.PawWardrobe },
    { slug: 'stickers', label: '动态表情包', hint: '客户端同款实机 · 实时合成 480×480 真动态 GIF / JPG 并下载', mod: () => window.PawStickers },
    { slug: 'focus',    label: '专注陪伴', hint: '客户端同款实机 · 开启专注自动戴上金丝圆框镜安静陪工', mod: () => window.PawFocus },
    { slug: 'desktop',  label: '桌面玩法', hint: '桌面实景动画 · 客户端跨应用悬浮伴随、玩耍盘与换班剧情', mod: () => window.PawDemos?.DesktopPlayDemo },
    { slug: 'cursors',  label: '爪爪光标', hint: '桌面实景动画 · 使用客户端真实打包的系统光标图像演示', mod: () => window.PawDemos?.CursorSetDemo },
    { slug: 'ai',       label: 'AI 互联',  hint: '桌面实景动画 · Codex / Claude Code 直投与输入法搭子', mod: () => window.PawDemos?.AIBridgeDemo },
    { slug: 'download', label: '带它们回家', hint: '体验完成 · 下载 Mac 或 Windows 预览版把三只伙伴接回家', mod: () => ClosingMeadow }
  ];

  const views = STEPS.map((_, i) => document.getElementById(`step-${i}`));
  const pills = [...document.querySelectorAll('.step-pill')];
  const counterEl = document.getElementById('wiz-counter');
  const hintEl = document.getElementById('wiz-footer-hint');
  const prevBtn = document.getElementById('btn-prev');
  const nextBtn = document.getElementById('btn-next');
  const soundBtn = document.getElementById('btn-sound');
  const themeBtn = document.getElementById('btn-theme');
  const headerDl = document.getElementById('header-dl');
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
        summaryEl.textContent = parts.length ? `${parts.join(' · ')}` : '三只伙伴已准备好去你的桌面';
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
    const dlIcon = headerDl.querySelector('.header-dl-icon');
    const dlText = headerDl.querySelector('.header-dl-text');
    if (isWindows) {
      dlIcon.innerHTML = '<svg viewBox="0 0 24 24" width="15" height="15"><path stroke="none" fill="currentColor" d="M2 3.9 10.3 2.8V11H2zm10-1.3L22 1.2V11H12zM2 12.7h8.3v8.4L2 20zm10 0h10v10l-10-1.4z"/></svg>';
      dlText.textContent = '下载 Windows 版';
      const cards = document.getElementById('download-cards');
      const winCard = cards.querySelector('[data-platform="windows"]');
      winCard.classList.add('recommended');
      winCard.querySelector('.dl-rec').hidden = false;
      cards.prepend(winCard);
      const faqMac = document.getElementById('faq-mac');
      const faqWin = document.getElementById('faq-win');
      faqMac.open = false;
      faqWin.open = true;
      faqWin.parentElement.prepend(faqWin);
    } else {
      dlIcon.innerHTML = '<svg viewBox="0 0 24 24" width="16" height="16"><path stroke="none" fill="currentColor" d="M17.22 12.62c-.03-2.83 2.31-4.21 2.42-4.27-1.32-1.94-3.38-2.21-4.11-2.23-1.75-.19-3.42 1.03-4.3 1.03-.89 0-2.26-1-3.72-.97-1.91.03-3.66 1.11-4.64 2.82-1.98 3.43-.51 8.51 1.42 11.3.95 1.37 2.08 2.9 3.55 2.85 1.42-.06 1.96-.92 3.68-.92 1.71 0 2.2.92 3.7.88 1.53-.02 2.5-1.38 3.44-2.75 1.09-1.59 1.54-3.14 1.56-3.22-.04-.01-2.97-1.14-3-4.52ZM14.44 4.29c.78-.95 1.31-2.24 1.16-3.54-1.12.05-2.49.75-3.3 1.69-.72.84-1.35 2.18-1.17 3.44 1.24.1 2.51-.63 3.31-1.59Z"/></svg>';
      dlText.textContent = '下载 Mac 版';
      const macCard = document.querySelector('[data-platform="mac"]');
      macCard.classList.add('recommended');
      macCard.querySelector('.dl-rec').hidden = false;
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
