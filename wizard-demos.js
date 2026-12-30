'use strict';
// Steps 5-7: High-craft, client-authentic desktop showcase animations
// Used wherever an OS-level desktop experience cannot be replicated identically in a browser.
(() => {
  const E = window.PawEngine;
  if (!E) return;
  const {
    icon, PETS, state, loadImg, loadBase, desktopLook, gaitFrame,
    drawDressed, drawGrounding, drawStageHeart, drawStageStar, onArtChanged
  } = E;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const isWindows = /^Win/i.test(navigator.userAgentData?.platform || navigator.platform);
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const lerp = (a, b, t) => a + (b - a) * t;
  const smoothstep = t => { t = clamp(t, 0, 1); return t * t * (3 - 2 * t); };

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

  function roundRect(ctx, x, y, w, h, r) {
    r = Math.min(r, w / 2, h / 2);
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }

  function drawDesktopBackdrop(ctx, w, h, night) {
    const g = ctx.createLinearGradient(0, 0, w, h);
    if (night) {
      g.addColorStop(0, '#132334');
      g.addColorStop(0.55, '#1d374c');
      g.addColorStop(1, '#274354');
    } else {
      g.addColorStop(0, '#dde8cf');
      g.addColorStop(0.55, '#eef1d9');
      g.addColorStop(1, '#f4e8ce');
    }
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, w, h);

    // Subtle organic meadow hill silhouette at bottom of desktop wallpaper
    ctx.fillStyle = night ? 'rgba(14, 30, 46, 0.45)' : 'rgba(128, 174, 118, 0.24)';
    ctx.beginPath();
    ctx.moveTo(0, h);
    ctx.lineTo(0, h * 0.78);
    ctx.quadraticCurveTo(w * 0.32, h * 0.66, w * 0.65, h * 0.76);
    ctx.quadraticCurveTo(w * 0.85, h * 0.82, w, h * 0.72);
    ctx.lineTo(w, h);
    ctx.closePath();
    ctx.fill();

    // Top macOS/Windows system bar
    const barH = 26;
    ctx.fillStyle = night ? 'rgba(11, 20, 30, 0.62)' : 'rgba(255, 252, 244, 0.66)';
    ctx.fillRect(0, 0, w, barH);
    ctx.fillStyle = night ? 'rgba(255,255,255,0.72)' : 'rgba(30,52,43,0.72)';
    ctx.font = '600 11px "PingFang SC", "Microsoft YaHei", sans-serif';
    ctx.textBaseline = 'middle';
    ctx.textAlign = 'left';
    ctx.fillText(isWindows ? 'Pawside 桌面' : '  Finder   文件   编辑   视图', 14, barH / 2);
    ctx.textAlign = 'right';
    ctx.fillText('🐾  14:28', w - 14, barH / 2);
    ctx.textAlign = 'left';
  }

  function drawWindowFrame(ctx, x, y, w, h, title, dark) {
    ctx.save();
    ctx.shadowColor = dark ? 'rgba(0,0,0,0.45)' : 'rgba(30,45,30,0.18)';
    ctx.shadowBlur = 24;
    ctx.shadowOffsetY = 10;
    roundRect(ctx, x, y, w, h, 14);
    ctx.fillStyle = dark ? '#18242e' : '#fffdf8';
    ctx.fill();
    ctx.restore();

    roundRect(ctx, x, y, w, h, 14);
    ctx.strokeStyle = dark ? 'rgba(255,255,255,0.14)' : 'rgba(33,54,45,0.14)';
    ctx.lineWidth = 1;
    ctx.stroke();

    // Titlebar
    ctx.save();
    roundRect(ctx, x, y, w, h, 14);
    ctx.clip();
    ctx.fillStyle = dark ? '#20303d' : '#f4eee0';
    ctx.fillRect(x, y, w, 30);
    // Traffic lights
    const colors = ['#f06c64', '#f2bd52', '#5cc46e'];
    colors.forEach((c, i) => {
      ctx.fillStyle = c;
      ctx.beginPath();
      ctx.arc(x + 16 + i * 15, y + 15, 4.6, 0, Math.PI * 2);
      ctx.fill();
    });
    ctx.fillStyle = dark ? 'rgba(246,240,220,0.78)' : 'rgba(30,52,43,0.72)';
    ctx.font = '600 11.5px "PingFang SC", "Microsoft YaHei", sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(title, x + w / 2 + 12, y + 15);
    ctx.restore();
  }

  function clipWindowBody(ctx, x, y, w, h, fn) {
    ctx.save();
    roundRect(ctx, x + 1, y + 30, w - 2, Math.max(0, h - 31), 12);
    ctx.clip();
    fn();
    ctx.restore();
  }

  function drawPointerArrow(ctx, x, y) {
    ctx.save();
    ctx.translate(x, y);
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(0, 18);
    ctx.lineTo(5, 13.5);
    ctx.lineTo(8.5, 21);
    ctx.lineTo(11.5, 19.6);
    ctx.lineTo(8, 12.2);
    ctx.lineTo(14, 12.2);
    ctx.closePath();
    ctx.fillStyle = '#1b262c';
    ctx.strokeStyle = '#ffffff';
    ctx.lineWidth = 2;
    ctx.stroke();
    ctx.fill();
    ctx.restore();
  }

  /* ========================================================================
     STEP 5: DESKTOP OVERLAY, OPTION+P TOYS & SHIFT HANDOFF ANIMATION
     ======================================================================== */
  const DesktopPlayDemo = (() => {
    const canvas = document.getElementById('demo-desktop-canvas');
    const badgeEl = document.getElementById('desktop-scene-badge');
    const progressEl = document.getElementById('desktop-progress-bar');
    const toggleBtn = document.getElementById('desktop-play-toggle');
    const chapterBtns = [...document.querySelectorAll('[data-desktop-scene]')];

    const SCENES = [
      { title: '场景 1 / 3 · 敲键盘拍爪与 120Hz 伴随', dur: 7.5 },
      { title: '场景 2 / 3 · Option+P / Alt+P 桌面玩耍盘', dur: 9.0 },
      { title: '场景 3 / 3 · 三宠轮流换班剧情', dur: 7.5 }
    ];

    let active = false;
    let paused = false;
    let rafId = 0;
    let sceneIdx = 0;
    let elapsed = 0;
    let lastMs = 0;

    function syncUI() {
      badgeEl.textContent = SCENES[sceneIdx].title;
      toggleBtn.innerHTML = icon(paused ? 'play' : 'pause', 16);
      toggleBtn.setAttribute('aria-label', paused ? '继续播放动画' : '暂停动画');
      toggleBtn.title = paused ? '继续播放动画' : '暂停动画';
      chapterBtns.forEach((b, i) => b.setAttribute('aria-pressed', String(i === sceneIdx)));
    }

    chapterBtns.forEach(btn => {
      btn.addEventListener('click', () => {
        sceneIdx = Number(btn.dataset.desktopScene);
        elapsed = 0;
        syncUI();
      });
    });
    toggleBtn.addEventListener('click', () => {
      paused = !paused;
      syncUI();
    });

    function drawCodeScene(ctx, w, h, u) {
      const dark = state.night;
      const compact = w < 560;
      const winW = compact ? w - 24 : Math.min(w * 0.56, 520);
      const winH = compact ? Math.min(168, h * 0.52) : Math.min(h * 0.62, 280);
      const wx = compact ? 12 : Math.max(40, w * 0.14);
      const wy = compact ? 74 : Math.max(82, (h - winH) * 0.54);
      drawWindowFrame(ctx, wx, wy, winW, winH, 'notes.md · 编辑器', dark);

      const lines = compact ? [
        'const pets = ["小白", "66", "饭团"];',
        'function greet(pet) {',
        '  return `${pet} 陪你敲代码`;',
        '}',
        '// 120Hz 伴随 · 敲键盘拍爪'
      ] : [
        'const roster = ["小白", "66", "饭团"];',
        'function greetDesk(pet) {',
        '  return `${pet} 在窗口旁陪你敲代码`;',
        '}',
        '// 120Hz 丝滑伴随，敲键盘时跟着拍爪',
        'pawside.follow({ fps: 120, corner: "bottomRight" });'
      ];
      const totalChars = lines.reduce((a, s) => a + s.length, 0);
      const typingPhase = u < 0.68 ? u / 0.68 : 1;
      let budget = Math.floor(typingPhase * totalChars);

      clipWindowBody(ctx, wx, wy, winW, winH, () => {
        const lineH = compact ? 22 : 26;
        ctx.font = `500 ${compact ? 11 : 12.5}px ui-monospace, SFMono-Regular, Menlo, monospace`;
        ctx.textBaseline = 'top';
        lines.forEach((ln, i) => {
          const take = clamp(budget, 0, ln.length);
          budget -= ln.length;
          const shown = ln.slice(0, take);
          const ly = wy + 42 + i * lineH;
          ctx.fillStyle = dark ? '#6e8c9e' : '#9aa695';
          ctx.fillText(String(i + 1).padStart(2, ' '), wx + 14, ly);
          ctx.fillStyle = ln.startsWith('//') ? (dark ? '#7fa88e' : '#588261') : (dark ? '#f0e8d2' : '#263b31');
          ctx.fillText(shown, wx + (compact ? 36 : 44), ly);
          if (take > 0 && take < ln.length && Math.floor(u * 18) % 2 === 0) {
            const cw = ctx.measureText(shown).width;
            ctx.fillStyle = '#e67735';
            ctx.fillRect(wx + (compact ? 37 : 45) + cw, ly - 1, 2, 14);
          }
        });
      });

      const unit = compact ? Math.min(0.95, h / 320) : Math.min(1.42, h / 275);
      const typingNow = u < 0.68;
      const baiX = compact ? w * 0.66 : wx + winW - 24 * unit;
      const baiY = compact ? h * 0.92 : wy + winH + 14 * unit;
      const baiFrame = typingNow ? (Math.floor(u * 26) % 2 ? 8 : 9) : (u > 0.85 ? 1 : 0);
      drawGrounding(ctx, baiX, baiY - 2, unit * 1.15, 0);
      drawDressed(ctx, 0, baiFrame, baiX, baiY, 108 * unit * 1.15, 1, desktopLook(0));

      const followU = smoothstep((u - 0.18) / 0.56);
      const curX = compact ? lerp(w * 0.84, w * 0.34, followU) : lerp(w * 0.86, w * 0.74, Math.sin(u * Math.PI));
      const curY = compact ? lerp(h * 0.44, h * 0.72, followU) : lerp(h * 0.34, h * 0.64, followU);
      const liuX = compact ? lerp(w * 0.16, w * 0.28, followU) : lerp(w * 0.88, Math.min(w - 72, wx + winW + 106 * unit), followU);
      const liuY = compact ? h * 0.92 : lerp(h * 0.84, wy + winH + 18 * unit, followU);
      const moving = u > 0.18 && u < 0.72;
      const liuFrame = moving ? gaitFrame(u * 6, false) : (u > 0.82 ? 3 : 0);
      drawGrounding(ctx, liuX, liuY - 2, unit * 0.92, 0);
      drawDressed(ctx, 1, liuFrame, liuX, liuY, (moving ? 116 : 104) * unit * 0.92, compact ? 1 : -1, desktopLook(1));

      if (typingNow) {
        const pillW = 114;
        const pillX = clamp(baiX - pillW / 2, 12, w - pillW - 12);
        const pillY = Math.max(wy + 34, baiY - 122 * unit);
        roundRect(ctx, pillX, pillY, pillW, 25, 12.5);
        ctx.fillStyle = dark ? 'rgba(22,40,54,0.9)' : 'rgba(255,253,244,0.94)';
        ctx.fill();
        ctx.strokeStyle = dark ? 'rgba(255,255,255,0.16)' : 'rgba(33,54,45,0.12)';
        ctx.stroke();
        ctx.fillStyle = dark ? '#ffd899' : '#245743';
        ctx.font = '700 11px "PingFang SC", sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('⌨ 跟着节奏拍爪', pillX + pillW / 2, pillY + 12.5);
        ctx.textAlign = 'left';
      }

      drawPointerArrow(ctx, curX, curY);
    }

    function drawToysScene(ctx, w, h, u) {
      const dark = state.night;
      const compact = w < 560;
      const unit = compact ? Math.min(0.95, h / 320) : Math.min(1.42, h / 275);
      const floorY = h * 0.87;

      drawWindowFrame(ctx, compact ? 14 : w * 0.12, compact ? 74 : 82, compact ? w - 28 : w * 0.56, compact ? h * 0.44 : h * 0.52, '桌面任意应用上方悬浮', dark);

      if (u < 0.24) {
        const pop = smoothstep(u / 0.12) * (1 - smoothstep((u - 0.18) / 0.06));
        const cx = w * 0.52, cy = h * 0.48;
        ctx.save();
        ctx.translate(cx, cy);
        ctx.scale(0.8 + 0.2 * pop, 0.8 + 0.2 * pop);
        ctx.globalAlpha = pop;
        ctx.fillStyle = dark ? 'rgba(18,36,52,0.9)' : 'rgba(255,253,244,0.94)';
        ctx.strokeStyle = dark ? 'rgba(255,255,255,0.22)' : 'rgba(33,54,45,0.16)';
        ctx.lineWidth = 1.5;
        ctx.beginPath(); ctx.arc(0, 0, compact ? 52 : 62, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        const items = [['🎾', -26, -8], ['🫧', 26, -8], ['🪶', 0, 28]];
        ctx.font = `${compact ? 17 : 20}px "Apple Color Emoji", "Segoe UI Emoji", sans-serif`;
        ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        items.forEach(([em, ix, iy]) => ctx.fillText(em, ix, iy));
        ctx.fillStyle = dark ? '#ffe2a4' : '#245743';
        ctx.font = '700 10.5px "PingFang SC", sans-serif';
        ctx.fillText(isWindows ? 'Alt + P' : 'Option + P', 0, compact ? -33 : -40);
        ctx.restore();
      }

      if (u >= 0.12 && u < 0.64) {
        const p = (u - 0.12) / 0.52;
        const ballX = lerp(w * 0.18, w * 0.82, smoothstep(Math.min(1, p * 1.15)));
        const bounce = p < 0.55
          ? Math.abs(Math.sin(p / 0.55 * Math.PI)) * (h * 0.36)
          : Math.abs(Math.sin((p - 0.55) / 0.45 * Math.PI * 2)) * (h * 0.14) * (1 - (p - 0.55) / 0.45);
        const ballY = floorY - 16 - bounce;

        ctx.save();
        ctx.translate(ballX, ballY);
        ctx.rotate(p * 12);
        ctx.fillStyle = '#d7ea55';
        ctx.beginPath(); ctx.arc(0, 0, compact ? 11 : 14, 0, Math.PI * 2); ctx.fill();
        ctx.strokeStyle = '#fffbe6'; ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(-9, 0, 10, -0.9, 0.9); ctx.stroke();
        ctx.beginPath(); ctx.arc(9, 0, 10, Math.PI - 0.9, Math.PI + 0.9); ctx.stroke();
        ctx.restore();

        const petX = lerp(w * 0.20, ballX - 24, smoothstep(Math.min(1, p * 1.08)));
        const catching = p > 0.78;
        const lift = catching ? Math.sin(((p - 0.78) / 0.22) * Math.PI) * 28 : Math.pow(Math.sin(p * 18), 2) * 8;
        const frame = catching ? 35 : gaitFrame(p * 9, true);
        drawGrounding(ctx, petX, floorY, unit * 1.15, lift);
        drawDressed(ctx, 0, frame, petX, floorY - lift, 118 * unit * 1.15, 1, desktopLook(0));
        if (p > 0.84) {
          drawStageStar(ctx, ballX, ballY - 14, 8 * unit, 1);
          drawStageHeart(ctx, petX + 20, floorY - 108 * unit, unit * 0.9, 1);
        }
      } else if (u >= 0.64) {
        const p = (u - 0.64) / 0.36;
        for (let i = 0; i < 6; i++) {
          const bx = w * (0.18 + i * 0.13) + Math.sin(p * 5 + i) * 14;
          const by = floorY - 30 - ((p * 240 + i * 42) % (h * 0.56));
          const r = (compact ? 9 : 12) + (i % 3) * 4;
          ctx.save();
          ctx.beginPath(); ctx.arc(bx, by, r, 0, Math.PI * 2);
          ctx.fillStyle = 'rgba(155, 228, 244, 0.26)';
          ctx.fill();
          ctx.strokeStyle = 'rgba(255, 255, 255, 0.85)';
          ctx.lineWidth = 1.5;
          ctx.stroke();
          ctx.fillStyle = '#fff';
          ctx.beginPath(); ctx.arc(bx - r * 0.35, by - r * 0.35, r * 0.2, 0, Math.PI * 2); ctx.fill();
          ctx.restore();
        }
        const fx = w * 0.72 + Math.sin(p * 9) * 24;
        const fy = h * 0.48 + Math.cos(p * 6) * 12;
        ctx.save();
        ctx.strokeStyle = '#c58038'; ctx.lineWidth = 2.5;
        ctx.beginPath(); ctx.moveTo(fx - 18, fy - 24); ctx.quadraticCurveTo(fx, fy, fx + 12, fy + 16); ctx.stroke();
        ctx.fillStyle = '#ffb85c';
        ctx.beginPath(); ctx.ellipse(fx + 8, fy + 8, 15, 6.5, 0.7, 0, Math.PI * 2); ctx.fill();
        ctx.restore();

        const liuX = w * 0.32, fanX = w * 0.70;
        const hop = Math.max(0, Math.sin(p * Math.PI * 3)) * 18;
        drawGrounding(ctx, liuX, floorY, unit * 0.95, 0);
        drawDressed(ctx, 1, Math.floor(p * 8) % 2 ? 33 : 35, liuX, floorY, 108 * unit * 0.95, 1, desktopLook(1));
        drawGrounding(ctx, fanX, floorY, unit * 0.95, hop);
        drawDressed(ctx, 2, hop > 8 ? 35 : 25, fanX, floorY - hop, 108 * unit * 0.95, -1, desktopLook(2));
      } else {
        drawGrounding(ctx, w * 0.22, floorY, unit * 1.15, 0);
        drawDressed(ctx, 0, 33, w * 0.22, floorY, 108 * unit * 1.15, 1, desktopLook(0));
      }
    }

    function drawShiftScene(ctx, w, h, u) {
      const dark = state.night;
      const compact = w < 560;
      const unit = compact ? Math.min(0.95, h / 320) : Math.min(1.42, h / 275);
      const floorY = h * 0.87;
      const wy = compact ? 74 : 82;

      drawWindowFrame(ctx, compact ? 14 : w * 0.12, wy, compact ? w - 28 : w * 0.76, compact ? h * 0.44 : h * 0.50, '工作区 · 定时自动换班', dark);

      const spotX = w * 0.64;
      const baiX = u < 0.58 ? spotX : lerp(spotX, w + 90, smoothstep((u - 0.58) / 0.32));
      const liuX = u < 0.36 ? lerp(-70, spotX - 92 * unit, smoothstep(u / 0.36)) : lerp(spotX - 92 * unit, spotX, smoothstep((u - 0.56) / 0.22));

      let baiFrame = 11;
      if (u >= 0.36 && u < 0.46) baiFrame = 10;
      else if (u >= 0.46 && u < 0.58) baiFrame = 20;
      else if (u >= 0.58) baiFrame = gaitFrame((u - 0.58) * 10, false);

      let liuFrame = 0;
      if (u < 0.36) liuFrame = gaitFrame(u * 12, true);
      else if (u < 0.54) liuFrame = Math.floor(u * 14) % 2 ? 3 : 2;
      else if (u < 0.78) liuFrame = gaitFrame((u - 0.54) * 8, false);
      else liuFrame = Math.floor(u * 8) % 2 ? 3 : 0;

      if (baiX < w + 70) {
        drawGrounding(ctx, baiX, floorY, unit * 1.15, 0);
        drawDressed(ctx, 0, baiFrame, baiX, floorY, 112 * unit * 1.15, 1, desktopLook(0));
        if (u < 0.36) {
          ctx.fillStyle = dark ? '#ffe2a4' : '#3a5c4c';
          ctx.font = '800 18px "Avenir Next", sans-serif';
          ctx.fillText('z', baiX + 22, floorY - 76 * unit - (u * 30) % 18);
          ctx.font = '800 13px "Avenir Next", sans-serif';
          ctx.fillText('Z', baiX + 36, floorY - 92 * unit - (u * 30) % 18);
        }
      }

      drawGrounding(ctx, liuX, floorY, unit * 0.96, 0);
      drawDressed(ctx, 1, liuFrame, liuX, floorY, (u < 0.36 ? 118 : 108) * unit * 0.96, 1, desktopLook(1));

      if (u >= 0.36 && u <= 0.58) {
        drawStageHeart(ctx, (baiX + liuX) / 2, floorY - 102 * unit, unit, 1);
      }
      const pillText = u < 0.36 ? '小白有点犯困，66 跑来接班…' : u < 0.60 ? '拍爪交接中！' : '✓ 换班完成 · 66 已上岗值班';
      const pw = Math.min(w - 40, 224), px = (w - pw) / 2, py = wy + 44;
      roundRect(ctx, px, py, pw, 30, 15);
      ctx.fillStyle = dark ? 'rgba(18,36,52,0.92)' : 'rgba(255,253,244,0.95)';
      ctx.fill();
      ctx.strokeStyle = dark ? 'rgba(255,255,255,0.16)' : 'rgba(33,54,45,0.12)';
      ctx.stroke();
      ctx.fillStyle = dark ? '#ffe2a4' : '#245743';
      ctx.font = '700 12px "PingFang SC", sans-serif';
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(pillText, w / 2, py + 15);
      ctx.textAlign = 'left';
    }

    function loop(nowMs) {
      rafId = 0;
      if (!active || document.hidden) return;
      const dt = lastMs ? Math.min(0.05, (nowMs - lastMs) / 1000) : 0.016;
      lastMs = nowMs;
      const dur = SCENES[sceneIdx].dur;
      if (!paused && !reduced.matches) {
        elapsed += dt;
        if (elapsed >= dur) {
          elapsed = 0;
          sceneIdx = (sceneIdx + 1) % SCENES.length;
          syncUI();
        }
      }
      const u = clamp(elapsed / dur, 0, 1);
      progressEl.style.width = `${(u * 100).toFixed(1)}%`;

      const box = sizeCanvas(canvas);
      if (box) {
        const { ctx, w, h } = box;
        drawDesktopBackdrop(ctx, w, h, state.night);
        if (sceneIdx === 0) drawCodeScene(ctx, w, h, u);
        else if (sceneIdx === 1) drawToysScene(ctx, w, h, u);
        else drawShiftScene(ctx, w, h, u);
      }
      rafId = requestAnimationFrame(loop);
    }

    onArtChanged(() => { if (active && !rafId) rafId = requestAnimationFrame(loop); });
    syncUI();
    return {
      enter() {
        active = true;
        lastMs = 0;
        [0, 1, 2].forEach(id => { loadBase(id, 0); loadBase(id, 1); loadBase(id, 2); loadBase(id, 6); });
        syncUI();
        rafId = requestAnimationFrame(loop);
      },
      leave() {
        active = false;
        cancelAnimationFrame(rafId);
        rafId = 0;
      },
      resume() {
        if (active && !rafId) { lastMs = 0; rafId = requestAnimationFrame(loop); }
      }
    };
  })();

  /* ========================================================================
     STEP 6: FULL SYSTEM PAW CURSORS ANIMATION (Real 128x128 client cursors)
     ======================================================================== */
  const CursorSetDemo = (() => {
    const canvas = document.getElementById('demo-cursor-canvas');
    const badgeEl = document.getElementById('cursor-state-badge');
    const progressEl = document.getElementById('cursor-progress-bar');
    const toggleBtn = document.getElementById('cursor-play-toggle');
    const petPicker = document.getElementById('cursor-pet-picker');
    const stripHost = document.getElementById('cursor-specimen-strip');

    const ROLES = [
      { id: 'arrow', label: '默认指向', hx: 4 / 128, hy: 4 / 128 },
      { id: 'pointingHand', label: '点击链接', hx: 40 / 128, hy: 8 / 128 },
      { id: 'iBeam', label: '输入文本', hx: 52 / 128, hy: 64 / 128 },
      { id: 'busy', label: '动态加载', hx: 64 / 128, hy: 64 / 128, animated: true },
      { id: 'resizeEW', label: '缩放窗口', hx: 64 / 128, hy: 64 / 128 },
      { id: 'notAllowed', label: '禁用状态', hx: 64 / 128, hy: 64 / 128 },
      { id: 'crosshair', label: '精确框选', hx: 64 / 128, hy: 64 / 128 },
      { id: 'help', label: '帮助提示', hx: 10 / 128, hy: 10 / 128 }
    ];

    const CUR_IMG = Object.create(null);
    let petKey = 'bai';
    let active = false;
    let paused = false;
    let rafId = 0;
    let elapsed = 0;
    let lastMs = 0;
    const TOTAL_DUR = 14.0;

    function preloadPetCursors(key) {
      ROLES.forEach(r => {
        if (r.animated) {
          for (let i = 0; i < 8; i++) {
            const k = `${key}-busy-${i}`;
            if (!CUR_IMG[k]) loadImg(`cur:${k}`, `./assets/cursors/${k}.png`).then(im => { CUR_IMG[k] = im; });
          }
        } else {
          const k = `${key}-${r.id}`;
          if (!CUR_IMG[k]) loadImg(`cur:${k}`, `./assets/cursors/${k}.png`).then(im => { CUR_IMG[k] = im; });
        }
      });
    }

    function renderSpecimenStrip(activeRoleId) {
      if (!stripHost.children.length || stripHost.dataset.pet !== petKey) {
        stripHost.dataset.pet = petKey;
        stripHost.innerHTML = ROLES.map((r, idx) =>
          `<button type="button" class="cursor-chip" data-cur-idx="${idx}">` +
          `<img src="./assets/cursors/${petKey}-${r.animated ? 'busy-0' : r.id}.png" width="34" height="34" alt="${r.label}">` +
          `<span>${r.label}</span></button>`
        ).join('');
      }
      stripHost.querySelectorAll('.cursor-chip').forEach((el, i) => {
        el.classList.toggle('active', ROLES[i].id === activeRoleId);
      });
    }

    stripHost.addEventListener('click', e => {
      const btn = e.target.closest('[data-cur-idx]');
      if (!btn) return;
      const idx = Number(btn.dataset.curIdx);
      elapsed = (idx / ROLES.length) * TOTAL_DUR + 0.15;
    });

    petPicker.addEventListener('click', e => {
      const btn = e.target.closest('[data-cpet]');
      if (!btn) return;
      petKey = btn.dataset.cpet;
      petPicker.querySelectorAll('[data-cpet]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.cpet === petKey)));
      preloadPetCursors(petKey);
      renderSpecimenStrip('arrow');
    });

    toggleBtn.addEventListener('click', () => {
      paused = !paused;
      toggleBtn.innerHTML = icon(paused ? 'play' : 'pause', 16);
      toggleBtn.setAttribute('aria-label', paused ? '继续播放动画' : '暂停动画');
      toggleBtn.title = paused ? '继续播放动画' : '暂停动画';
    });
    toggleBtn.innerHTML = icon('pause', 16);
    toggleBtn.title = '暂停动画';

    function loop(nowMs) {
      rafId = 0;
      if (!active || document.hidden) return;
      const dt = lastMs ? Math.min(0.05, (nowMs - lastMs) / 1000) : 0.016;
      lastMs = nowMs;
      if (!paused && !reduced.matches) elapsed = (elapsed + dt) % TOTAL_DUR;

      const u = elapsed / TOTAL_DUR;
      progressEl.style.width = `${(u * 100).toFixed(1)}%`;

      const box = sizeCanvas(canvas);
      if (box) {
        const { ctx, w, h } = box;
        const dark = state.night;
        drawDesktopBackdrop(ctx, w, h, dark);

        const stageIdx = Math.min(ROLES.length - 1, Math.floor(u * ROLES.length));
        const localU = (u * ROLES.length) - stageIdx;
        const role = ROLES[stageIdx];

        // Dynamic window width stretches during resizeEW stage!
        const compact = w < 480;
        const resizeDelta = role.id === 'resizeEW' ? Math.sin(localU * Math.PI * 2) * (compact ? 14 : 32) : 0;
        const winW = Math.min(w * (compact ? 0.90 : 0.72), 540) + resizeDelta;
        const winH = Math.min(h * (compact ? 0.66 : 0.64), 285);
        const wx = (w - winW) / 2;
        const wy = compact ? Math.max(76, h - winH - 14) : Math.max(78, (h - winH) * 0.56);
        drawWindowFrame(ctx, wx, wy, winW, winH, compact ? '系统窗口 · 爪爪光标' : '系统窗口 · 爪爪光标自动切换演示', dark);

        // Targets inside window (proportional for both desktop and 375px mobile)
        const pad = compact ? 12 : 24;
        const innerW = winW - pad * 2;
        const btnW = Math.min(120, Math.round(innerW * 0.36));
        const gap = compact ? 10 : 18;
        const btnBox = { x: wx + pad, y: wy + 44, w: btnW, h: 34 };
        const inpBox = { x: btnBox.x + btnW + gap, y: wy + 44, w: Math.max(80, innerW - btnW - gap), h: 34 };
        const halfW = Math.floor((innerW - gap) / 2);
        const loadBox = { x: wx + pad, y: wy + 90, w: halfW, h: 52 };
        const lockBox = { x: wx + pad + halfW + gap, y: wy + 90, w: innerW - halfW - gap, h: 52 };
        const cropBox = { x: wx + pad, y: wy + 154, w: Math.max(100, innerW - 44), h: Math.max(44, winH - 166) };
        const helpPt = { x: wx + winW - pad - 14, y: wy + winH - 26 };

        // Draw primary button
        roundRect(ctx, btnBox.x, btnBox.y, btnBox.w, btnBox.h, 18);
        ctx.fillStyle = role.id === 'pointingHand' ? '#df6c2e' : (dark ? '#2b5748' : '#245743');
        ctx.fill();
        ctx.fillStyle = '#fffef6';
        ctx.font = '700 12.5px "PingFang SC", sans-serif';
        ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        ctx.fillText('点我试试', btnBox.x + btnBox.w / 2, btnBox.y + btnBox.h / 2);

        // Draw text field
        roundRect(ctx, inpBox.x, inpBox.y, inpBox.w, inpBox.h, 10);
        ctx.fillStyle = dark ? '#111c24' : '#f4eee0';
        ctx.fill();
        ctx.strokeStyle = role.id === 'iBeam' ? '#e67735' : (dark ? 'rgba(255,255,255,0.12)' : 'rgba(33,54,45,0.14)');
        ctx.stroke();
        if (role.id === 'iBeam') {
          ctx.fillStyle = 'rgba(230, 119, 53, 0.25)';
          ctx.fillRect(inpBox.x + 12, inpBox.y + 8, Math.min(inpBox.w - 24, 96 * smoothstep(localU)), 20);
        }
        ctx.fillStyle = dark ? '#f0e8d2' : '#24362c';
        ctx.font = '500 12px "PingFang SC", sans-serif';
        ctx.textAlign = 'left';
        ctx.fillText('小白今天很开心', inpBox.x + 12, inpBox.y + inpBox.h / 2);

        // Loading card
        roundRect(ctx, loadBox.x, loadBox.y, loadBox.w, loadBox.h, 12);
        ctx.fillStyle = dark ? '#20313d' : '#f7f2e4';
        ctx.fill();
        ctx.fillStyle = dark ? '#d8e4e0' : '#3a4e42';
        ctx.font = '600 12px "PingFang SC", sans-serif';
        ctx.fillText(role.id === 'busy' ? '正在导出 GIF…' : '后台任务区', loadBox.x + 14, loadBox.y + 24);
        roundRect(ctx, loadBox.x + 14, loadBox.y + 40, loadBox.w - 28, 6, 3);
        ctx.fillStyle = dark ? 'rgba(255,255,255,0.12)' : 'rgba(33,54,45,0.1)';
        ctx.fill();
        if (role.id === 'busy') {
          roundRect(ctx, loadBox.x + 14, loadBox.y + 40, (loadBox.w - 28) * localU, 6, 3);
          ctx.fillStyle = '#e67735';
          ctx.fill();
        }

        // Disabled card
        roundRect(ctx, lockBox.x, lockBox.y, lockBox.w, lockBox.h, 12);
        ctx.fillStyle = role.id === 'notAllowed'
          ? (dark ? 'rgba(232, 92, 74, 0.14)' : 'rgba(216, 68, 52, 0.08)')
          : (dark ? 'rgba(255,255,255,0.04)' : 'rgba(33,54,45,0.05)');
        ctx.fill();
        if (role.id === 'notAllowed') {
          ctx.strokeStyle = 'rgba(220, 76, 60, 0.45)';
          ctx.stroke();
        }
        ctx.fillStyle = role.id === 'notAllowed'
          ? (dark ? '#ff9d92' : '#b83d30')
          : (dark ? 'rgba(255,255,255,0.38)' : 'rgba(33,54,45,0.42)');
        ctx.fillText('🔒 只读锁定项', lockBox.x + 14, lockBox.y + 30);

        // Resize edge indicator when resizeEW is active
        if (role.id === 'resizeEW') {
          ctx.save();
          ctx.strokeStyle = '#e67735';
          ctx.lineWidth = 3;
          ctx.beginPath();
          ctx.moveTo(wx + winW, wy + 44);
          ctx.lineTo(wx + winW, wy + winH - 20);
          ctx.stroke();
          ctx.restore();
        }

        // Crosshair canvas box
        roundRect(ctx, cropBox.x, cropBox.y, cropBox.w, cropBox.h, 12);
        ctx.fillStyle = dark ? '#13202a' : '#eef2e2';
        ctx.fill();
        ctx.setLineDash([5, 5]);
        ctx.strokeStyle = role.id === 'crosshair' ? '#e67735' : (dark ? 'rgba(255,255,255,0.16)' : 'rgba(33,54,45,0.18)');
        ctx.stroke();
        ctx.setLineDash([]);
        ctx.fillStyle = dark ? '#9bb4bd' : '#586d5c';
        ctx.fillText('截图 / 框选画布', cropBox.x + 14, cropBox.y + 22);
        if (role.id === 'crosshair') {
          const rw = 82 * smoothstep(localU);
          const rh = Math.max(18, (cropBox.h - 42) * smoothstep(localU));
          ctx.fillStyle = 'rgba(230, 119, 53, 0.12)';
          ctx.fillRect(cropBox.x + 34, cropBox.y + 30, rw, rh);
          ctx.strokeStyle = '#e67735';
          ctx.lineWidth = 1.5;
          ctx.strokeRect(cropBox.x + 34, cropBox.y + 30, rw, rh);
        }

        // Help circle + tooltip bubble when help is active
        ctx.beginPath();
        ctx.arc(helpPt.x, helpPt.y, 15, 0, Math.PI * 2);
        ctx.fillStyle = role.id === 'help' ? '#e67735' : (dark ? '#263a49' : '#ebe4d2');
        ctx.fill();
        ctx.fillStyle = role.id === 'help' ? '#fffef6' : (dark ? '#ffe2a4' : '#245743');
        ctx.font = '800 13px "Avenir Next", sans-serif';
        ctx.textAlign = 'center';
        ctx.fillText('?', helpPt.x, helpPt.y + 1);
        if (role.id === 'help' && localU > 0.22) {
          const tipW = 104, tipX = helpPt.x - tipW + 14, tipY = helpPt.y - 44;
          roundRect(ctx, tipX, tipY, tipW, 24, 12);
          ctx.fillStyle = dark ? '#203647' : '#1e342b';
          ctx.fill();
          ctx.fillStyle = '#fffaf0';
          ctx.font = '600 10.5px "PingFang SC", sans-serif';
          ctx.fillText('查看爪爪帮助', tipX + tipW / 2, tipY + 12);
        }
        ctx.textAlign = 'left';

        // Compute smooth cursor coordinates across targets
        const waypoints = [
          [wx + 60, wy + 16],
          [btnBox.x + btnBox.w * 0.55, btnBox.y + btnBox.h * 0.55],
          [inpBox.x + 28 + 64 * smoothstep(localU), inpBox.y + inpBox.h * 0.5],
          [loadBox.x + loadBox.w * 0.6, loadBox.y + loadBox.h * 0.5],
          [wx + winW, wy + winH * 0.52],
          [lockBox.x + lockBox.w * 0.52, lockBox.y + lockBox.h * 0.55],
          [cropBox.x + 40 + 70 * smoothstep(localU), cropBox.y + 36 + 26 * smoothstep(localU)],
          [helpPt.x, helpPt.y]
        ];
        const prevPt = waypoints[(stageIdx + waypoints.length - 1) % waypoints.length];
        const currPt = waypoints[stageIdx];
        const moveT = smoothstep(Math.min(1, localU / 0.28));
        const cx = lerp(prevPt[0], currPt[0], moveT);
        const cy = lerp(prevPt[1], currPt[1], moveT);

        // Click ripple during pointingHand
        if (role.id === 'pointingHand' && localU > 0.35 && localU < 0.78) {
          const rp = (localU - 0.35) / 0.43;
          ctx.save();
          ctx.beginPath();
          ctx.arc(cx, cy, 8 + rp * 22, 0, Math.PI * 2);
          ctx.strokeStyle = `rgba(255, 255, 255, ${(1 - rp) * 0.85})`;
          ctx.lineWidth = 2.5;
          ctx.stroke();
          ctx.restore();
        }

        // Draw REAL extracted paw cursor sprite!
        const imgKey = role.animated ? `${petKey}-busy-${Math.floor(nowMs / 95) % 8}` : `${petKey}-${role.id}`;
        const curIm = CUR_IMG[imgKey];
        const drawSz = 56;
        if (curIm) {
          const pressScale = (role.id === 'pointingHand' && localU > 0.35 && localU < 0.55) ? 0.88 : 1;
          ctx.save();
          ctx.translate(cx, cy);
          ctx.scale(pressScale, pressScale);
          ctx.shadowColor = 'rgba(0,0,0,0.28)';
          ctx.shadowBlur = 8;
          ctx.shadowOffsetY = 3;
          ctx.drawImage(curIm, -role.hx * drawSz, -role.hy * drawSz, drawSz, drawSz);
          ctx.restore();
        }

        badgeEl.textContent = `${PETS.find(p => p.key === petKey).name}光标 · ${role.label} (${role.id})`;
        renderSpecimenStrip(role.id);
        if (!reduced.matches && role.id === 'busy') {
          const busyChipImg = stripHost.querySelector('[data-cur-idx="3"] img');
          const busyFrame = Math.floor(nowMs / 100) % 8;
          const nextSrc = `./assets/cursors/${petKey}-busy-${busyFrame}.png`;
          if (busyChipImg && busyChipImg.getAttribute('src') !== nextSrc) busyChipImg.setAttribute('src', nextSrc);
        }
      }

      rafId = requestAnimationFrame(loop);
    }

    onArtChanged(() => { if (active && !rafId) rafId = requestAnimationFrame(loop); });

    return {
      enter() {
        active = true;
        lastMs = 0;
        preloadPetCursors('bai');
        preloadPetCursors('liu');
        preloadPetCursors('fan');
        renderSpecimenStrip('arrow');
        rafId = requestAnimationFrame(loop);
      },
      leave() {
        active = false;
        cancelAnimationFrame(rafId);
        rafId = 0;
      },
      resume() {
        if (active && !rafId) { lastMs = 0; rafId = requestAnimationFrame(loop); }
      }
    };
  })();

  /* ========================================================================
     STEP 7: AI BRIDGE & IME BUDDY ANIMATION (Zero fake forms!)
     ======================================================================== */
  const AIBridgeDemo = (() => {
    const canvas = document.getElementById('demo-ai-canvas');
    const badgeEl = document.getElementById('ai-scene-badge');
    const progressEl = document.getElementById('ai-progress-bar');
    const toggleBtn = document.getElementById('ai-play-toggle');
    const chapterBtns = [...document.querySelectorAll('[data-ai-scene]')];

    const SCENES = [
      { title: '场景 1 / 2 · Codex / Claude Code 活跃会话直投', dur: 9.0 },
      { title: '场景 2 / 2 · 输入法搭子切换中英文反应', dur: 7.5 }
    ];

    let active = false;
    let paused = false;
    let rafId = 0;
    let sceneIdx = 0;
    let elapsed = 0;
    let lastMs = 0;

    function syncUI() {
      badgeEl.textContent = SCENES[sceneIdx].title;
      toggleBtn.innerHTML = icon(paused ? 'play' : 'pause', 16);
      toggleBtn.setAttribute('aria-label', paused ? '继续播放动画' : '暂停动画');
      toggleBtn.title = paused ? '继续播放动画' : '暂停动画';
      chapterBtns.forEach((b, i) => b.setAttribute('aria-pressed', String(i === sceneIdx)));
    }
    chapterBtns.forEach(btn => {
      btn.addEventListener('click', () => {
        sceneIdx = Number(btn.dataset.aiScene);
        elapsed = 0;
        syncUI();
      });
    });
    toggleBtn.addEventListener('click', () => { paused = !paused; syncUI(); });

    function drawCodexScene(ctx, w, h, u) {
      const dark = state.night;
      const compact = w < 580;
      const unit = compact ? 0.92 : Math.min(1.4, h / 275);

      const winW = compact ? w - 24 : Math.min(w * 0.48, 430);
      const winH = compact ? 114 : Math.min(h * 0.60, 268);
      const wx = compact ? 12 : Math.max(44, w * 0.10);
      const wy = compact ? 74 : Math.max(82, (h - winH) * 0.56);
      drawWindowFrame(ctx, wx, wy, winW, winH, 'Terminal · codex / claude', true);

      const logs = compact ? [
        '$ codex "优化跟手并跑校验"',
        '▸ 更新桌面钩子配置…',
        '▸ 等待确认：是否跑真机测试？',
        '✓ 收到桌宠直投：继续执行',
        '✓ 28 项检查全部通过！'
      ] : [
        '$ codex "优化桌面跟手并跑完整校验"',
        '▸ 分析 4 个文件并更新钩子配置…',
        '▸ 检测到待确认：是否立即运行真机测试？',
        '✓ 收到来自桌宠气泡的直投回复：继续执行',
        '✓ 全部 28 项检查通过！'
      ];
      const count = u < 0.34 ? 2 : u < 0.66 ? 3 : u < 0.80 ? 4 : 5;
      const visibleLogs = compact ? logs.slice(Math.max(0, count - 3), count) : logs.slice(0, count);
      clipWindowBody(ctx, wx, wy, winW, winH, () => {
        ctx.font = `500 ${compact ? 11 : 12}px ui-monospace, SFMono-Regular, Menlo, monospace`;
        ctx.textBaseline = 'top';
        const lineH = compact ? 22 : 28;
        visibleLogs.forEach((ln, i) => {
          ctx.fillStyle = ln.startsWith('✓') ? '#7ee2a8' : ln.startsWith('$') ? '#ffd899' : '#cfe0e6';
          ctx.fillText(ln, wx + 14, wy + 40 + i * lineH);
        });
      });

      const petX = compact ? w - 58 : Math.min(w - 92 * unit, wx + winW + 135 * unit);
      const petY = compact ? h * 0.94 : h * 0.86;
      let frame = 0;
      if (u < 0.34 || (u >= 0.64 && u < 0.80)) frame = Math.floor(u * 26) % 2 ? 8 : 9;
      else if (u >= 0.34 && u < 0.64) frame = 2;
      else frame = Math.floor(u * 10) % 2 ? 3 : 2;

      drawGrounding(ctx, petX, petY - 2, unit * 1.12, 0);
      drawDressed(ctx, 0, frame, petX, petY, 112 * unit * 1.12, -1, desktopLook(0));

      const bw = compact ? Math.max(180, w - 128) : Math.min(276, w - wx - winW - 36);
      const bx = compact ? 12 : clamp(petX - bw * 0.62, wx + winW + 18, w - bw - 18);
      const bh = u >= 0.34 && u < 0.64 ? (compact ? 104 : 114) : (compact ? 82 : 88);
      const by = compact ? Math.max(wy + winH + 10, h - bh - 16) : Math.max(82, petY - 124 * unit - bh);

      ctx.save();
      ctx.shadowColor = 'rgba(15, 28, 24, 0.25)';
      ctx.shadowBlur = 20;
      ctx.shadowOffsetY = 8;
      roundRect(ctx, bx, by, bw, bh, 16);
      ctx.fillStyle = dark ? 'rgba(20, 42, 58, 0.95)' : 'rgba(255, 253, 244, 0.97)';
      ctx.fill();
      ctx.restore();
      roundRect(ctx, bx, by, bw, bh, 16);
      ctx.strokeStyle = dark ? 'rgba(255,255,255,0.2)' : 'rgba(33,54,45,0.14)';
      ctx.stroke();

      ctx.save();
      roundRect(ctx, bx, by, bw, bh, 16);
      ctx.clip();
      ctx.fillStyle = u >= 0.80 ? '#32a86b' : '#e67735';
      ctx.beginPath(); ctx.arc(bx + 16, by + 19, 4.2, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = dark ? '#fff6de' : '#1e342b';
      ctx.font = `700 ${compact ? 11.5 : 12.5}px "PingFang SC", sans-serif`;
      ctx.textBaseline = 'middle';
      ctx.fillText('Codex 搭子', bx + 26, by + 19);
      ctx.fillStyle = dark ? '#a9c1c7' : '#637563';
      ctx.font = `600 ${compact ? 10 : 10.5}px "PingFang SC", sans-serif`;
      ctx.textAlign = 'right';
      ctx.fillText(u >= 0.80 ? '已完成' : '会话直投', bx + bw - 14, by + 19);
      ctx.textAlign = 'left';

      ctx.fillStyle = dark ? '#f3ecd8' : '#25392f';
      ctx.font = `600 ${compact ? 11.5 : 12.5}px "PingFang SC", sans-serif`;
      const msg = u < 0.34 ? (compact ? '正在更新桌面钩子…' : '正在检查并更新桌面钩子…')
        : u < 0.64 ? (compact ? '是否运行全部真机校验？' : '是否继续运行全部真机校验？')
        : u < 0.80 ? (compact ? '收到指令，正在跑校验…' : '收到补充要求，正在跑校验…')
        : '✓ 28 项检查全部通过！';
      ctx.fillText(msg, bx + 14, by + (compact ? 43 : 48));

      if (u < 0.34 || (u >= 0.64 && u < 0.80)) {
        const pct = u < 0.34 ? 0.25 + (u / 0.34) * 0.38 : 0.68 + ((u - 0.64) / 0.16) * 0.32;
        roundRect(ctx, bx + 14, by + (compact ? 61 : 66), bw - 28, 6, 3);
        ctx.fillStyle = dark ? 'rgba(255,255,255,0.14)' : 'rgba(33,54,45,0.1)';
        ctx.fill();
        roundRect(ctx, bx + 14, by + (compact ? 61 : 66), (bw - 28) * pct, 6, 3);
        ctx.fillStyle = '#e67735';
        ctx.fill();
      } else if (u >= 0.34 && u < 0.64) {
        const btn1 = { x: bx + 14, y: by + (compact ? 62 : 68), w: compact ? 76 : 86, h: compact ? 28 : 30 };
        const btn2 = { x: btn1.x + btn1.w + 8, y: btn1.y, w: compact ? 64 : 74, h: btn1.h };
        const clicked = u > 0.54;
        roundRect(ctx, btn1.x, btn1.y, btn1.w, btn1.h, 15);
        ctx.fillStyle = clicked ? '#df6c2e' : (dark ? '#ffe2a4' : '#245743');
        ctx.fill();
        ctx.fillStyle = dark && !clicked ? '#1a2d38' : '#fffef4';
        ctx.font = '700 11px "PingFang SC", sans-serif';
        ctx.textAlign = 'center';
        ctx.fillText('继续执行', btn1.x + btn1.w / 2, btn1.y + btn1.h / 2);

        roundRect(ctx, btn2.x, btn2.y, btn2.w, btn2.h, 15);
        ctx.strokeStyle = dark ? 'rgba(255,255,255,0.28)' : 'rgba(33,54,45,0.22)';
        ctx.stroke();
        ctx.fillStyle = dark ? '#e8e2ce' : '#3a4e42';
        ctx.fillText('稍后再说', btn2.x + btn2.w / 2, btn2.y + btn2.h / 2);
        ctx.textAlign = 'left';
      }
      ctx.restore();

      if (u >= 0.34 && u < 0.64) {
        const btn1X = bx + 14 + (compact ? 42 : 48);
        const btn1Y = by + (compact ? 78 : 86);
        const pMove = smoothstep((u - 0.42) / 0.14);
        drawPointerArrow(ctx, lerp(bx + bw - 14, btn1X, pMove), lerp(by + bh + 18, btn1Y, pMove));
      } else if (u >= 0.80) {
        drawStageHeart(ctx, petX - 24, petY - 106 * unit, unit * 0.9, 1);
        drawStageStar(ctx, petX + 24, petY - 112 * unit, 6 * unit, 1);
      }
    }

    function drawImeScene(ctx, w, h, u) {
      const dark = state.night;
      const compact = w < 580;
      const unit = compact ? 0.92 : Math.min(1.4, h / 275);
      const isCN = (Math.floor(u * 4) % 2) === 0;
      const winW = compact ? w - 24 : Math.min(w * 0.54, 460);
      const winH = compact ? 118 : Math.min(h * 0.58, 255);
      const wx = compact ? 12 : Math.max(44, w * 0.10);
      const wy = compact ? 74 : Math.max(82, (h - winH) * 0.54);
      drawWindowFrame(ctx, wx, wy, winW, winH, compact ? '输入法搭子本地联动' : '文档编辑器 · 输入法搭子本地联动', dark);

      clipWindowBody(ctx, wx, wy, winW, winH, () => {
        roundRect(ctx, wx + winW - 90, wy + 40, 76, 26, 13);
        ctx.fillStyle = isCN ? '#e67735' : '#2c6c8a';
        ctx.fill();
        ctx.fillStyle = '#fffef6';
        ctx.font = '700 11.5px "PingFang SC", sans-serif';
        ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        ctx.fillText(isCN ? '拼 · 中文' : 'ABC · EN', wx + winW - 52, wy + 53);
        ctx.textAlign = 'left';

        ctx.fillStyle = dark ? '#f4edda' : '#24362c';
        ctx.font = `600 ${compact ? 12.5 : 14}px "PingFang SC", "Microsoft YaHei", sans-serif`;
        ctx.fillText(
          isCN ? (compact ? '周报：今天和 66 完成了设计' : '周报：小白和 66 今天陪我完成了全部设计')
               : 'git commit -m "feat: guided wizard"',
          wx + 16, wy + (compact ? 74 : 102)
        );
        if (!compact) {
          ctx.fillStyle = dark ? '#98b4bc' : '#657865';
          ctx.font = '500 12px "PingFang SC", sans-serif';
          ctx.fillText(
            isCN ? '切到中文输入法 → 66 挥爪打招呼，并浮出「中」标识'
                 : '切到英文输入法 → 66 歪头切换状态，浮出「EN」标识',
            wx + 16, wy + 138
          );
        }

        const badges = ['Codex 搭子', '输入法搭子', '应用搭档'];
        const bW = compact ? 74 : 86;
        const bGap = compact ? 6 : 8;
        badges.forEach((b, i) => {
          const bx = wx + 16 + i * (bW + bGap);
          const by = wy + winH - (compact ? 32 : 42);
          roundRect(ctx, bx, by, bW, 24, 12);
          ctx.fillStyle = i === 1
            ? (dark ? 'rgba(255,188,102,0.2)' : 'rgba(217,100,38,0.12)')
            : (dark ? 'rgba(255,255,255,0.08)' : 'rgba(33,54,45,0.07)');
          ctx.fill();
          ctx.fillStyle = i === 1 ? (dark ? '#ffd899' : '#b84d17') : (dark ? '#d8e5e2' : '#3a4f43');
          ctx.font = `600 ${compact ? 10 : 11}px "PingFang SC", sans-serif`;
          ctx.textAlign = 'center';
          ctx.fillText(b, bx + bW / 2, by + 12);
        });
        ctx.textAlign = 'left';
      });

      const petX = compact ? w * 0.68 : Math.min(w - 86 * unit, wx + winW + 124 * unit);
      const petY = compact ? h * 0.94 : h * 0.86;
      const frame = isCN ? (Math.floor(u * 16) % 2 ? 3 : 2) : 12;
      drawGrounding(ctx, petX, petY - 2, unit * 1.05, 0);
      drawDressed(ctx, 1, frame, petX, petY, 114 * unit * 1.05, isCN ? -1 : 1, desktopLook(1));

      const tagW = compact ? 132 : 84;
      const tagX = compact ? 24 : petX - tagW / 2;
      const tagY = compact ? h * 0.72 : petY - 122 * unit;
      roundRect(ctx, tagX, tagY, tagW, 30, 15);
      ctx.fillStyle = isCN ? '#e67735' : '#2c6c8a';
      ctx.fill();
      ctx.fillStyle = '#fffef6';
      ctx.font = '800 12px "PingFang SC", sans-serif';
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(isCN ? (compact ? '切中文 · 66 挥爪' : '中 · 挥爪') : (compact ? '切英文 · 66 歪头' : 'EN · 歪头'), tagX + tagW / 2, tagY + 15);
      ctx.textAlign = 'left';
    }

    function loop(nowMs) {
      rafId = 0;
      if (!active || document.hidden) return;
      const dt = lastMs ? Math.min(0.05, (nowMs - lastMs) / 1000) : 0.016;
      lastMs = nowMs;
      const dur = SCENES[sceneIdx].dur;
      if (!paused && !reduced.matches) {
        elapsed += dt;
        if (elapsed >= dur) {
          elapsed = 0;
          sceneIdx = (sceneIdx + 1) % SCENES.length;
          syncUI();
        }
      }
      const u = clamp(elapsed / dur, 0, 1);
      progressEl.style.width = `${(u * 100).toFixed(1)}%`;

      const box = sizeCanvas(canvas);
      if (box) {
        const { ctx, w, h } = box;
        drawDesktopBackdrop(ctx, w, h, state.night);
        if (sceneIdx === 0) drawCodexScene(ctx, w, h, u);
        else drawImeScene(ctx, w, h, u);
      }
      rafId = requestAnimationFrame(loop);
    }

    onArtChanged(() => { if (active && !rafId) rafId = requestAnimationFrame(loop); });
    syncUI();
    return {
      enter() {
        active = true;
        lastMs = 0;
        [0, 1].forEach(id => { loadBase(id, 0); loadBase(id, 1); });
        syncUI();
        rafId = requestAnimationFrame(loop);
      },
      leave() {
        active = false;
        cancelAnimationFrame(rafId);
        rafId = 0;
      },
      resume() {
        if (active && !rafId) { lastMs = 0; rafId = requestAnimationFrame(loop); }
      }
    };
  })();

  window.PawDemos = { DesktopPlayDemo, CursorSetDemo, AIBridgeDemo };
})();
