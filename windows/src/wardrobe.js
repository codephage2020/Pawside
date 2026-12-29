(() => {
  'use strict';

  // IDs match the garment atlases. A look is [outfit, neck, eyewear, hat].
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
    ['软萌小熊', [2, 11, 0, 22]], ['学院小学霸', [7, 10, 14, 0]],
    ['法式小画家', [1, 9, 0, 18]], ['夏日航海家', [3, 12, 0, 20]],
    ['街头酷盖', [4, 11, 15, 0]], ['皇家小殿下', [6, 13, 0, 21]],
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
    ['眼镜', 'glasses', 2], ['颈饰', 'medal', 1], ['收藏', 'heart']
  ];
  const poses = [
    ['待机', 'paw', [0, 1], 0], ['奔跑', 'wind', [16, 17, 18, 19], 105],
    ['拍爪', 'hand', [0, 2, 3, 3, 2, 0, 0, 0], 155],
    ['打字', 'keyboard', [8, 9], 145], ['睡觉', 'moon', [10, 11, 11, 11, 11], 620]
  ];
  const storageKey = 'paw.wardrobe.v1';
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const history = [[], [], []];
  const same = (a, b) => a.every((v, i) => v === b[i]);
  const describe = look => look.filter(Boolean).map(id => pieces[id][0]).join(' · ');
  const isLook = a => Array.isArray(a) && a.length === 4 && a.some(Boolean) &&
    a.every((v, i) => v === 0 || (Number.isInteger(v) && v >= slots[i][0] && v <= slots[i][1]));

  let points = 0, favorites = [[], [], []];
  try {
    const data = JSON.parse(localStorage.getItem(storageKey));
    if (Number.isSafeInteger(data?.points) && data.points >= 0) points = data.points;
    favorites = favorites.map((_, i) => Array.isArray(data?.favorites?.[i]) ? data.favorites[i].filter(isLook) : []);
  } catch { /* Storage can be unavailable in a temporary WebView profile. */ }

  function persist() {
    try { localStorage.setItem(storageKey, JSON.stringify({ points, favorites })); }
    catch { showToast('本次收藏和时尚值仅在当前窗口保留'); }
  }

  let root, mirror, list, observer;
  let active = false, pet = 0, category = 0, pose = 0, night = false, catalogState;
  let theme = 0, runway = null, poseStart = 0, saving = false;
  let frame = 0, timer = 0, thumbnailsDirty = false;
  let tiles = [];
  const find = selector => root.querySelector(selector);
  const control = action => find('[data-wd="' + action + '"]');
  const tool = (action, glyph, label) =>
    '<button type="button" class="icon-btn" data-wd="' + action + '" data-tip="' + label +
    '" aria-label="' + label + '">' + icon(glyph, 18) + '</button>';

  function hint(element, text) {
    element.dataset.tip = text;
    element.setAttribute('aria-label', text);
  }

  function select(element, on) {
    element.classList.toggle('selected', on);
    element.setAttribute('aria-pressed', String(on));
  }

  function mount() {
    root = document.getElementById('wardrobe-studio');
    root.innerHTML = `
      <section class="wd-left" aria-label="试衣镜">
        <div class="wd-scene">
          <canvas class="wd-mirror" role="img"></canvas>
          <div class="wd-top">
            <span class="wd-summary glass" hidden></span>
            <div class="wd-result glass" hidden>
              <strong></strong><span role="status"></span>${tool('close', 'x', '关闭走秀评分')}
            </div>
            <div class="wd-tools glass">
              ${tool('picture', 'camera', '另存定妆照')}${tool('sky', 'sun', '切换到星夜')}
            </div>
          </div>
          <div class="wd-poses glass" role="group" aria-label="试穿动作">
            ${poses.map(([label, glyph], i) => tool('pose' + i, glyph, label)).join('')}
          </div>
        </div>
        <div class="wd-footer">
          <div class="wd-tools glass">
            ${tool('heart', 'heart', '收藏穿搭')}${tool('undo', 'undo', '撤销换装')}
            ${tool('dice', 'dice', '随机换装')}${tool('clear', 'hanger', '脱下全部穿搭')}
          </div>
          <span class="wd-sync">${icon('check', 15)}已同步</span>
          <button type="button" class="wd-join glass" data-wd="join">${icon('paw', 16)}上桌面</button>
        </div>
      </section>
      <section class="wd-catalog panel" aria-label="衣橱">
        <div class="wd-theme">
          ${icon('sparkles', 20)}
          <div class="wd-goal"><strong></strong><span></span></div>
          ${tool('theme', 'refresh', '换个走秀主题')}
          <button type="button" class="primary wd-run" data-wd="run">${icon('walk', 17)}<span>走秀</span></button>
        </div>
        <div class="wd-categories well" role="group" aria-label="换装分类">
          ${categories.map(([label, glyph], i) => tool('cat' + i, glyph, label)).join('')}
        </div>
        <div class="wd-tiles" role="group"></div>
        <button type="button" class="wd-switch" data-wd="glasses" role="switch"
                aria-label="专注时自动戴眼镜" data-tip="专注时自动戴眼镜">
          ${icon('glasses', 19)}专注时自动戴眼镜<span aria-hidden="true"></span>
        </button>
      </section>`;
    mirror = find('.wd-mirror');
    list = find('.wd-tiles');
    root.addEventListener('click', handleClick);
    list.addEventListener('scroll', () => queuePaint(true), { passive: true });
    observer = new ResizeObserver(() => queuePaint(true));
  }

  function updateScore() {
    const badge = document.getElementById('wardrobe-score');
    if (!badge) return;
    badge.innerHTML = icon('star', 16) + '<span>' + points + '</span>';
    hint(badge, '时尚值 ' + points + ' · 通过走秀积累');
  }

  function updateControls() {
    const look = getLook(pet);
    const isEmpty = same(look, empty);
    const liked = favorites[pet].some(candidate => same(candidate, look));
    control('heart').disabled = control('clear').disabled = isEmpty;
    control('undo').disabled = !history[pet].length;
    control('picture').disabled = saving;
    select(control('heart'), liked);
    hint(control('heart'), liked ? '取消收藏' : '收藏穿搭');
    control('sky').innerHTML = icon(night ? 'moon' : 'sun', 18);
    hint(control('sky'), night ? '切换到阳光' : '切换到星夜');
    find('.wd-scene').classList.toggle('wd-night', night);
    const summary = find('.wd-summary');
    summary.hidden = isEmpty || !find('.wd-result').hidden;
    summary.textContent = describe(look);
    summary.dataset.tip = summary.textContent;
    mirror.setAttribute('aria-label', PETS[pet].name + ' · ' + (describe(look) || '原样'));
    const onDesktop = activePetIds().includes(pet);
    find('.wd-sync').hidden = !onDesktop;
    control('join').hidden = onDesktop;
    hint(control('join'), '让' + PETS[pet].name + '穿着这身加入桌面小队');
    const [title, main, second] = themes[theme];
    find('.wd-goal strong').textContent = title;
    find('.wd-goal span').textContent = styles[main] + ' · ' + styles[second];
    control('run').disabled = !!runway;
    control('run').querySelector('span').textContent = runway ? '走秀中' : '走秀';
    hint(control('run'), '按「' + title + '」走秀并评分');
    poses.forEach((_, i) => select(control('pose' + i), i === pose));
    categories.forEach((_, i) => select(control('cat' + i), i === category));
    control('cat6').disabled = !favorites[pet].length;
    hint(control('cat6'), favorites[pet].length ? '收藏' : '点试衣镜下方的爱心收藏穿搭');
    control('glasses').setAttribute('aria-checked', String(!!appState.autoGlasses));
  }

  function catalog() {
    const current = getLook(pet);
    if (category === 1) {
      const ids = activePetIds();
      return squads.map(([name, looks]) => ({
        name, ids, looks, selected: ids.every((id, i) => same(getLook(id), looks[i])),
        label: name + ' · 给桌面上的 ' + ids.length + ' 只伙伴一起换装'
      }));
    }
    const item = (name, look, label) => ({
      name, ids: [pet], looks: [look], selected: same(look, current),
      label: label || (name && name !== describe(look) ? name + ' · ' : '') + describe(look)
    });
    if (category === 0) return presets.map(([name, look]) => item(name, look));
    if (category === 6) return favorites[pet].map(look => {
      const preset = presets.find(([, p]) => same(look, p));
      return item(preset?.[0] || (look.filter(Boolean).length === 1 ? describe(look) : ''), look);
    });
    const slot = categories[category][2];
    const [first, last] = slots[slot];
    return Array.from({ length: last - first + 1 }, (_, i) => {
      const id = first + i;
      const look = current.slice();
      look[slot] = id;
      const [name, primary, secondary] = pieces[id];
      return item(name, look, name + ' · ' + styles[primary] + ' · ' + styles[secondary] +
        (current[slot] === id ? ' · 再点一次脱下' : ''));
    });
  }

  function currentCatalogState() {
    const ids = category === 1 ? activePetIds() : [pet];
    return appState.rosterMask + '/' + ids.map(id => getLook(id).join(',')).join('/');
  }

  function updateCatalog(reset = false) {
    if (category === 6 && !favorites[pet].length) category = 0;
    catalogState = currentCatalogState();
    updateControls();
    const focused = list.contains(document.activeElement) ? document.activeElement.dataset.wd : null;
    const top = reset ? 0 : list.scrollTop;
    list.classList.toggle('wd-team', category === 1);
    list.setAttribute('aria-label', categories[category][0]);
    tiles = catalog();
    list.replaceChildren(...tiles.map((tile, index) => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'wd-tile';
      button.dataset.wd = 'tile' + index;
      hint(button, tile.label);
      select(button, tile.selected);
      const caption = tile.name || categories.filter(([, , slot]) => tile.looks[0][slot])
        .map(([, glyph]) => icon(glyph, 13)).join('');
      const removable = tile.selected && categories[category][2] != null;
      button.innerHTML = '<canvas aria-hidden="true"></canvas><span class="wd-caption">' + caption + '</span>' +
        (tile.selected ? '<span class="wd-check">' + icon('check', 11) +
          (removable ? icon('x', 11) : '') + '</span>' : '');
      tile.canvas = button.querySelector('canvas');
      return button;
    }));
    list.scrollTop = top;
    if (reset && category === 6) {
      const worn = list.querySelector('.selected');
      if (worn) list.scrollTop = Math.max(0, worn.offsetTop + worn.offsetHeight + 3 - list.clientHeight);
    }
    if (focused) (control(focused) || control('cat' + category)).focus({ preventScroll: true });
    queuePaint(true);
  }

  function apply(id, look, remember = true) {
    const previous = getLook(id);
    if (same(previous, look)) return;
    if (remember) {
      history[id].push(previous.slice());
      if (history[id].length > 32) history[id].shift();
    }
    setLook(id, look.slice());
  }

  function changeLook(look, remember) {
    stopRunway();
    apply(pet, look, remember);
    updateCatalog();
  }

  function choose(tile) {
    if (category === 1) {
      stopRunway();
      tile.ids.forEach((id, i) => apply(id, tile.looks[i]));
      showToast(tile.ids.length + ' 只伙伴已换上「' + tile.name + '」');
      updateCatalog();
      return;
    }
    const next = tile.looks[0].slice();
    const slot = categories[category][2];
    if (tile.selected && slot != null) next[slot] = 0;
    changeLook(next);
  }

  function toggleFavorite() {
    const look = getLook(pet);
    if (same(look, empty)) return;
    const saved = favorites[pet];
    const index = saved.findIndex(candidate => same(candidate, look));
    if (index === -1) saved.unshift(look.slice());
    else saved.splice(index, 1);
    persist();
    updateCatalog();
  }

  function stopRunway() {
    if (runway) pose = 0;
    runway = null;
    find('.wd-result').hidden = true;
  }

  function finishRunway() {
    const ids = runway.look.filter(Boolean);
    const [, main, second] = themes[theme];
    const tags = ids.flatMap(id => pieces[id].slice(1));
    const raw = tags.reduce((score, tag) => score + (tag === main ? 14 : tag === second ? 7 : 0), 56);
    const score = ids.length ? Math.min(100, raw + 4 * Math.min(ids.length, 3)) : 58;
    const [grade, reward] = score >= 95 ? ['S+', 35] : score >= 85 ? ['S', 25] :
      score >= 74 ? ['A', 15] : ['B', ids.length ? 10 : 5];
    points += reward;
    persist();
    updateScore();
    runway = null;
    pose = 0;
    const result = find('.wd-result');
    result.hidden = false;
    result.querySelector('strong').textContent = grade;
    result.querySelector('span').textContent = score + ' 分 · +' + reward + ' 时尚值';
    updateControls();
  }

  function context(canvas, width, height) {
    const ratio = window.devicePixelRatio || 1;
    const w = Math.round(width * ratio), h = Math.round(height * ratio);
    if (canvas.width !== w) canvas.width = w;
    if (canvas.height !== h) canvas.height = h;
    const ctx = canvas.getContext('2d');
    ctx.setTransform(w / width, 0, 0, h / height, 0, 0);
    ctx.imageSmoothingQuality = 'high';
    ctx.clearRect(0, 0, width, height);
    return ctx;
  }

  function drawTiles() {
    const height = list.clientHeight;
    list.classList.toggle('wd-tall', height >= 454 && height > list.clientWidth * 1.1);
    const top = list.scrollTop;
    for (const { canvas, ids, looks } of tiles) {
      const tile = canvas.parentElement;
      if (tile.offsetTop > top + height || tile.offsetTop + tile.offsetHeight < top) continue;
      const w = canvas.clientWidth, h = canvas.clientHeight;
      if (!w || !h) continue;
      const ctx = context(canvas, w, h);
      const size = Math.min(h * 1.03, w / ids.length * 1.39);
      const foot = (h + size * 0.94) / 2;
      ids.forEach((id, i) => {
        drawDressed(ctx, id, 0, w * (i + 0.5) / ids.length, foot, size, 1, looks[i]);
      });
    }
  }

  function drawScene(ctx, w, h, id, look, dusk, cell, offset = 0, facing = 1, portrait = false) {
    drawSkyBackground(ctx, w, h, dusk);
    const moving = (cell >= 4 && cell <= 7) || (cell >= 16 && cell <= 19);
    const size = Math.min(h * (portrait ? 0.74 : moving ? 0.65 : 0.57), w * 0.72);
    const x = w / 2 + Math.min(w * 0.17, (w - size) / 2) * offset;
    const foot = h * (portrait ? 0.83 : 0.72);
    ctx.save();
    ctx.translate(x, foot);
    ctx.scale(size * (moving || cell === 11 ? 0.44 : 0.31), size * 0.045);
    const shade = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
    shade.addColorStop(0, 'rgba(29,23,16,.32)');
    shade.addColorStop(1, 'rgba(29,23,16,0)');
    ctx.fillStyle = shade;
    ctx.fillRect(-1, -1, 2, 2);
    ctx.restore();
    drawDressed(ctx, id, cell, x, foot, size, facing, look);
  }

  // Wake on a pose change or at the next sprite boundary. Idle holds a still
  // frame between blinks, and a hidden page has no outstanding frame timer.
  function paint(now) {
    frame = 0;
    clearTimeout(timer);
    if (!active || document.hidden) return;
    const w = mirror.clientWidth, h = mirror.clientHeight;
    if (!w || !h) return;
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
        const angle = elapsed / 1700 * Math.PI * 2;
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
      delay = duration - elapsed % duration;
    }
    drawScene(context(mirror, w, h), w, h, pet, getLook(pet), +night, cell, offset, facing);
    if (delay > 0) timer = setTimeout(() => queuePaint(), Math.max(12, delay));
  }

  function queuePaint(alsoTiles = false) {
    if (!active || document.hidden) return;
    thumbnailsDirty ||= alsoTiles;
    if (!frame) frame = requestAnimationFrame(paint);
  }

  function pause() {
    clearTimeout(timer);
    cancelAnimationFrame(frame);
    frame = 0;
    stopRunway();
  }

  async function takePhoto() {
    if (saving) return;
    saving = true;
    control('picture').disabled = true;
    const id = pet, look = getLook(pet).slice(), dusk = +night;
    try {
      await ensurePetArt(id, look);
      if (!active || pet !== id) return;
      const photo = document.createElement('canvas');
      photo.width = 1200;
      photo.height = 960;
      drawScene(photo.getContext('2d'), photo.width, photo.height, id, look, dusk, 0, 0, 1, true);
      const blob = await new Promise(resolve => photo.toBlob(resolve, 'image/jpeg', 0.95));
      if (!blob) throw new Error('定妆照生成失败');
      if (active && pet === id && await deliverSticker(blob, 'save')) showToast('定妆照已保存');
    } catch (error) {
      showToast(error.message || '定妆照保存失败');
    } finally {
      saving = false;
      control('picture').disabled = false;
    }
  }

  function handleClick(event) {
    const button = event.target.closest('button[data-wd]');
    if (!active || !button || button.disabled) return;
    const action = button.dataset.wd;
    if (action.startsWith('tile')) return choose(tiles[+action.slice(4)]);
    if (action.startsWith('cat')) {
      category = +action.slice(3);
      return updateCatalog(true);
    }
    if (action.startsWith('pose')) {
      stopRunway();
      pose = +action.slice(4);
      poseStart = performance.now();
    } else switch (action) {
      case 'picture': return takePhoto();
      case 'sky': night = !night; break;
      case 'heart': return toggleFavorite();
      case 'join': return send({ cmd: 'setRosterMask', value: appState.rosterMask | (1 << pet) });
      case 'clear': return changeLook(empty);
      case 'undo': return changeLook(history[pet].pop(), false);
      case 'dice': return changeLook(slots.map(([first, last], i) =>
        (i === 2 || i === 3) && Math.random() < 0.5 ? 0 : first + Math.floor(Math.random() * (last - first + 1))));
      case 'glasses': return send({ cmd: 'toggleOption', name: 'autoGlasses' });
      case 'theme':
        stopRunway();
        theme = (theme + 1) % themes.length;
        break;
      case 'close': stopRunway(); break;
      case 'run':
        stopRunway();
        pose = 1;
        poseStart = performance.now();
        runway = { start: poseStart, look: getLook(pet).slice() };
        break;
    }
    updateControls();
    queuePaint();
  }

  function visibilityChanged() {
    if (document.hidden) pause();
    else {
      updateControls();
      queuePaint(true);
    }
  }

  function render(id) {
    if (!root) mount();
    if (!active) {
      const today = new Date();
      const year = today.getFullYear();
      const ordinal = (Date.UTC(year, today.getMonth(), today.getDate()) - Date.UTC(year, 0, 0)) / 86400000;
      theme = ordinal % themes.length;
      night = isNightNow();
      observer.observe(root);
      document.addEventListener('visibilitychange', visibilityChanged);
      reduced.addEventListener('change', refresh);
    }
    active = true;
    pet = id;
    stopRunway();
    pose = 0;
    poseStart = performance.now();
    updateScore();
    updateCatalog(true);
  }

  function leave() {
    if (!active) return;
    active = false;
    pause();
    observer.disconnect();
    document.removeEventListener('visibilitychange', visibilityChanged);
    reduced.removeEventListener('change', refresh);
  }

  function refresh() {
    if (!active) return;
    // Native loading may have restored the previous outfit after a failed change.
    if (catalogState !== currentCatalogState()) {
      if (runway && !same(runway.look, getLook(pet))) stopRunway();
      return updateCatalog();
    }
    control('glasses').setAttribute('aria-checked', String(!!appState.autoGlasses));
    queuePaint(true);
  }

  window.PawWardrobe = { render, leave, refresh };
})();
