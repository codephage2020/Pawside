'use strict';

(() => {
  const E = window.PawEngine;
  if (!E) return;
  const $ = selector => document.querySelector(selector);
  const hero = $('.hero');
  const pet = $('.pet');
  const portrait = $('.pet canvas').getContext('2d');
  const message = $('#message');
  const bubble = $('.bubble');
  const looks = [...document.querySelectorAll('[data-look]')];
  const preview = $('#sticker-preview');
  const save = $('#save');
  const notice = $('#notice');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const scenes = ['home', 'say', 'dress', 'sticker'];
  const fan = 2;
  const wave = [3, 2, 3, 2, 0, 1, 0, 2, 3];
  const caption = () => message.value.trim() || message.placeholder;
  let scene = 'home';
  let look = 'plain';
  let timer, frame = 3, revision = 0;

  function drawPet(ctx, pose, outfit) {
    const size = ctx.canvas.width;
    ctx.clearRect(0, 0, size, size);
    E.drawDressed(ctx, fan, pose, size / 2, size * 302 / 320, size, 1, outfit);
  }

  function paint() {
    if (!E.IMG.fan) return;
    pet.classList.add('ready');
    drawPet(portrait, frame, E.starterLooks[look]);
    if (scene === 'dress') {
      for (const button of looks) {
        drawPet(button.querySelector('canvas').getContext('2d'), 0, E.starterLooks[button.dataset.look]);
      }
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
    // Only the outfit travels to the playground. The caption stays in this page.
    for (const link of document.querySelectorAll('[data-play]')) {
      link.href = './try.html?fantuan=' + look + '#meadow';
    }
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
      if (request === revision) notice.textContent = '图片加载失败，请返回上一步再试。';
    }
  }

  save.addEventListener('click', async () => {
    const request = revision;
    const text = caption(), outfit = E.starterLooks[look];
    save.disabled = true;
    notice.textContent = '正在制作动图…';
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
      notice.textContent = '动图已生成，可以在下载列表里找到它。';
    } catch {
      if (request === revision) notice.textContent = '动图导出失败，请再试一次。';
    } finally {
      if (request === revision) save.disabled = false;
    }
  });

  function navigate() {
    const hash = location.hash.slice(1);
    if (hash === 'make') {
      $('#guide').focus({ preventScroll: true });
      return;
    }
    const step = Math.max(0, scenes.indexOf(hash));
    scene = scenes[step];
    revision++;
    clearTimeout(timer);
    notice.textContent = '';
    hero.classList.toggle('playing', step > 0);
    $('.journey').hidden = !step;
    for (const panel of document.querySelectorAll('[data-scene]')) panel.hidden = panel.dataset.scene !== scene;
    $('#count').textContent = step + ' / ' + (scenes.length - 1);
    $('progress').value = step;
    $('#back').href = '#' + scenes[Math.max(0, step - 1)];
    pet.hidden = scene === 'sticker';
    preview.hidden = !pet.hidden;
    bubble.hidden = !step || pet.hidden;
    bubble.textContent = caption();
    if (scene === 'sticker') prepareSticker();
    else animate(step ? wave : [3]);
    if (step) $('.journey [data-scene]:not([hidden]) h2').focus({ preventScroll: true });
    if (hash === 'home') $('#start').focus({ preventScroll: true });
    if (step || hash === 'home') window.scrollTo(0, 0);
  }

  $('#start').href = '#say';
  pet.addEventListener('click', () => {
    if (scene === 'home') location.hash = 'say';
    else animate(wave);
  });
  message.addEventListener('input', typeAlong);
  for (const phrase of document.querySelectorAll('.phrases button')) {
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
  E.onArtChanged(paint);
  E.loadBase(fan, 0).catch(() => { notice.textContent = '饭团的照片加载失败，请刷新重试。'; });
  document.addEventListener('visibilitychange', () => {
    if (scene === 'sticker' && !save.disabled) playSticker();
  });
  window.addEventListener('hashchange', navigate);
  navigate();
})();
