'use strict';
// Live desktop-stage scenes for steps 4–10 of the Pawside guided landing page.
(() => {
  const E = window.PawEngine;
  if (!E) return;
  const {
    PETS, IMG, loadImg, loadBase, loadLayer, loadSky, gaitFrame,
    drawDressed, drawGrounding, drawSkyBackground,
    sampleActivityFrame, drawStageHeart, drawStageStar, drawStageActivityFX,
    onArtChanged
  } = E;

  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const darkQuery = matchMedia('(prefers-color-scheme: dark)');
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const lerp = (a, b, t) => a + (b - a) * t;
  const smoothstep = t => { t = clamp(t, 0, 1); return t * t * (3 - 2 * t); };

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

  function drawWindowFrame(ctx, x, y, w, h, title, dark) {
    ctx.save();
    ctx.shadowColor = dark ? 'rgba(0,0,0,0.42)' : 'rgba(28,46,34,0.16)';
    ctx.shadowBlur = 18;
    ctx.shadowOffsetY = 7;
    roundRect(ctx, x, y, w, h, 11);
    ctx.fillStyle = dark ? '#18242e' : '#fffdf7';
    ctx.fill();
    ctx.restore();

    roundRect(ctx, x, y, w, h, 11);
    ctx.strokeStyle = dark ? 'rgba(255,255,255,0.14)' : 'rgba(30,57,46,0.14)';
    ctx.lineWidth = 1;
    ctx.stroke();

    ctx.save();
    roundRect(ctx, x, y, w, h, 11);
    ctx.clip();
    ctx.fillStyle = dark ? '#20303d' : '#f3eee0';
    ctx.fillRect(x, y, w, 24);
    ['#f06c64', '#f2bd52', '#5cc46e'].forEach((c, i) => {
      ctx.fillStyle = c;
      ctx.beginPath();
      ctx.arc(x + 12 + i * 12, y + 12, 3.6, 0, Math.PI * 2);
      ctx.fill();
    });
    ctx.fillStyle = dark ? 'rgba(246,240,220,0.82)' : 'rgba(30,57,46,0.74)';
    ctx.font = '600 10.5px "PingFang SC", "Microsoft YaHei", sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(title, x + w / 2 + 12, y + 12);
    ctx.restore();
  }

  function drawPointerArrow(ctx, x, y) {
    ctx.save();
    ctx.translate(x, y);
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(0, 16);
    ctx.lineTo(4.5, 12);
    ctx.lineTo(7.5, 19);
    ctx.lineTo(10, 17.8);
    ctx.lineTo(7, 11);
    ctx.lineTo(12.5, 11);
    ctx.closePath();
    ctx.fillStyle = '#1e392e';
    ctx.strokeStyle = '#fffdf7';
    ctx.lineWidth = 1.8;
    ctx.stroke();
    ctx.fill();
    ctx.restore();
  }

  function drawSpeechBubble(ctx, x, y, text, dark) {
    ctx.save();
    ctx.font = '700 12.5px "PingFang SC", "Microsoft YaHei", sans-serif';
    const tw = ctx.measureText(text).width;
    const bw = Math.min(200, tw + 24);
    const bh = 30;
    const bx = x - bw / 2;
    const by = y - bh;
    ctx.shadowColor = 'rgba(20, 41, 33, 0.2)';
    ctx.shadowBlur = 10;
    ctx.shadowOffsetY = 3;
    roundRect(ctx, bx, by, bw, bh, 15);
    ctx.fillStyle = dark ? '#1f362c' : '#fffef6';
    ctx.fill();
    ctx.restore();

    roundRect(ctx, bx, by, bw, bh, 15);
    ctx.strokeStyle = dark ? 'rgba(187,223,172,0.3)' : 'rgba(32,86,64,0.16)';
    ctx.lineWidth = 1;
    ctx.stroke();

    ctx.fillStyle = dark ? '#faf4e1' : '#1e392e';
    ctx.font = '700 12.5px "PingFang SC", "Microsoft YaHei", sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(text, x, by + bh / 2);
    ctx.textAlign = 'left';
  }

  function createStage({ canvas, desktop, tipEl, badgeEl, getLook, onNotice, onCursorRole, onFocusUI, onAiState }) {
    let activeScene = null;
    let rafId = 0;
    let lastMs = 0;

    // Shared state across scenes
    const play = {
      x: 0.62, y: 0.80, facing: -1, stride: 0,
      firefly: null, ball: null, bubbles: null, act: 0, actStart: 0, actDur: 0
    };

    const focus = {
      minutes: 25, totalSec: 25 * 60, remainingSec: 25 * 60,
      running: false, paused: false, endAt: 0, celebrateUntil: 0,
      dialHit: null
    };

    const squad = {
      mask: 7,
      shift: null,
      cheers: [0, 0, 0]
    };

    const CURSOR_ROLES = [
      { id: 'arrow', label: '指向', hx: 4 / 128, hy: 4 / 128 },
      { id: 'pointingHand', label: '点链接', hx: 40 / 128, hy: 8 / 128 },
      { id: 'iBeam', label: '输文字', hx: 52 / 128, hy: 64 / 128 },
      { id: 'busy', label: '加载中', hx: 64 / 128, hy: 64 / 128, animated: true },
      { id: 'notAllowed', label: '禁用', hx: 64 / 128, hy: 64 / 128 },
      { id: 'help', label: '帮助', hx: 10 / 128, hy: 10 / 128 }
    ];
    const CUR_IMG = Object.create(null);
    const cursor = {
      pet: 'fan',
      hover: false,
      px: 0, py: 0,
      pressedUntil: 0,
      lockedRole: null,
      autoT: 0,
      lastReportedRole: 'arrow',
      zones: null
    };

    const ai = {
      mode: 'bubble', // 'bubble' | 'agent' | 'ime'
      bubbleStage: 'ask', // 'ask' | 'run' | 'done'
      bubbleT: 0,
      agent: 'codex', // 'codex' | 'claude' | 'pointer'
      agentT: 0,
      imeCN: true,
      imeT: 0,
      confirmHit: null
    };

    const embed = {
      act: 'highfive',
      start: 0,
      text: '做到了！',
      code: 'PawPet.act("击掌", "做到了！")',
      petHit: null
    };

    const finish = {
      cheerUntil: 0
    };

    function isDark() {
      return darkQuery.matches;
    }

    function sizeCanvas() {
      const dpr = Math.min(2, window.devicePixelRatio || 1);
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

    function preloadCursors(petKey) {
      CURSOR_ROLES.forEach(r => {
        if (r.animated) {
          for (let i = 0; i < 8; i++) {
            const k = `${petKey}-busy-${i}`;
            if (!CUR_IMG[k]) loadImg(`cur:${k}`, `./assets/cursors/${k}.png`).then(im => { CUR_IMG[k] = im; }).catch(() => {});
          }
        } else {
          const k = `${petKey}-${r.id}`;
          if (!CUR_IMG[k]) loadImg(`cur:${k}`, `./assets/cursors/${k}.png`).then(im => { CUR_IMG[k] = im; }).catch(() => {});
        }
      });
    }

    function preloadForScene(scene) {
      loadSky().catch(() => {});
      if (scene === 'play') {
        [0, 1, 2, 3, 6].forEach(g => loadBase(2, g));
      } else if (scene === 'focus') {
        loadBase(2, 0);
        loadBase(2, 3);
        loadLayer(2, 14);
      } else if (scene === 'squad') {
        [0, 1, 2].forEach(id => { loadBase(id, 0); loadBase(id, 1); loadBase(id, 2); loadBase(id, 6); });
        loadBase(0, 5);
      } else if (scene === 'cursor') {
        preloadCursors(cursor.pet);
      } else if (scene === 'ai') {
        [0, 1, 2].forEach(id => { loadBase(id, 0); loadBase(id, 1); loadBase(id, 6); });
        [7, 10, 14, 3, 12, 20].forEach(item => { loadLayer(2, item); loadLayer(1, item); });
      } else if (scene === 'embed') {
        [0, 1, 2, 3].forEach(g => loadBase(2, g));
      } else if (scene === 'finish') {
        [0, 1, 2].forEach(id => loadBase(id, 0));
      }
    }

    function setTip(text) {
      if (!tipEl) return;
      tipEl.textContent = text || '';
      tipEl.hidden = !text;
    }

    function updateBarBadge() {
      if (!badgeEl) return;
      if (focus.running) {
        const whole = Math.max(0, Math.ceil(focus.remainingSec));
        const m = String(Math.floor(whole / 60)).padStart(2, '0');
        const s = String(whole % 60).padStart(2, '0');
        badgeEl.textContent = `${focus.paused ? '已暂停' : '专注'} ${m}:${s}`;
        badgeEl.hidden = false;
      } else if (activeScene === 'cursor') {
        const r = CURSOR_ROLES.find(x => x.id === cursor.lastReportedRole);
        badgeEl.textContent = r ? `光标 · ${r.label}` : '';
        badgeEl.hidden = !r;
      } else {
        badgeEl.hidden = true;
      }
    }

    /* ---------- Scene 4: Play (Meadow + Option+P Toys) ---------- */
    function drawPlay(ctx, w, h, nowMs, dt) {
      const dark = isDark();
      const t = nowMs * 0.001;
      drawSkyBackground(ctx, w, h, dark ? 1 : 0);

      // Night ambient fireflies
      if (dark && !reduced.matches) {
        for (let k = 0; k < 5; k++) {
          const fx = w * (0.18 + ((k * 0.17 + Math.sin(t * 0.4 + k * 2) * 0.03) % 0.72));
          const fy = h * (0.35 + (k % 3) * 0.16) + Math.cos(t * 0.8 + k * 2.1) * 9;
          const glow = 0.35 + 0.65 * Math.pow(0.5 + 0.5 * Math.sin(t * 1.9 + k * 1.7), 2);
          const rg = ctx.createRadialGradient(fx, fy, 0.5, fx, fy, 8);
          rg.addColorStop(0, `rgba(255, 246, 178, ${(0.8 * glow).toFixed(2)})`);
          rg.addColorStop(1, 'rgba(255, 224, 102, 0)');
          ctx.fillStyle = rg;
          ctx.beginPath();
          ctx.arc(fx, fy, 8, 0, Math.PI * 2);
          ctx.fill();
        }
      }

      const unit = Math.min(1.75, h / 205, w / 340);
      const floorY = h * 0.79;
      const petPx = play.x * w;
      const petPy = play.y * h;
      const look = getLook();

      // Tennis ball mode
      if (play.ball) {
        const p = (t - play.ball.born) / 3.2;
        if (p >= 1) {
          play.ball = null;
        } else {
          // Brief Option+P indicator at start
          if (p < 0.22) {
            const a = smoothstep(p / 0.08) * (1 - smoothstep((p - 0.16) / 0.06));
            ctx.save();
            ctx.globalAlpha = a;
            roundRect(ctx, w * 0.5 - 52, 16, 104, 24, 12);
            ctx.fillStyle = dark ? 'rgba(20,41,33,0.9)' : 'rgba(255,253,245,0.95)';
            ctx.fill();
            ctx.fillStyle = dark ? '#ffad76' : '#205640';
            ctx.font = '700 11px "PingFang SC", sans-serif';
            ctx.textAlign = 'center';
            ctx.textBaseline = 'middle';
            ctx.fillText('Option + P · 网球', w * 0.5, 28);
            ctx.restore();
          }

          const ballX = lerp(w * 0.20, w * 0.82, smoothstep(Math.min(1, p * 1.12)));
          const bounce = p < 0.55
            ? Math.abs(Math.sin(p / 0.55 * Math.PI)) * (h * 0.42)
            : Math.abs(Math.sin((p - 0.55) / 0.45 * Math.PI * 2)) * (h * 0.14) * (1 - (p - 0.55) / 0.45);
          const ballY = floorY - 12 - bounce;

          ctx.save();
          ctx.translate(ballX, ballY);
          ctx.rotate(p * 14);
          ctx.fillStyle = '#d7ea55';
          ctx.beginPath();
          ctx.arc(0, 0, 10.5 * Math.max(0.8, unit * 0.75), 0, Math.PI * 2);
          ctx.fill();
          ctx.strokeStyle = '#fffbe6';
          ctx.lineWidth = 1.8;
          ctx.beginPath(); ctx.arc(-7, 0, 7.5, -0.9, 0.9); ctx.stroke();
          ctx.beginPath(); ctx.arc(7, 0, 7.5, Math.PI - 0.9, Math.PI + 0.9); ctx.stroke();
          ctx.restore();

          const px = lerp(w * 0.24, ballX - 20, smoothstep(Math.min(1, p * 1.06)));
          const catching = p > 0.74;
          const lift = catching ? Math.sin(((p - 0.74) / 0.26) * Math.PI) * 26 : Math.pow(Math.sin(p * 20), 2) * 7;
          const fr = catching ? 35 : gaitFrame(p * 9, true);
          play.x = px / w;
          play.y = floorY / h;
          play.facing = 1;
          drawGrounding(ctx, px, floorY, unit, lift);
          drawDressed(ctx, 2, fr, px, floorY - lift, 114 * unit, 1, look);
          if (p > 0.80) {
            drawStageStar(ctx, ballX, ballY - 14, 7 * unit, 1);
            drawStageHeart(ctx, px + 16, floorY - 96 * unit, unit * 0.85, 1);
          }
          return;
        }
      }

      // Bubbles mode
      if (play.bubbles) {
        const p = (t - play.bubbles.born) / 3.4;
        if (p >= 1) {
          play.bubbles = null;
        } else {
          for (let i = 0; i < 7; i++) {
            const bx = w * (0.24 + i * 0.10) + Math.sin(p * 6 + i * 1.3) * 14;
            const by = floorY - 24 - ((p * 220 + i * 38) % (h * 0.65));
            const r = 8 + (i % 3) * 4;
            ctx.save();
            ctx.beginPath();
            ctx.arc(bx, by, r, 0, Math.PI * 2);
            ctx.fillStyle = 'rgba(165, 232, 248, 0.28)';
            ctx.fill();
            ctx.strokeStyle = 'rgba(255, 255, 255, 0.85)';
            ctx.lineWidth = 1.4;
            ctx.stroke();
            ctx.fillStyle = '#fff';
            ctx.beginPath();
            ctx.arc(bx - r * 0.35, by - r * 0.35, r * 0.2, 0, Math.PI * 2);
            ctx.fill();
            ctx.restore();
          }
          const px = w * 0.56 + Math.sin(p * Math.PI * 2) * (w * 0.14);
          const hop = Math.max(0, Math.sin(p * Math.PI * 4)) * 22;
          const facing = Math.cos(p * Math.PI * 2) >= 0 ? 1 : -1;
          play.x = px / w;
          play.y = floorY / h;
          drawGrounding(ctx, px, floorY, unit, hop);
          drawDressed(ctx, 2, hop > 9 ? 35 : 25, px, floorY - hop, 110 * unit, facing, look);
          return;
        }
      }

      // Firefly chase / idle / activity
      if (play.firefly && (t - play.firefly.born > 5.0 || (play.firefly.caughtAt && t - play.firefly.caughtAt > 0.7))) {
        play.firefly = null;
      }
      if (play.firefly) {
        const f = play.firefly;
        const fx = f.x * w + Math.sin((t - f.born) * 4.2) * 8;
        const fy = f.y * h + Math.cos((t - f.born) * 3.1) * 6;
        if (f.caughtAt) {
          const u = Math.min(1, (t - f.caughtAt) / 0.7);
          for (let k = 0; k < 5; k++) {
            const ang = k * Math.PI * 0.4 + u;
            drawStageStar(ctx, fx + Math.cos(ang) * 24 * u, fy + Math.sin(ang) * 18 * u, 5.5 * (1 - u), 1 - u);
          }
        } else {
          const g = ctx.createRadialGradient(fx, fy, 1, fx, fy, 18);
          g.addColorStop(0, '#ffffff');
          g.addColorStop(0.35, 'rgba(255,239,133,0.92)');
          g.addColorStop(1, 'rgba(255,219,56,0)');
          ctx.fillStyle = g;
          ctx.beginPath();
          ctx.arc(fx, fy, 18, 0, Math.PI * 2);
          ctx.fill();
        }
      }

      let tx = w * 0.58, ty = floorY, chasing = false;
      if (play.firefly && !play.firefly.caughtAt) {
        tx = clamp(play.firefly.x * w, w * 0.22, w * 0.86);
        ty = clamp(play.firefly.y * h + 28 * unit, h * 0.55, h * 0.87);
        chasing = true;
      }
      const dx = tx - petPx, dy = ty - petPy;
      const dist = Math.hypot(dx, dy);
      if (dist > 2 && !play.act) {
        const sp = reduced.matches ? 1 : (chasing ? Math.min(1, dt * 6.5) : Math.min(1, dt * 3.5));
        play.x = (petPx + dx * sp) / w;
        play.y = (petPy + dy * sp) / h;
        if (Math.abs(dx) > 2) play.facing = dx > 0 ? 1 : -1;
        play.stride += dt * (chasing ? 13 : 8);
      }
      if (chasing && dist < 24 && !play.firefly.caughtAt) {
        play.firefly.caughtAt = t;
      }

      const cx = play.x * w, cy = play.y * h;
      const actU = play.act ? (t - play.actStart) / play.actDur : 0;
      if (actU >= 1) play.act = 0;

      let shot;
      if (play.act && actU > 0 && actU < 1) {
        shot = sampleActivityFrame(play.act, 2, actU, play.facing);
      } else if (play.firefly && play.firefly.caughtAt && t - play.firefly.caughtAt < 0.5) {
        const lu = (t - play.firefly.caughtAt) / 0.5;
        shot = { frame: 33, size: 112, facing: play.facing, x: 0, lift: 20 * Math.sin(lu * Math.PI) };
      } else if (dist > 7 && !play.act) {
        const running = dist > 48;
        shot = {
          frame: gaitFrame((play.stride / (Math.PI * 2)) % 1, running),
          size: running ? 124 : 118,
          facing: play.facing,
          x: 0,
          lift: Math.pow(Math.sin(play.stride), 2) * (running ? 8 : 2.5)
        };
      } else {
        const blink = !reduced.matches && (t % 4.6) < 0.14;
        const breath = reduced.matches ? 0 : 0.5 * (1 - Math.cos(t * 2.1));
        shot = { frame: blink ? 1 : 0, size: 108 + breath, facing: 1, x: 0, lift: 0 };
      }

      drawGrounding(ctx, cx + shot.x * unit, cy - 2, unit, shot.lift);
      drawDressed(ctx, 2, shot.frame, cx + shot.x * unit, cy - shot.lift * unit, shot.size * unit, shot.facing, look);
      if (play.act && actU > 0 && actU < 1) {
        drawStageActivityFX(ctx, 2, play.act, actU, cx, cy, unit);
      }
    }

    /* ---------- Scene 5: Focus Companion (Auto-glasses + Live Dial) ---------- */
    function drawFocus(ctx, w, h, nowMs) {
      const dark = isDark();
      const t = nowMs * 0.001;
      if (focus.running && !focus.paused) {
        focus.remainingSec = Math.max(0, (focus.endAt - nowMs) / 1000);
        if (focus.remainingSec <= 0) {
          focus.running = false;
          focus.paused = false;
          focus.remainingSec = focus.totalSec;
          focus.celebrateUntil = nowMs + 2800;
          onFocusUI?.();
          onNotice?.('本轮专注完成！饭团送你一颗爱心。');
        }
        updateBarBadge();
      }

      drawSkyBackground(ctx, w, h, dark ? 1 : 0);
      const unit = Math.min(1.85, h / 195, w / 340);
      const celebrating = nowMs < focus.celebrateUntil;
      const activeNow = focus.running && !focus.paused;

      // Focus dial card on upper-left/center
      const dialR = Math.min(h * 0.30, w * 0.18, 68);
      const dx = Math.max(dialR + 28, w * 0.30);
      const dy = h * 0.44;
      focus.dialHit = { x: dx, y: dy, r: dialR + 8 };

      ctx.save();
      ctx.shadowColor = dark ? 'rgba(0,0,0,0.35)' : 'rgba(26,50,36,0.18)';
      ctx.shadowBlur = 18;
      ctx.shadowOffsetY = 6;
      ctx.beginPath();
      ctx.arc(dx, dy, dialR, 0, Math.PI * 2);
      ctx.fillStyle = dark ? 'rgba(20, 41, 33, 0.90)' : 'rgba(255, 253, 245, 0.93)';
      ctx.fill();
      ctx.restore();

      // Track ring
      ctx.beginPath();
      ctx.arc(dx, dy, dialR - 8, 0, Math.PI * 2);
      ctx.strokeStyle = dark ? 'rgba(187,223,172,0.2)' : 'rgba(32,86,64,0.14)';
      ctx.lineWidth = 4.5;
      ctx.stroke();

      // Progress arc
      const pct = focus.running ? clamp((focus.totalSec - focus.remainingSec) / focus.totalSec, 0.03, 1) : (celebrating ? 1 : 0);
      if (pct > 0) {
        ctx.beginPath();
        ctx.arc(dx, dy, dialR - 8, -Math.PI / 2, -Math.PI / 2 + pct * Math.PI * 2);
        ctx.strokeStyle = dark ? '#ffad76' : '#cd541f';
        ctx.lineWidth = 5;
        ctx.lineCap = 'round';
        ctx.stroke();
      }

      const whole = Math.max(0, Math.ceil(focus.remainingSec));
      const clockText = `${String(Math.floor(whole / 60)).padStart(2, '0')}:${String(whole % 60).padStart(2, '0')}`;
      ctx.fillStyle = dark ? '#faf4e1' : '#1e392e';
      ctx.font = `800 ${Math.round(dialR * 0.42)}px "Avenir Next", "PingFang SC", sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(clockText, dx, dy - dialR * 0.09);

      ctx.fillStyle = dark ? '#bbdfac' : '#4d6256';
      ctx.font = `650 ${Math.max(9.5, Math.round(dialR * 0.17))}px "PingFang SC", sans-serif`;
      const subText = celebrating ? '专注完成！' : (activeNow ? '戴镜陪伴中' : (focus.paused ? '已暂停' : '点击开始'));
      ctx.fillText(subText, dx, dy + dialR * 0.30);
      ctx.textAlign = 'left';

      // Fantuan on right with auto gold round glasses (#14) when focusing!
      const petX = w * 0.72;
      const petY = h * 0.85;
      const look = getLook().slice();
      if (activeNow && !look[2]) look[2] = 14;

      let fr = 0;
      if (celebrating) fr = Math.floor(t * 7) % 2 ? 3 : 2;
      else if (activeNow) fr = 47;
      else fr = !reduced.matches && (t % 4.3) < 0.14 ? 1 : 0;

      const hop = celebrating && !reduced.matches ? Math.abs(Math.sin(t * 6)) * 10 : 0;
      drawGrounding(ctx, petX, petY - 2, unit, hop);
      drawDressed(ctx, 2, fr, petX, petY - hop, (activeNow ? 116 : 110) * unit, 1, look);

      if (activeNow) {
        drawSpeechBubble(ctx, petX, petY - 114 * unit, '戴上眼镜，一起专注', dark);
      } else if (celebrating) {
        drawStageHeart(ctx, petX, petY - (102 + Math.sin(t * 5) * 10) * unit, unit * 1.0, 0.96);
        drawStageStar(ctx, petX + 26 * unit, petY - 114 * unit, 6 * unit, 0.95);
        drawStageStar(ctx, petX - 26 * unit, petY - 104 * unit, 5 * unit, 0.85);
      }
    }

    /* ---------- Scene 6: Squad & Shift Handoff ---------- */
    function drawSquad(ctx, w, h, nowMs) {
      const dark = isDark();
      const t = nowMs * 0.001;
      drawSkyBackground(ctx, w, h, dark ? 1 : 0);

      const floorY = h * 0.79;
      const lookFan = getLook();

      // Animated shift handoff sequence
      if (squad.shift) {
        const u = (nowMs - squad.shift.start) / 5600;
        if (u >= 1) {
          squad.shift = null;
        } else {
          const unit = Math.min(1.48, h / 215, w / 390);
          const spotX = w * 0.66;
          const baiX = u < 0.56 ? spotX : lerp(spotX, w + 70, smoothstep((u - 0.56) / 0.34));
          const liuX = u < 0.36
            ? lerp(-50, spotX - 80 * unit, smoothstep(u / 0.36))
            : lerp(spotX - 80 * unit, spotX, smoothstep((u - 0.56) / 0.24));

          let baiFrame = 49;
          if (u >= 0.36 && u < 0.46) baiFrame = 10;
          else if (u >= 0.46 && u < 0.56) baiFrame = 20;
          else if (u >= 0.56) baiFrame = gaitFrame((u - 0.56) * 9, false);

          let liuFrame = 0;
          if (u < 0.36) liuFrame = gaitFrame(u * 11, true);
          else if (u < 0.54) liuFrame = Math.floor(u * 14) % 2 ? 3 : 2;
          else if (u < 0.78) liuFrame = gaitFrame((u - 0.54) * 8, false);
          else liuFrame = Math.floor(u * 8) % 2 ? 3 : 0;

          if (baiX < w + 60) {
            drawGrounding(ctx, baiX, floorY, unit * 1.15, 0);
            drawDressed(ctx, 0, baiFrame, baiX, floorY, 108 * unit * 1.15, 1, [0, 0, 0, 0]);
            if (u < 0.36) {
              ctx.fillStyle = dark ? '#ffad76' : '#205640';
              ctx.font = '800 16px "Avenir Next", sans-serif';
              ctx.fillText('z', baiX + 18, floorY - 68 * unit - ((u * 45) % 16));
              ctx.font = '800 12px "Avenir Next", sans-serif';
              ctx.fillText('Z', baiX + 30, floorY - 82 * unit - ((u * 45) % 16));
            }
          }

          drawGrounding(ctx, liuX, floorY, unit * 0.96, 0);
          drawDressed(ctx, 1, liuFrame, liuX, floorY, (u < 0.36 ? 116 : 108) * unit * 0.96, 1, [0, 0, 0, 0]);

          if (u >= 0.36 && u <= 0.58) {
            drawStageHeart(ctx, (baiX + liuX) / 2, floorY - 94 * unit, unit, 1);
          }

          const pill = u < 0.36 ? '小白犯困了，66 跑来接班…' : u < 0.60 ? '拍爪交接中！' : '✓ 换班完成 · 66 已上岗';
          const pw = Math.min(w - 32, 206), px = (w - pw) / 2, py = 18;
          roundRect(ctx, px, py, pw, 28, 14);
          ctx.fillStyle = dark ? 'rgba(20,41,33,0.92)' : 'rgba(255,253,245,0.95)';
          ctx.fill();
          ctx.fillStyle = dark ? '#ffad76' : '#205640';
          ctx.font = '700 11.5px "PingFang SC", sans-serif';
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillText(pill, w / 2, py + 14);
          ctx.textAlign = 'left';
          return;
        }
      }

      const ids = PETS.filter(p => squad.mask & (1 << p.id)).map(p => p.id);
      const unit = Math.min(1.65, h / (ids.length === 1 ? 195 : 225), w / [0, 270, 350, 445][ids.length]);
      const xs = ids.length === 1 ? [w * 0.58] : [w * 0.30, w * 0.55, w * 0.80];

      ids.forEach((id, i) => {
        const p = PETS[id];
        const sc = unit * p.ratio;
        const cheering = nowMs < squad.cheers[id];
        const wave = cheering || (!reduced.matches && ((t + i * 0.9) % 4.2) < 0.6);
        const blink = !reduced.matches && ((t + i * 1.4) % 4.5) < 0.13;
        const fr = wave ? (Math.floor(t * 8) % 2 ? 3 : 2) : (blink ? 1 : 0);
        const hop = cheering && !reduced.matches ? Math.abs(Math.sin(t * 8)) * 9 : 0;
        const lk = id === 2 ? lookFan : [0, 0, 0, 0];
        drawGrounding(ctx, xs[i], floorY, sc, hop);
        drawDressed(ctx, id, fr, xs[i], floorY - hop, 102 * sc, id === 1 ? -1 : 1, lk);
        if (cheering) {
          drawStageHeart(ctx, xs[i], floorY - 94 * sc, sc * 0.85, 0.95);
        }
      });
    }

    /* ---------- Scene 7: Full Paw System Cursors ---------- */
    function getCursorZones(w, h) {
      const compact = w < 400;
      const winW = Math.min(w * 0.84, 430);
      const winH = Math.min(h * 0.72, 188);
      const wx = (w - winW) / 2 + (compact ? 0 : w * 0.03);
      const wy = Math.max(12, (h - winH) * 0.40);
      const pad = compact ? 10 : 16;
      const innerW = winW - pad * 2;
      const gap = compact ? 8 : 12;
      const btnW = Math.round(innerW * 0.37);
      const btn = { x: wx + pad, y: wy + 34, w: btnW, h: 32 };
      const inp = { x: btn.x + btnW + gap, y: wy + 34, w: innerW - btnW - gap, h: 32 };
      const halfW = Math.floor((innerW - gap) / 2);
      const busy = { x: wx + pad, y: wy + 76, w: halfW, h: 48 };
      const lock = { x: wx + pad + halfW + gap, y: wy + 76, w: innerW - halfW - gap, h: 48 };
      const help = { x: wx + winW - pad - 15, y: wy + winH - 22, r: 14 };
      return { wx, wy, winW, winH, btn, inp, busy, lock, help, compact };
    }

    function hitTestCursorRole(x, y, z) {
      const inBox = b => x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h;
      if (inBox(z.btn)) return 'pointingHand';
      if (inBox(z.inp)) return 'iBeam';
      if (inBox(z.busy)) return 'busy';
      if (inBox(z.lock)) return 'notAllowed';
      if (Math.hypot(x - z.help.x, y - z.help.y) <= z.help.r + 6) return 'help';
      return 'arrow';
    }

    function drawCursorScene(ctx, w, h, nowMs, dt) {
      const dark = isDark();
      // Subtle wallpaper behind the demo window
      const bg = ctx.createLinearGradient(0, 0, w, h);
      if (dark) {
        bg.addColorStop(0, '#162b23');
        bg.addColorStop(1, '#234033');
      } else {
        bg.addColorStop(0, '#dce8cc');
        bg.addColorStop(1, '#f2e8cf');
      }
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, w, h);

      const z = getCursorZones(w, h);
      cursor.zones = z;
      drawWindowFrame(ctx, z.wx, z.wy, z.winW, z.winH, '移入鼠标，实时试试小爪子指针', dark);

      const targets = {
        arrow: [z.wx + 56, z.wy + 12],
        pointingHand: [z.btn.x + z.btn.w * 0.55, z.btn.y + z.btn.h * 0.55],
        iBeam: [z.inp.x + z.inp.w * 0.52, z.inp.y + z.inp.h * 0.5],
        busy: [z.busy.x + z.busy.w * 0.6, z.busy.y + z.busy.h * 0.55],
        notAllowed: [z.lock.x + z.lock.w * 0.55, z.lock.y + z.lock.h * 0.55],
        help: [z.help.x, z.help.y]
      };

      let roleId = 'arrow';
      let cx, cy;
      if (cursor.hover) {
        cx = cursor.px;
        cy = cursor.py;
        roleId = hitTestCursorRole(cx, cy, z);
      } else if (cursor.lockedRole) {
        roleId = cursor.lockedRole;
        const pt = targets[roleId] || targets.arrow;
        cx = pt[0];
        cy = pt[1];
      } else {
        if (!reduced.matches) cursor.autoT = (cursor.autoT + dt) % 10.8;
        const idx = Math.floor((cursor.autoT / 10.8) * CURSOR_ROLES.length) % CURSOR_ROLES.length;
        const localU = ((cursor.autoT / 10.8) * CURSOR_ROLES.length) - idx;
        const prevRole = CURSOR_ROLES[(idx + CURSOR_ROLES.length - 1) % CURSOR_ROLES.length].id;
        roleId = CURSOR_ROLES[idx].id;
        const p0 = targets[prevRole], p1 = targets[roleId];
        const mv = smoothstep(Math.min(1, localU / 0.28));
        cx = lerp(p0[0], p1[0], mv);
        cy = lerp(p0[1], p1[1], mv);
      }

      if (roleId !== cursor.lastReportedRole) {
        cursor.lastReportedRole = roleId;
        onCursorRole?.(roleId);
        updateBarBadge();
      }

      // 1. Primary button
      roundRect(ctx, z.btn.x, z.btn.y, z.btn.w, z.btn.h, 16);
      ctx.fillStyle = roleId === 'pointingHand' ? '#cd541f' : (dark ? '#2b5748' : '#205640');
      ctx.fill();
      ctx.fillStyle = '#faf7ed';
      ctx.font = '700 11.5px "PingFang SC", sans-serif';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText('点我试试', z.btn.x + z.btn.w / 2, z.btn.y + z.btn.h / 2);

      // 2. Text input
      roundRect(ctx, z.inp.x, z.inp.y, z.inp.w, z.inp.h, 8);
      ctx.fillStyle = dark ? '#111c24' : '#f4efe1';
      ctx.fill();
      ctx.strokeStyle = roleId === 'iBeam' ? '#cd541f' : (dark ? 'rgba(255,255,255,0.14)' : 'rgba(30,57,46,0.15)');
      ctx.stroke();
      if (roleId === 'iBeam') {
        ctx.fillStyle = 'rgba(205, 84, 31, 0.22)';
        ctx.fillRect(z.inp.x + 10, z.inp.y + 7, Math.min(z.inp.w - 20, 74), 18);
      }
      ctx.fillStyle = dark ? '#f0e8d2' : '#1e392e';
      ctx.font = '500 11.5px "PingFang SC", sans-serif';
      ctx.textAlign = 'left';
      ctx.fillText('饭团今天很开心', z.inp.x + 10, z.inp.y + z.inp.h / 2);

      // 3. Busy card
      roundRect(ctx, z.busy.x, z.busy.y, z.busy.w, z.busy.h, 10);
      ctx.fillStyle = dark ? '#20313d' : '#f7f2e4';
      ctx.fill();
      ctx.fillStyle = dark ? '#d8e4e0' : '#3a4e42';
      ctx.font = '600 11px "PingFang SC", sans-serif';
      ctx.fillText(roleId === 'busy' ? '正在导出 GIF…' : '后台任务区', z.busy.x + 10, z.busy.y + 18);
      roundRect(ctx, z.busy.x + 10, z.busy.y + 32, z.busy.w - 20, 5, 2.5);
      ctx.fillStyle = dark ? 'rgba(255,255,255,0.12)' : 'rgba(30,57,46,0.1)';
      ctx.fill();
      const prog = roleId === 'busy' ? ((nowMs * 0.0005) % 1) : 0.4;
      roundRect(ctx, z.busy.x + 10, z.busy.y + 32, (z.busy.w - 20) * prog, 5, 2.5);
      ctx.fillStyle = '#cd541f';
      ctx.fill();

      // 4. Locked card
      roundRect(ctx, z.lock.x, z.lock.y, z.lock.w, z.lock.h, 10);
      ctx.fillStyle = roleId === 'notAllowed'
        ? (dark ? 'rgba(232,92,74,0.16)' : 'rgba(216,68,52,0.09)')
        : (dark ? 'rgba(255,255,255,0.05)' : 'rgba(30,57,46,0.05)');
      ctx.fill();
      if (roleId === 'notAllowed') {
        ctx.strokeStyle = 'rgba(216, 68, 52, 0.45)';
        ctx.stroke();
      }
      ctx.fillStyle = roleId === 'notAllowed'
        ? (dark ? '#ff9d92' : '#b83d30')
        : (dark ? 'rgba(255,255,255,0.45)' : 'rgba(30,57,46,0.45)');
      ctx.fillText('只读锁定项', z.lock.x + 10, z.lock.y + 24);

      // 5. Footer hint & help icon
      ctx.fillStyle = dark ? 'rgba(201,214,200,0.68)' : 'rgba(77,98,86,0.72)';
      ctx.font = '500 10.5px "PingFang SC", sans-serif';
      const activeMeta = CURSOR_ROLES.find(r => r.id === roleId) || CURSOR_ROLES[0];
      ctx.fillText(`当前状态：${activeMeta.label} (${activeMeta.id})`, z.wx + 14, z.help.y);

      ctx.beginPath();
      ctx.arc(z.help.x, z.help.y, z.help.r, 0, Math.PI * 2);
      ctx.fillStyle = roleId === 'help' ? '#cd541f' : (dark ? '#263a49' : '#ebe4d2');
      ctx.fill();
      ctx.fillStyle = roleId === 'help' ? '#faf7ed' : (dark ? '#ffad76' : '#205640');
      ctx.font = '800 12px "Avenir Next", sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText('?', z.help.x, z.help.y + 0.5);
      if (roleId === 'help') {
        const tw = 96;
        roundRect(ctx, z.help.x - tw + 12, z.help.y - 40, tw, 22, 11);
        ctx.fillStyle = dark ? '#203647' : '#1e392e';
        ctx.fill();
        ctx.fillStyle = '#faf7ed';
        ctx.font = '600 10px "PingFang SC", sans-serif';
        ctx.fillText('查看爪爪帮助', z.help.x - tw / 2 + 12, z.help.y - 29);
      }
      ctx.textAlign = 'left';

      // Click ripple
      if (nowMs < cursor.pressedUntil) {
        const rp = 1 - (cursor.pressedUntil - nowMs) / 360;
        ctx.save();
        ctx.beginPath();
        ctx.arc(cx, cy, 6 + rp * 20, 0, Math.PI * 2);
        ctx.strokeStyle = `rgba(205, 84, 31, ${(1 - rp) * 0.85})`;
        ctx.lineWidth = 2.2;
        ctx.stroke();
        ctx.restore();
      }

      // Real extracted paw cursor sprite!
      const roleObj = CURSOR_ROLES.find(r => r.id === roleId) || CURSOR_ROLES[0];
      const imgKey = roleObj.animated ? `${cursor.pet}-busy-${Math.floor(nowMs / 95) % 8}` : `${cursor.pet}-${roleObj.id}`;
      const im = CUR_IMG[imgKey];
      const sz = z.compact ? 42 : 52;
      if (im) {
        const pressScale = nowMs < cursor.pressedUntil ? 0.88 : 1;
        ctx.save();
        ctx.translate(cx, cy);
        ctx.scale(pressScale, pressScale);
        ctx.shadowColor = 'rgba(0,0,0,0.26)';
        ctx.shadowBlur = 7;
        ctx.shadowOffsetY = 2;
        ctx.drawImage(im, -roleObj.hx * sz, -roleObj.hy * sz, sz, sz);
        ctx.restore();
      }
    }

    /* ---------- Scene 8: AI Bridge, Agent Outfits & IME Buddy ---------- */
    function drawAI(ctx, w, h, nowMs, dt) {
      const dark = isDark();
      const t = nowMs * 0.001;
      const bg = ctx.createLinearGradient(0, 0, w, h);
      if (dark) {
        bg.addColorStop(0, '#14262c');
        bg.addColorStop(1, '#203b39');
      } else {
        bg.addColorStop(0, '#dae6ca');
        bg.addColorStop(1, '#f2e8ce');
      }
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, w, h);
      ai.confirmHit = null;

      const compact = w < 420;
      const unit = compact ? Math.min(0.95, h / 210) : Math.min(1.42, h / 210, w / 360);

      if (ai.mode === 'bubble') {
        if (ai.bubbleStage === 'run') {
          ai.bubbleT += dt;
          if (ai.bubbleT >= 1.8) {
            ai.bubbleStage = 'done';
            onAiState?.();
          }
        }

        const wx = compact ? 12 : w * 0.06;
        const wy = compact ? 10 : 16;
        const winW = compact ? w - 24 : w * 0.50;
        const winH = compact ? h * 0.42 : h * 0.68;
        drawWindowFrame(ctx, wx, wy, winW, winH, 'Terminal · codex / claude', true);

        const logs = [
          '$ codex "优化跟手并跑校验"',
          '▸ 已更新桌面钩子配置',
          '▸ 待确认：运行真机测试？',
          '✓ 桌宠直投：继续执行',
          '✓ 28 项检查全部通过！'
        ];
        const shownCount = ai.bubbleStage === 'ask' ? 3 : (ai.bubbleStage === 'run' ? 4 : 5);
        const visible = compact ? logs.slice(Math.max(0, shownCount - 2), shownCount) : logs.slice(0, shownCount);
        ctx.font = `500 ${compact ? 9.5 : 11}px ui-monospace, SFMono-Regular, Menlo, monospace`;
        ctx.textBaseline = 'top';
        visible.forEach((ln, i) => {
          ctx.fillStyle = ln.startsWith('✓') ? '#7ee2a8' : ln.startsWith('$') ? '#ffd899' : '#cfe0e6';
          ctx.fillText(ln, wx + 12, wy + (compact ? 30 : 34) + i * (compact ? 17 : 23));
        });

        const petX = compact ? w * 0.80 : w * 0.80;
        const petY = compact ? h * 0.88 : h * 0.82;
        const fr = ai.bubbleStage === 'run'
          ? (Math.floor(t * 14) % 2 ? 8 : 9)
          : (ai.bubbleStage === 'done' ? (Math.floor(t * 7) % 2 ? 3 : 2) : 2);
        drawGrounding(ctx, petX, petY - 2, unit, 0);
        drawDressed(ctx, 2, fr, petX, petY, (compact ? 98 : 104) * unit, -1, getLook());

        if (ai.bubbleStage === 'done') {
          drawStageHeart(ctx, petX - 22, petY - 92 * unit, unit * 0.9, 1);
          drawStageStar(ctx, petX + 20, petY - 98 * unit, 6 * unit, 1);
        }

        // Interactive speech bubble
        const bw = compact ? w * 0.56 : Math.min(206, w * 0.40);
        const bh = ai.bubbleStage === 'ask' ? (compact ? 74 : 84) : 60;
        const bx = compact ? 12 : clamp(petX - bw * 0.72, wx + winW + 10, w - bw - 12);
        const by = compact ? h - bh - 12 : Math.max(16, petY - 110 * unit - bh);

        ctx.save();
        ctx.shadowColor = 'rgba(15, 28, 24, 0.22)';
        ctx.shadowBlur = 14;
        ctx.shadowOffsetY = 5;
        roundRect(ctx, bx, by, bw, bh, 14);
        ctx.fillStyle = dark ? 'rgba(20, 42, 54, 0.95)' : 'rgba(255, 253, 245, 0.97)';
        ctx.fill();
        ctx.restore();
        roundRect(ctx, bx, by, bw, bh, 14);
        ctx.strokeStyle = dark ? 'rgba(187,223,172,0.24)' : 'rgba(32,86,64,0.16)';
        ctx.stroke();

        ctx.fillStyle = ai.bubbleStage === 'done' ? '#2e9e64' : '#cd541f';
        ctx.beginPath(); ctx.arc(bx + 14, by + 16, 3.8, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = dark ? '#faf4e1' : '#1e392e';
        ctx.font = '700 11px "PingFang SC", sans-serif';
        ctx.textBaseline = 'middle';
        ctx.fillText('Codex 搭子', bx + 23, by + 16);

        ctx.fillStyle = dark ? '#e5eedf' : '#30473c';
        ctx.font = '600 11.5px "PingFang SC", sans-serif';
        const msg = ai.bubbleStage === 'ask' ? '是否立即运行真机测试？'
          : ai.bubbleStage === 'run' ? '收到！正在跑校验…'
          : '✓ 28 项检查全部通过！';
        ctx.fillText(msg, bx + 12, by + 38);

        if (ai.bubbleStage === 'ask') {
          const btn = { x: bx + 12, y: by + 51, w: 78, h: 24 };
          ai.confirmHit = btn;
          roundRect(ctx, btn.x, btn.y, btn.w, btn.h, 12);
          ctx.fillStyle = dark ? '#bbdfac' : '#205640';
          ctx.fill();
          ctx.fillStyle = dark ? '#142921' : '#faf7ed';
          ctx.font = '700 10.5px "PingFang SC", sans-serif';
          ctx.textAlign = 'center';
          ctx.fillText('继续执行', btn.x + btn.w / 2, btn.y + btn.h / 2);
          ctx.textAlign = 'left';
        } else if (ai.bubbleStage === 'run') {
          const pct = clamp(ai.bubbleT / 1.8, 0.1, 1);
          roundRect(ctx, bx + 12, by + 50, bw - 24, 5, 2.5);
          ctx.fillStyle = dark ? 'rgba(255,255,255,0.14)' : 'rgba(30,57,46,0.12)';
          ctx.fill();
          roundRect(ctx, bx + 12, by + 50, (bw - 24) * pct, 5, 2.5);
          ctx.fillStyle = '#cd541f';
          ctx.fill();
        }
        return;
      }

      if (ai.mode === 'agent') {
        ai.agentT += dt;
        const winW = w * 0.62, winH = h * 0.60;
        const wx = w * 0.08, wy = 18;
        const winTitle = ai.agent === 'codex' ? 'Codex · 自动切小学霸穿搭'
          : ai.agent === 'claude' ? 'Claude Code · 自动切航海家穿搭'
          : 'Codex 电脑操作 · 宠物鼠标跟随';
        drawWindowFrame(ctx, wx, wy, winW, winH, winTitle, dark);

        // Simple mock UI inside window
        roundRect(ctx, wx + 14, wy + 38, winW - 28, 22, 6);
        ctx.fillStyle = dark ? 'rgba(255,255,255,0.08)' : '#f2ede0';
        ctx.fill();
        roundRect(ctx, wx + 14, wy + 70, (winW - 28) * 0.62, 22, 6);
        ctx.fillStyle = dark ? 'rgba(187,223,172,0.14)' : '#e6eedc';
        ctx.fill();
        roundRect(ctx, wx + 14, wy + 102, 74, 24, 12);
        ctx.fillStyle = '#cd541f';
        ctx.fill();
        ctx.fillStyle = '#faf7ed';
        ctx.font = '700 10.5px "PingFang SC", sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('运行构建', wx + 51, wy + 114);
        ctx.textAlign = 'left';

        const floorY = h * 0.87;
        if (ai.agent === 'pointer') {
          const cyc = (ai.agentT * 0.45) % 1;
          const pX = lerp(wx + 48, wx + winW - 24, 0.5 - 0.5 * Math.cos(cyc * Math.PI * 2));
          const pY = lerp(wy + 48, wy + 112, 0.5 - 0.5 * Math.sin(cyc * Math.PI * 2));
          const petX = clamp(pX + 42, w * 0.24, w * 0.86);
          const petY = clamp(pY + 52, h * 0.60, floorY);
          const facing = Math.sin(cyc * Math.PI * 2) >= 0 ? 1 : -1;
          drawGrounding(ctx, petX, petY, unit, 0);
          drawDressed(ctx, 1, gaitFrame(ai.agentT * 3.2, true), petX, petY, 108 * unit, facing, E.starterLooks.scholar);
          drawPointerArrow(ctx, pX, pY);
          drawSpeechBubble(ctx, petX, petY - 102 * unit, '跟着 Codex 指针跑', dark);
        } else {
          const petX = w * 0.78;
          const agentLook = ai.agent === 'codex' ? E.starterLooks.scholar : E.starterLooks.sailor;
          const fr = Math.floor(t * 10) % 2 ? 8 : 9;
          drawGrounding(ctx, petX, floorY, unit, 0);
          drawDressed(ctx, 2, fr, petX, floorY, 112 * unit, -1, agentLook);
          drawSpeechBubble(ctx, petX, floorY - 110 * unit, ai.agent === 'codex' ? 'Codex · 小学霸' : 'Claude · 航海家', dark);
        }
        return;
      }

      // IME buddy mode
      ai.imeT += dt;
      const wx = compact ? 12 : w * 0.08;
      const wy = 20;
      const winW = compact ? w - 24 : w * 0.56;
      const winH = compact ? h * 0.44 : h * 0.64;
      drawWindowFrame(ctx, wx, wy, winW, winH, '输入法搭子 · 本机规则联动', dark);

      roundRect(ctx, wx + winW - 84, wy + 34, 72, 24, 12);
      ctx.fillStyle = ai.imeCN ? '#cd541f' : '#2c6c8a';
      ctx.fill();
      ctx.fillStyle = '#faf7ed';
      ctx.font = '700 11px "PingFang SC", sans-serif';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(ai.imeCN ? '拼 · 中文' : 'ABC · EN', wx + winW - 48, wy + 46);
      ctx.textAlign = 'left';

      ctx.fillStyle = dark ? '#f4edda' : '#1e392e';
      ctx.font = `600 ${compact ? 11.5 : 13}px "PingFang SC", monospace`;
      ctx.fillText(
        ai.imeCN ? '周报：今天和 66 一起改完了落地页' : 'git commit -m "feat: guided tour"',
        wx + 14, wy + (compact ? 74 : 84)
      );

      const petX = w * 0.78;
      const petY = h * 0.87;
      const fr = ai.imeCN ? (Math.floor(t * 9) % 2 ? 3 : 2) : 12;
      drawGrounding(ctx, petX, petY, unit * 0.96, 0);
      drawDressed(ctx, 1, fr, petX, petY, 110 * unit * 0.96, ai.imeCN ? -1 : 1, [0, 0, 0, 0]);
      drawSpeechBubble(ctx, petX, petY - 106 * unit, ai.imeCN ? '中 · 挥爪打招呼' : 'EN · 歪头切换', dark);
    }

    /* ---------- Scene 9: AI Custom Action & Website Embed ---------- */
    function drawEmbed(ctx, w, h, nowMs) {
      const dark = isDark();
      const t = nowMs * 0.001;
      const bg = ctx.createLinearGradient(0, 0, w, h);
      if (dark) {
        bg.addColorStop(0, '#172a23');
        bg.addColorStop(1, '#233f32');
      } else {
        bg.addColorStop(0, '#e3ebd4');
        bg.addColorStop(1, '#f6eedb');
      }
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, w, h);

      // Embedded website browser mockup
      const compact = w < 380;
      const wx = w * 0.06, wy = compact ? 10 : 14, winW = w * 0.88, winH = h - (compact ? 38 : 46);
      drawWindowFrame(ctx, wx, wy, winW, winH, compact ? 'my-site.dev · paw.js' : 'https://my-site.dev · 已接入 paw.js', dark);

      // Minimal blog content inside the browser
      ctx.fillStyle = dark ? '#faf4e1' : '#1e392e';
      ctx.font = `800 ${compact ? 12.5 : 15}px "Yuanti SC", "PingFang SC", sans-serif`;
      ctx.textBaseline = 'top';
      ctx.fillText('欢迎来到我的个人主页', wx + 14, wy + (compact ? 34 : 40));

      ctx.fillStyle = dark ? '#c9d6c8' : '#4d6256';
      ctx.font = `500 ${compact ? 9.5 : 11}px "PingFang SC", sans-serif`;
      ctx.fillText(compact ? '右下角小猫由一行脚本接入' : '右下角的小猫就是通过一行脚本接入的。', wx + 14, wy + (compact ? 54 : 64));

      // Mock card lines
      const cardW = compact ? winW * 0.56 : winW * 0.50;
      roundRect(ctx, wx + 14, wy + (compact ? 74 : 88), cardW, compact ? 34 : 44, 9);
      ctx.fillStyle = dark ? 'rgba(255,255,255,0.06)' : '#f4efe1';
      ctx.fill();
      ctx.fillStyle = dark ? '#bbdfac' : '#205640';
      ctx.font = `600 ${compact ? 9 : 10.5}px ui-monospace, SFMono-Regular, Menlo, monospace`;
      ctx.fillText(compact ? 'PawPet.act("击掌")' : embed.code, wx + 22, wy + (compact ? 87 : 105));

      // Pet embedded in bottom-right corner of the website!
      const unit = compact ? Math.min(0.92, h / 220) : Math.min(1.26, h / 235, w / 390);
      const petX = wx + winW - (compact ? 46 : 56) * unit;
      const petY = wy + winH - 6;
      embed.petHit = { x: petX, y: petY - 48 * unit, r: 54 * unit };

      const elapsed = (nowMs - embed.start) / 1000;
      let fr = 0, lift = 0;
      if (embed.act === 'highfive') {
        const beats = [0, 2, 3, 3, 2, 0];
        fr = elapsed < 1.3 ? beats[Math.min(beats.length - 1, Math.floor(elapsed * 5))] : (Math.floor(t * 5) % 2 ? 3 : 2);
        if (elapsed < 1.2) drawStageStar(ctx, petX - 24 * unit, petY - 82 * unit, 6 * unit, 1 - elapsed / 1.2);
      } else if (embed.act === 'cheer') {
        const u = Math.min(1, elapsed / 1.4);
        lift = Math.abs(Math.sin(t * 7)) * (u < 1 ? 18 : 6);
        fr = lift > 8 ? 35 : 33;
        drawStageHeart(ctx, petX, petY - 100 * unit - Math.sin(t * 5) * 6, unit * 0.88, 0.95);
      } else if (embed.act === 'stretch') {
        const u = Math.min(0.99, (elapsed % 2.1) / 2.1);
        fr = sampleActivityFrame(2, 2, u, -1).frame;
      } else {
        fr = Math.floor(t * 6) % 2 ? 3 : 2;
      }

      drawGrounding(ctx, petX, petY - 2, unit, lift);
      drawDressed(ctx, 2, fr, petX, petY - lift, 102 * unit, -1, getLook());
      drawSpeechBubble(ctx, petX - (compact ? 4 : 10) * unit, Math.max(wy + 58, petY - (compact ? 84 : 104) * unit), embed.text, dark);
    }

    /* ---------- Scene 10: All 3 Pets Waving Goodbye/Welcome ---------- */
    function drawFinish(ctx, w, h, nowMs) {
      const dark = isDark();
      const t = nowMs * 0.001;
      drawSkyBackground(ctx, w, h, dark ? 1 : 0);

      const cheering = nowMs < finish.cheerUntil;
      const unit = Math.min(1.62, h / 205, w / 420);
      const footY = h * 0.81;
      const xs = [w * 0.28, w * 0.54, w * 0.80];
      const lookFan = getLook();

      [0, 1, 2].forEach((id, i) => {
        const p = PETS[id];
        const sc = unit * p.ratio;
        const wave = cheering || (!reduced.matches && ((t + i * 0.65) % 2.8) < 0.85);
        const fr = wave ? (Math.floor(t * (cheering ? 10 : 7)) % 2 ? 3 : 2) : 0;
        const hop = cheering && !reduced.matches ? Math.abs(Math.sin(t * 7 + i)) * 9 : 0;
        drawGrounding(ctx, xs[i], footY - 2, sc, hop);
        drawDressed(ctx, id, fr, xs[i], footY - hop, 102 * sc, id === 1 ? -1 : 1, id === 2 ? lookFan : [0, 0, 0, 0]);
        if (cheering) {
          const u = 1 - (finish.cheerUntil - nowMs) / 1600;
          drawStageHeart(ctx, xs[i], footY - (88 + u * 20) * sc, sc * 0.85, Math.sin(u * Math.PI));
          drawStageStar(ctx, xs[i] + (i === 1 ? -20 : 20) * sc, footY - (96 + u * 12) * sc, 5 * sc, Math.sin(u * Math.PI));
        }
      });
    }

    function loop(nowMs) {
      rafId = 0;
      if (!activeScene || document.hidden) return;
      const dt = lastMs ? Math.min(0.05, (nowMs - lastMs) / 1000) : 0.016;
      lastMs = nowMs;
      const box = sizeCanvas();
      if (box) {
        const { ctx, w, h } = box;
        if (activeScene === 'play') drawPlay(ctx, w, h, nowMs, dt);
        else if (activeScene === 'focus') drawFocus(ctx, w, h, nowMs);
        else if (activeScene === 'squad') drawSquad(ctx, w, h, nowMs);
        else if (activeScene === 'cursor') drawCursorScene(ctx, w, h, nowMs, dt);
        else if (activeScene === 'ai') drawAI(ctx, w, h, nowMs, dt);
        else if (activeScene === 'embed') drawEmbed(ctx, w, h, nowMs);
        else if (activeScene === 'finish') drawFinish(ctx, w, h, nowMs);
      }
      rafId = requestAnimationFrame(loop);
    }

    function wake() {
      if (activeScene && !rafId && !document.hidden) {
        lastMs = 0;
        rafId = requestAnimationFrame(loop);
      }
    }

    // Canvas pointer interactions
    canvas.addEventListener('pointermove', e => {
      if (activeScene !== 'cursor') return;
      const rect = canvas.getBoundingClientRect();
      cursor.hover = true;
      cursor.lockedRole = null;
      cursor.px = e.clientX - rect.left;
      cursor.py = e.clientY - rect.top;
    });

    canvas.addEventListener('pointerleave', () => {
      if (activeScene !== 'cursor') return;
      cursor.hover = false;
    });

    canvas.addEventListener('pointerdown', e => {
      const rect = canvas.getBoundingClientRect();
      const x = e.clientX - rect.left;
      const y = e.clientY - rect.top;
      const w = rect.width, h = rect.height;
      const now = performance.now();

      if (activeScene === 'play') {
        const petPx = play.x * w, petPy = play.y * h;
        play.ball = null;
        play.bubbles = null;
        if (Math.abs(x - petPx) < 55 && y <= petPy + 12 && y >= petPy - 110) {
          play.firefly = null;
          play.act = 6;
          play.actStart = now / 1000;
          play.actDur = 2.2;
          onNotice?.('摸了摸饭团的小脑袋，它开心地蹭了蹭你。');
        } else {
          play.act = 0;
          play.firefly = { x: x / w, y: y / h, born: now / 1000, caughtAt: 0 };
          onNotice?.('萤火虫飞出来了，饭团正跑过去追！');
        }
      } else if (activeScene === 'focus') {
        if (focus.dialHit && Math.hypot(x - focus.dialHit.x, y - focus.dialHit.y) <= focus.dialHit.r) {
          api.toggleFocus();
        }
      } else if (activeScene === 'squad') {
        if (!squad.shift) {
          const ids = PETS.filter(p => squad.mask & (1 << p.id)).map(p => p.id);
          const idx = ids.length === 1 ? 0 : Math.min(ids.length - 1, Math.floor((x / w) * ids.length));
          squad.cheers[ids[idx]] = now + 1500;
          onNotice?.(`${PETS[ids[idx]].name}朝你挥了挥小爪子！`);
        }
      } else if (activeScene === 'cursor') {
        cursor.pressedUntil = now + 360;
      } else if (activeScene === 'ai') {
        if (ai.mode === 'bubble' && ai.bubbleStage === 'ask' && ai.confirmHit) {
          const b = ai.confirmHit;
          if (x >= b.x - 10 && x <= b.x + b.w + 10 && y >= b.y - 10 && y <= b.y + b.h + 10) {
            api.confirmAiBubble();
          }
        } else if (ai.mode === 'ime') {
          api.setImeCN(!ai.imeCN);
        }
      } else if (activeScene === 'embed') {
        api.triggerEmbedAction(embed.act);
      } else if (activeScene === 'finish') {
        finish.cheerUntil = now + 1600;
        onNotice?.('小白、66 和饭团都在向你挥爪！');
      }
    });

    onArtChanged(wake);
    document.addEventListener('visibilitychange', () => {
      if (!document.hidden) wake();
    });

    const api = {
      enter(scene) {
        activeScene = scene;
        desktop.classList.toggle('custom-cursor', scene === 'cursor');
        preloadForScene(scene);
        const tips = {
          play: '点草地放萤火虫 · 点饭团摸摸头',
          focus: '点时钟开始或暂停',
          squad: '点伙伴打招呼',
          cursor: '移入桌面体验真实小爪子',
          ai: '',
          embed: '点右下角饭团也能触发动作',
          finish: '点一下，全员欢呼'
        };
        setTip(tips[scene] || '');
        if (scene === 'embed') embed.start = performance.now();
        updateBarBadge();
        wake();
      },
      leave() {
        activeScene = null;
        desktop.classList.remove('custom-cursor');
        cancelAnimationFrame(rafId);
        rafId = 0;
        setTip('');
        updateBarBadge();
      },
      // Play controls
      triggerToy(kind) {
        const nowSec = performance.now() / 1000;
        play.firefly = null;
        play.ball = null;
        play.bubbles = null;
        play.act = 0;
        if (kind === 'firefly') {
          play.firefly = { x: play.x > 0.5 ? 0.28 : 0.78, y: 0.48, born: nowSec, caughtAt: 0 };
          onNotice?.('放出一只萤火虫！也可以直接点草地任意位置。');
        } else if (kind === 'ball') {
          play.ball = { born: nowSec };
          onNotice?.('甩出网球！饭团飞奔过去接球了。');
        } else if (kind === 'bubbles') {
          play.bubbles = { born: nowSec };
          onNotice?.('吹出一串泡泡，饭团跳起来拍泡泡啦！');
        } else if (kind === 'snack') {
          play.act = 5;
          play.actStart = nowSec;
          play.actDur = 2.3;
          onNotice?.('抛出一颗小零食，饭团一口接住！');
        } else if (kind === 'pat') {
          play.act = 6;
          play.actStart = nowSec;
          play.actDur = 2.2;
          onNotice?.('摸摸头，冒出好多小爱心。');
        }
      },
      // Focus controls
      setFocusMinutes(min) {
        focus.minutes = min;
        focus.totalSec = min * 60;
        focus.remainingSec = min * 60;
        focus.running = false;
        focus.paused = false;
        focus.celebrateUntil = 0;
        updateBarBadge();
        onFocusUI?.();
      },
      toggleFocus() {
        const now = performance.now();
        if (!focus.running) {
          focus.running = true;
          focus.paused = false;
          focus.remainingSec = focus.totalSec;
          focus.endAt = now + focus.remainingSec * 1000;
          focus.celebrateUntil = 0;
          onNotice?.('开始专注！饭团已自动戴上金丝圆框镜。');
        } else if (!focus.paused) {
          focus.remainingSec = Math.max(0, (focus.endAt - now) / 1000);
          focus.paused = true;
          onNotice?.('已暂停专注，随时点击继续。');
        } else {
          focus.paused = false;
          focus.endAt = now + focus.remainingSec * 1000;
          onNotice?.('继续专注，饭团陪着你。');
        }
        updateBarBadge();
        onFocusUI?.();
      },
      celebrateFocus() {
        focus.running = false;
        focus.paused = false;
        focus.remainingSec = focus.totalSec;
        focus.celebrateUntil = performance.now() + 2800;
        updateBarBadge();
        onFocusUI?.();
        onNotice?.('完成一轮专注，饭团送你一颗爱心！');
      },
      getFocusState() {
        return { minutes: focus.minutes, running: focus.running, paused: focus.paused };
      },
      // Squad controls
      setRoster(mask) {
        squad.mask = mask;
        squad.shift = null;
      },
      triggerShift() {
        squad.shift = { start: performance.now() };
        onNotice?.('小白犯困了，66 跑来拍爪接班！');
      },
      // Cursor controls
      setCursorPet(petKey) {
        cursor.pet = petKey;
        preloadCursors(petKey);
      },
      selectCursorRole(roleId) {
        cursor.hover = false;
        cursor.lockedRole = roleId;
        cursor.lastReportedRole = roleId;
        onCursorRole?.(roleId);
        updateBarBadge();
      },
      // AI controls
      setAiMode(mode) {
        ai.mode = mode;
        if (mode === 'bubble') {
          ai.bubbleStage = 'ask';
          ai.bubbleT = 0;
          setTip('');
        } else if (mode === 'agent') {
          ai.agentT = 0;
          setTip('切换不同助手，自动换专属穿搭');
        } else {
          setTip('点右侧桌面也能切换中英文');
        }
        onAiState?.();
      },
      confirmAiBubble() {
        if (ai.bubbleStage !== 'ask') return;
        ai.bubbleStage = 'run';
        ai.bubbleT = 0;
        onNotice?.('已通过桌宠气泡直接回复 Codex：继续执行！');
        onAiState?.();
      },
      resetAiBubble() {
        ai.bubbleStage = 'ask';
        ai.bubbleT = 0;
        onAiState?.();
      },
      setAiAgent(agent) {
        ai.agent = agent;
        ai.agentT = 0;
        onAiState?.();
      },
      setImeCN(isCN) {
        ai.imeCN = isCN;
        onNotice?.(isCN ? '切到中文输入法：66 挥爪打招呼。' : '切到英文输入法：66 歪头提醒。');
        onAiState?.();
      },
      getAiState() {
        return { mode: ai.mode, bubbleStage: ai.bubbleStage, agent: ai.agent, imeCN: ai.imeCN };
      },
      // Embed controls
      triggerEmbedAction(act) {
        const meta = {
          highfive: { text: '做到了！', code: 'PawPet.act("击掌", "做到了！")' },
          cheer: { text: '上线啦！', code: 'PawPet.act("jump", "上线啦！")' },
          stretch: { text: '休息一下～', code: 'PawPet.act("stretch", "休息一下～")' },
          greet: { text: '欢迎光临！', code: 'PawPet.act("greet", "欢迎光临！")' }
        }[act] || { text: '做到了！', code: 'PawPet.act("击掌", "做到了！")' };
        embed.act = act;
        embed.start = performance.now();
        embed.text = meta.text;
        embed.code = meta.code;
      }
    };

    return api;
  }

  window.PawHomeStage = { createStage };
})();
