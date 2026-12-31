'use strict';

(() => {
  const E = window.PawEngine;
  const StageFactory = window.PawHomeStage;
  if (!E || !StageFactory) return;

  const $ = selector => document.querySelector(selector);
  const $$ = selector => [...document.querySelectorAll(selector)];

  const hero = $('.hero');
  const desktop = $('.desktop');
  const pet = $('.pet');
  const portrait = $('.pet canvas').getContext('2d');
  const message = $('#message');
  const bubble = $('.bubble');
  const looks = $$('[data-look]');
  const preview = $('#sticker-preview');
  const stageCanvas = $('#stage-canvas');
  const save = $('#save');
  const notice = $('#notice');
  const stepTrack = $('#step-track');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');

  const STEPS = [
    { id: 'say',     label: '陪你打字' },
    { id: 'dress',   label: '衣橱换装' },
    { id: 'sticker', label: '动态表情包' },
    { id: 'play',    label: '桌面玩耍' },
    { id: 'focus',   label: '专注陪伴' },
    { id: 'squad',   label: '三宠换班' },
    { id: 'cursor',  label: '爪爪光标' },
    { id: 'ai',      label: 'AI 互联' },
    { id: 'embed',   label: '动作与嵌入' },
    { id: 'finish',  label: '接它回家' }
  ];
  const scenes = ['home', ...STEPS.map(s => s.id)];
  const HASH_ALIASES = {
    meadow: 'play',
    wardrobe: 'dress',
    stickers: 'sticker',
    desktop: 'squad',
    cursors: 'cursor',
    download: 'finish'
  };
  const STAGE_SCENES = new Set(['play', 'focus', 'squad', 'cursor', 'ai', 'embed', 'finish']);

  const fan = 2;
  const wave = [3, 2, 3, 2, 0, 1, 0, 2, 3];
  const caption = () => message.value.trim() || message.placeholder;
  let scene = 'home';
  let look = 'plain';
  let timer, frame = 3, revision = 0;

  // Build clickable segmented progress bar
  stepTrack.innerHTML = STEPS.map((s, i) =>
    `<a class="step-dot" href="#${s.id}" data-dot="${i + 1}" aria-label="第 ${i + 1} 步：${s.label}" title="${i + 1}. ${s.label}"></a>`
  ).join('');
  const stepDots = $$('.step-dot');

  function setNotice(msg) {
    notice.textContent = msg || '';
  }

  function drawPet(ctx, pose, outfit, petId = fan) {
    const size = ctx.canvas.width;
    ctx.clearRect(0, 0, size, size);
    E.drawDressed(ctx, petId, pose, size / 2, size * 302 / 320, size, 1, outfit);
  }

  function drawSquadAvatars() {
    for (const c of $$('[data-squad-avatar]')) {
      const val = c.dataset.squadAvatar;
      const ctx = c.getContext('2d');
      const sz = c.width;
      ctx.clearRect(0, 0, sz, sz);
      if (val === 'all') {
        E.drawDressed(ctx, 0, 0, sz * 0.28, sz * 0.90, sz * 0.56, 1, [0, 0, 0, 0]);
        E.drawDressed(ctx, 1, 0, sz * 0.54, sz * 0.92, sz * 0.44, -1, [0, 0, 0, 0]);
        E.drawDressed(ctx, 2, 0, sz * 0.76, sz * 0.92, sz * 0.46, 1, E.starterLooks[look]);
      } else {
        const id = Number(val);
        drawPet(ctx, 0, id === fan ? E.starterLooks[look] : [0, 0, 0, 0], id);
      }
    }
  }

  function paint() {
    if (!E.IMG.fan) return;
    pet.classList.add('ready');
    drawPet(portrait, frame, E.starterLooks[look]);
    if (scene === 'dress') {
      for (const button of looks) {
        drawPet(button.querySelector('canvas').getContext('2d'), 0, E.starterLooks[button.dataset.look]);
      }
    } else if (scene === 'squad') {
      drawSquadAvatars();
    }
  }

  function animate(poses) {
    clearTimeout(timer);
    let index = 0;
    function advance() {
      frame = poses[index++];
      paint();
      if (index < poses.length && !reduced.matches) timer = setTimeout(advance, 155);
    }
    advance();
  }

  function selectLook(key) {
    look = key;
    for (const btn of looks) btn.setAttribute('aria-pressed', String(btn.dataset.look === look));
    for (const link of $$('[data-play]')) {
      link.href = './try.html?fantuan=' + look + '#meadow';
    }
    E.starterLooks[look].filter(Boolean).forEach(id => E.loadLayer(fan, id));
  }

  let leftPaw = false;
  function typeAlong() {
    bubble.textContent = caption();
    leftPaw = !leftPaw;
    animate(leftPaw ? [8, 9, 8, 9, 0] : [9, 8, 9, 8, 0]);
  }

  // Preview and download use the same frame renderer.
  function drawSticker(ctx, pose, outfit, text) {
    ctx.fillStyle = '#fff1cc';
    ctx.fillRect(0, 0, 360, 360);
    E.drawDressed(ctx, fan, pose, 180, 282, 278, 1, outfit);
    ctx.font = 'bold 42px "Yuanti SC", "PingFang SC", sans-serif';
    ctx.textAlign = 'center';
    ctx.fillStyle = '#233e33';
    ctx.fillText(text, 180, 333, 330);
  }

  function playSticker() {
    clearTimeout(timer);
    const ctx = preview.getContext('2d');
    let index = 0;
    function advance() {
      drawSticker(ctx, wave[index++ % wave.length], E.starterLooks[look], caption());
      if (index < wave.length * 3 && !reduced.matches && !document.hidden) timer = setTimeout(advance, 160);
    }
    advance();
  }

  async function prepareSticker() {
    preview.setAttribute('aria-label', '饭团挥爪的表情包，配文' + caption());
    const request = revision;
    save.disabled = true;
    try {
      await Promise.all([E.loadBase(fan, 0), ...E.starterLooks[look].filter(Boolean).map(id => E.loadLayer(fan, id))]);
      if (request !== revision) return;
      playSticker();
      save.disabled = false;
    } catch {
      if (request === revision) setNotice('图片加载失败，请返回上一步再试。');
    }
  }

  // Initialize live desktop stage for Steps 4–10
  const focusToggleBtn = $('#focus-toggle');
  const aiSubHost = $('#ai-sub-controls');

  const stage = StageFactory.createStage({
    canvas: stageCanvas,
    desktop,
    tipEl: $('#stage-tip'),
    badgeEl: $('#bar-badge'),
    getLook: () => E.starterLooks[look],
    onNotice: setNotice,
    onCursorRole: roleId => {
      for (const b of $$('[data-crole]')) {
        b.setAttribute('aria-pressed', String(b.dataset.crole === roleId));
      }
    },
    onFocusUI: syncFocusUI,
    onAiState: syncAiSubControls
  });

  function syncFocusUI() {
    const f = stage.getFocusState();
    for (const b of $$('[data-focus-min]')) {
      b.setAttribute('aria-pressed', String(Number(b.dataset.focusMin) === f.minutes));
    }
    focusToggleBtn.textContent = !f.running ? '开始专注' : (f.paused ? '继续专注' : '暂停专注');
  }

  function syncAiSubControls() {
    const st = stage.getAiState();
    for (const b of $$('[data-ai-mode]')) {
      b.setAttribute('aria-pressed', String(b.dataset.aiMode === st.mode));
    }
    if (st.mode === 'bubble') {
      aiSubHost.innerHTML = st.bubbleStage === 'ask'
        ? `<button type="button" data-ai-act="confirm" aria-pressed="true">点气泡回复：继续执行</button>`
        : `<button type="button" data-ai-act="reset">再看一次气泡拍板</button>`;
    } else if (st.mode === 'agent') {
      aiSubHost.innerHTML = [
        ['codex', 'Codex（小学霸）'],
        ['claude', 'Claude（航海家）'],
        ['pointer', 'Codex 宠物鼠标']
      ].map(([k, label]) =>
        `<button type="button" data-ai-agent="${k}" aria-pressed="${st.agent === k}">${label}</button>`
      ).join('');
    } else {
      aiSubHost.innerHTML = [
        ['cn', '拼 · 中文（挥爪）'],
        ['en', 'ABC · EN（歪头）']
      ].map(([k, label]) =>
        `<button type="button" data-ai-ime="${k}" aria-pressed="${(k === 'cn') === st.imeCN}">${label}</button>`
      ).join('');
    }
  }

  // OS-aware download buttons on Step 10
  function setupDownloads() {
    const platform = navigator.userAgentData?.platform || navigator.platform;
    if (!/^Win/i.test(platform)) return;
    const dlPrimary = $('#dl-primary');
    const dlAlt = $('#dl-alt');
    dlPrimary.href = 'https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Setup.exe';
    dlPrimary.innerHTML = '下载 Windows 预览版 4 <span aria-hidden="true">↓</span>';
    dlAlt.href = 'https://github.com/codephage2020/Pawside/releases/download/v1.0.0-preview.3/Pawside-macOS-arm64.dmg';
    dlAlt.textContent = 'Mac 预览版 3 ↓';
  }

  save.addEventListener('click', async () => {
    const request = revision;
    const text = caption(), outfit = E.starterLooks[look];
    save.disabled = true;
    setNotice('正在制作动图…');
    try {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 360;
      const ctx = canvas.getContext('2d', { willReadFrequently: true });
      const gif = await window.PawGIF(360, 360, wave.length, 16, index => {
        drawSticker(ctx, wave[index], outfit, text);
        return ctx.getImageData(0, 0, 360, 360).data;
      });
      if (request !== revision) return;
      E.downloadBlob(gif, '爪爪-饭团.gif');
      setNotice('动图已生成，可以在下载列表里找到它。');
    } catch {
      if (request === revision) setNotice('动图导出失败，请再试一次。');
    } finally {
      if (request === revision) save.disabled = false;
    }
  });

  function navigate() {
    const rawHash = location.hash.slice(1);
    if (rawHash === 'make') {
      $('#guide').focus({ preventScroll: true });
      return;
    }
    const normalized = HASH_ALIASES[rawHash] || rawHash;
    const step = Math.max(0, scenes.indexOf(normalized));
    scene = scenes[step];
    revision++;
    clearTimeout(timer);
    setNotice('');

    const isStage = STAGE_SCENES.has(scene);
    hero.classList.toggle('playing', step > 0);
    hero.classList.toggle('stage-mode', isStage && scene !== 'finish');
    hero.classList.toggle('finish-mode', scene === 'finish');

    $('.journey').hidden = !step;
    for (const panel of $$('[data-scene]')) panel.hidden = panel.dataset.scene !== scene;

    $('#count').textContent = `${step} / ${STEPS.length}`;
    $('#back').href = '#' + scenes[Math.max(0, step - 1)];
    stepDots.forEach((dot, idx) => {
      const n = idx + 1;
      dot.classList.toggle('done', n < step);
      if (n === step) dot.setAttribute('aria-current', 'step');
      else dot.removeAttribute('aria-current');
    });

    pet.hidden = scene === 'sticker' || isStage;
    preview.hidden = scene !== 'sticker';
    stageCanvas.hidden = !isStage;
    bubble.hidden = !step || scene === 'sticker' || isStage;
    bubble.textContent = caption();

    if (isStage) {
      stage.enter(scene);
      if (scene === 'focus') syncFocusUI();
      if (scene === 'ai') syncAiSubControls();
      if (scene === 'squad') {
        [0, 1, 2].forEach(id => E.loadBase(id, 0));
        drawSquadAvatars();
      }
    } else {
      stage.leave();
      if (scene === 'sticker') prepareSticker();
      else animate(step ? wave : [3]);
    }

    if (step) $('.journey [data-scene]:not([hidden]) h2')?.focus({ preventScroll: true });
    if (rawHash === 'home') $('#start').focus({ preventScroll: true });
    if (step || rawHash === 'home') window.scrollTo(0, 0);
  }

  // Step 0 & 1–2 interactions
  $('#start').href = '#say';
  pet.addEventListener('click', () => {
    if (scene === 'home') location.hash = 'say';
    else animate(wave);
  });
  message.addEventListener('input', typeAlong);
  for (const phrase of $$('.phrases button')) {
    phrase.addEventListener('click', () => {
      message.value = phrase.textContent;
      typeAlong();
    });
  }
  $('form').addEventListener('submit', event => {
    event.preventDefault();
    location.hash = 'dress';
  });
  for (const button of looks) {
    button.addEventListener('click', () => {
      selectLook(button.dataset.look);
      animate([0, 1, 0, 2, 3]);
    });
  }

  // Step 4: Play toys
  for (const btn of $$('[data-toy]')) {
    btn.addEventListener('click', () => {
      for (const b of $$('[data-toy]')) b.classList.toggle('active', b === btn);
      stage.triggerToy(btn.dataset.toy);
    });
  }

  // Step 5: Focus
  for (const btn of $$('[data-focus-min]')) {
    btn.addEventListener('click', () => stage.setFocusMinutes(Number(btn.dataset.focusMin)));
  }
  focusToggleBtn.addEventListener('click', () => stage.toggleFocus());
  $('#focus-celebrate').addEventListener('click', () => stage.celebrateFocus());

  // Step 6: Squad & shift
  for (const btn of $$('[data-roster]')) {
    btn.addEventListener('click', () => {
      for (const b of $$('[data-roster]')) b.setAttribute('aria-pressed', String(b === btn));
      stage.setRoster(Number(btn.dataset.roster));
      setNotice('');
    });
  }
  $('#trigger-shift').addEventListener('click', () => stage.triggerShift());

  // Step 7: Cursors
  for (const btn of $$('[data-cpet]')) {
    btn.addEventListener('click', () => {
      for (const b of $$('[data-cpet]')) b.setAttribute('aria-pressed', String(b === btn));
      stage.setCursorPet(btn.dataset.cpet);
    });
  }
  for (const btn of $$('[data-crole]')) {
    btn.addEventListener('click', () => stage.selectCursorRole(btn.dataset.crole));
  }

  // Step 8: AI bridge
  for (const btn of $$('[data-ai-mode]')) {
    btn.addEventListener('click', () => stage.setAiMode(btn.dataset.aiMode));
  }
  aiSubHost.addEventListener('click', e => {
    const btn = e.target.closest('button');
    if (!btn) return;
    if (btn.dataset.aiAct === 'confirm') stage.confirmAiBubble();
    else if (btn.dataset.aiAct === 'reset') stage.resetAiBubble();
    else if (btn.dataset.aiAgent) stage.setAiAgent(btn.dataset.aiAgent);
    else if (btn.dataset.aiIme) stage.setImeCN(btn.dataset.aiIme === 'cn');
  });

  // Step 9: Embed actions & copy snippet
  for (const btn of $$('[data-embed-act]')) {
    btn.addEventListener('click', () => {
      for (const b of $$('[data-embed-act]')) b.setAttribute('aria-pressed', String(b === btn));
      stage.triggerEmbedAction(btn.dataset.embedAct);
    });
  }
  $('#copy-embed').addEventListener('click', async () => {
    const code = $('#embed-code').textContent;
    try {
      await navigator.clipboard.writeText(code);
      setNotice('嵌入代码已复制，贴进网页的 </body> 前就能用。');
    } catch {
      setNotice('复制失败，请手动选中代码复制。');
    }
  });

  // Keyboard navigation while in guided tour
  document.addEventListener('keydown', e => {
    const idx = scenes.indexOf(scene);
    if (idx <= 0) return;
    if (e.target.closest('input, textarea, select, [contenteditable]')) return;
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === 'ArrowRight' && idx < scenes.length - 1) location.hash = scenes[idx + 1];
    else if (e.key === 'ArrowLeft' && idx > 1) location.hash = scenes[idx - 1];
  });

  E.onArtChanged(paint);
  E.loadBase(fan, 0).catch(() => { setNotice('饭团的照片加载失败，请刷新重试。'); });
  document.addEventListener('visibilitychange', () => {
    if (scene === 'sticker' && !save.disabled) playSticker();
  });
  setupDownloads();
  window.addEventListener('hashchange', navigate);
  navigate();
})();
