(() => {
  'use strict';

  const $ = (selector, scope = document) => scope.querySelector(selector);
  const $$ = (selector, scope = document) => [...scope.querySelectorAll(selector)];
  const root = document.documentElement;
  const playground = document.getElementById('playground');
  if (!playground) return;

  const PETS = { bai: '小白', liu: '66', fan: '饭团' };
  const PET_IDS = ['bai', 'liu', 'fan'];
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const isWindows = /^Win/i.test(navigator.userAgentData?.platform || navigator.platform);
  const clamp = (value, min, max) => Math.min(max, Math.max(min, value));
  const soundApi = () => window.PawsideSound;

  function setFrame(el, frame) {
    const hunt = frame >= 24;
    const n = hunt ? frame - 24 : frame;
    el.style.backgroundImage = hunt ? 'var(--hunt)' : 'var(--portrait)';
    el.style.backgroundPosition = `${(n % 4) * 33.3333}% ${Math.floor(n / 4) * 50}%`;
  }

  let playCount = 0;
  function addPlay(count = 1) {
    playCount += count;
    updateStats();
  }

  /* ---------------------------------------------------------------- Tabs */

  const tabButtons = $$('[role="tab"]', playground);
  const tabPanels = $$('[role="tabpanel"]', playground);
  let currentTab = 'meadow';

  function leaveMeadow() {
    stopModeLoops();
    clearInterval(meadow.airTimer);
    meadow.airTimer = 0;
    ballLoopStopIfHidden();
    clearTypingTimer();
    meadow.typing = false;
    refreshPets();
  }

  function activateTab(id, focus = false) {
    if (!tabPanels.some(panel => panel.id === 'panel-' + id)) return;
    if (currentTab === 'meadow' && id !== 'meadow') leaveMeadow();
    currentTab = id;
    tabButtons.forEach(tab => {
      const active = tab.dataset.tab === id;
      tab.setAttribute('aria-selected', String(active));
      tab.tabIndex = active ? 0 : -1;
      if (active && focus) tab.focus();
    });
    tabPanels.forEach(panel => { panel.hidden = panel.id !== 'panel-' + id; });
    if (id === 'meadow') meadowVisible();
    if (id === 'sticker') drawSticker();
    if (id === 'focus') renderFocus();
    if (id === 'wardrobe') renderWardrobe(false);
    if (id === 'cursor' && cursorHidden) showCursorAt(pad.clientWidth / 2, pad.clientHeight / 2);
  }

  tabButtons.forEach(tab => {
    tab.addEventListener('click', () => activateTab(tab.dataset.tab));
    tab.addEventListener('keydown', event => {
      const index = tabButtons.indexOf(tab);
      let next = -1;
      if (event.key === 'ArrowRight') next = (index + 1) % tabButtons.length;
      else if (event.key === 'ArrowLeft') next = (index - 1 + tabButtons.length) % tabButtons.length;
      else if (event.key === 'Home') next = 0;
      else if (event.key === 'End') next = tabButtons.length - 1;
      if (next < 0) return;
      event.preventDefault();
      activateTab(tabButtons[next].dataset.tab, true);
    });
  });

  /* -------------------------------------------------------------- Meadow */

  const scene = $('#pg-scene');
  const field = $('#pg-field');
  const fx = $('#pg-fx');
  const hint = $('#pg-hint');
  const status = $('#pg-status');
  const petButtons = $$('.pg-pet', field);
  const rosterButtons = $$('[data-roster]', scene);
  const playButtons = $$('[data-play]', playground);
  const typingInput = $('#pg-typing');
  const feather = $('#pg-feather');
  const ballEl = $('#pg-ball');
  const meadow = {
    mode: 'free',
    roster: 'all',
    typing: false,
    typingTick: 0,
    typingIdle: 0,
    typingTimer: 0,
    modeTimer: 0,
    busy: new Map(),
    consoleVisible: true,
    airTimer: 0,
    airTick: 0
  };
  const ball = {
    x: 0, y: 0, vx: 0, vy: 0, size: 44,
    moving: false, loop: false, paused: false, last: 0,
    drag: null
  };

  function meadowActive() {
    return currentTab === 'meadow' && meadow.consoleVisible && !document.hidden;
  }
  function visiblePets() {
    return petButtons.filter(pet => !pet.hidden);
  }
  function petIndex(pet) {
    return PET_IDS.indexOf(pet.dataset.pet);
  }
  function baseFrame(pet) {
    const i = petIndex(pet);
    if (meadow.typing) return 8 + ((meadow.typingTick + i) % 2);
    if (meadow.mode === 'rest') return 11;
    if (meadow.mode === 'ball' || meadow.mode === 'feather') return 33;
    if (meadow.mode === 'bubbles') return i === 1 ? 2 : 0;
    return 0;
  }
  function refreshPets() {
    petButtons.forEach(pet => {
      if (meadow.busy.has(pet)) return;
      setFrame($('.pg-portrait', pet), baseFrame(pet));
    });
  }
  function brief(pet, frame, duration = 900) {
    clearTimeout(meadow.busy.get(pet));
    setFrame($('.pg-portrait', pet), frame);
    meadow.busy.set(pet, setTimeout(() => {
      meadow.busy.delete(pet);
      setFrame($('.pg-portrait', pet), baseFrame(pet));
    }, duration));
  }
  function spawnFx(className, text, left, top, options = {}) {
    const item = document.createElement('span');
    item.className = className;
    if (text) item.textContent = text;
    item.style.left = left + 'px';
    item.style.top = top + 'px';
    Object.entries(options).forEach(([key, value]) => item.style.setProperty(key, value));
    item.addEventListener('animationend', () => item.remove(), { once: true });
    fx.append(item);
    setTimeout(() => item.remove(), 2200);
    return item;
  }
  function heartAt(pet, count = 1) {
    const i = petIndex(pet);
    for (let n = 0; n < count; n++) {
      spawnFx('pg-heart', '♥',
        pet.offsetLeft + pet.offsetWidth * (i === 1 ? 0.3 : 0.72) + (n * 14 - 7),
        pet.offsetTop + pet.offsetHeight * 0.18 - n * 8);
    }
  }
  function sparkAt(left, top) {
    for (let n = 0; n < 4; n++) {
      spawnFx('pg-spark', '✦', left + (Math.random() * 36 - 18), top + (Math.random() * 30 - 15), {
        '--dx': (Math.random() * 40 - 20) + 'px',
        '--dy': (-22 - Math.random() * 26) + 'px'
      });
    }
  }
  function defaultHint() {
    if (meadow.mode === 'rest') return '伙伴们睡着了，点点它们可以叫醒';
    if (meadow.mode === 'bubbles') return '泡泡飘起来了，点点伙伴也有回应';
    if (meadow.mode === 'feather') return '移动鼠标或拖动羽毛，点一下让它们扑过去';
    if (meadow.mode === 'ball') return '拖住网球甩出去，或点一下抛球';
    return '点伙伴打招呼，或者选一个玩具一起玩';
  }
  function greet(pet, all = false) {
    const sleeping = meadow.mode === 'rest' && !meadow.typing;
    brief(pet, sleeping ? 10 : 3, 1150);
    if (!all) soundApi()?.play(pet.dataset.pet);
    heartAt(pet, all ? 1 : 2);
    const name = PETS[pet.dataset.pet];
    status.textContent = sleeping ? `${name}睁开了眼睛` : `${name}向你挥了挥爪`;
    if (!all) addPlay();
  }
  function pounce(pet, countPlay = true) {
    brief(pet, 35, 560);
    heartAt(pet, 1);
    const name = PETS[pet.dataset.pet];
    status.textContent = `${name}朝羽毛扑了过去`;
    if (countPlay) addPlay();
  }

  function clearModeTimers() {
    clearInterval(meadow.modeTimer);
    meadow.modeTimer = 0;
    clearInterval(meadow.airTimer);
    meadow.airTimer = 0;
    ballLoopStop();
  }
  function clearTypingTimer() {
    clearInterval(meadow.typingTimer);
    meadow.typingTimer = 0;
    clearTimeout(meadow.typingIdle);
    meadow.typingIdle = 0;
  }
  function startModeLoops() {
    clearInterval(meadow.modeTimer);
    meadow.modeTimer = 0;
    if (!meadowActive()) return;
    if (meadow.mode === 'bubbles') {
      if (reduced.matches) {
        if (!fx.querySelector('.pg-bubble')) for (let i = 0; i < 3; i++) spawnBubble(true);
        return;
      }
      spawnBubble();
      let tick = 0;
      meadow.modeTimer = setInterval(() => {
        if (!meadowActive()) return;
        spawnBubble();
        tick++;
        if (tick % 3 === 0) {
          const list = visiblePets();
          const pet = list[tick % list.length];
          if (pet && !meadow.busy.has(pet)) brief(pet, pet.dataset.pet === 'liu' ? 2 : 3, 520);
        }
      }, 440);
    } else if (meadow.mode === 'free' && !reduced.matches && !meadow.typing) {
      meadow.modeTimer = setInterval(() => {
        if (!meadowActive() || meadow.typing) return;
        const list = visiblePets();
        const pet = list[Math.floor(Math.random() * list.length)];
        if (pet && !meadow.busy.has(pet)) {
          if (meadow.mode === 'free') brief(pet, 1, 200);
        }
      }, 4100);
    } else if (meadow.mode === 'ball' && ball.paused) {
      ball.paused = false;
      ball.last = 0;
      ballLoopStart();
      startAirReaction();
    }
  }
  function stopModeLoops() {
    clearInterval(meadow.modeTimer);
    meadow.modeTimer = 0;
  }

  function setMode(next) {
    const target = next === meadow.mode && next !== 'free' ? 'free' : next;
    meadow.mode = target;
    clearModeTimers();
    stopModeLoops();
    fx.replaceChildren();
    ballEl.hidden = target !== 'ball';
    feather.hidden = target !== 'feather';
    feather.classList.remove('hop');
    playButtons.forEach(button => {
      const id = button.dataset.play;
      if (id === 'greet') return;
      button.setAttribute('aria-pressed', String(id === target));
    });
    scene.dataset.mode = target;
    hint.textContent = defaultHint();
    refreshPets();
    if (target === 'rest') {
      status.textContent = '三只伙伴打了个盹';
      startModeLoops();
    } else if (target === 'bubbles') {
      status.textContent = '泡泡飘起来了';
      addPlay();
      startModeLoops();
    } else if (target === 'feather') {
      feather.style.left = '50%';
      feather.style.top = '48%';
      status.textContent = '把羽毛移向伙伴，点一下让它扑过去';
      startModeLoops();
    } else if (target === 'ball') {
      resetBall();
      status.textContent = '把网球甩出去，伙伴会跟着跑';
      startModeLoops();
      if (!reduced.matches) {
        setTimeout(() => {
          if (meadow.mode === 'ball' && !ball.drag && !ball.moving) tossRandom();
        }, 380);
      }
    } else {
      status.textContent = '自由活动';
      startModeLoops();
    }
  }

  function spawnBubble(staticBubble = false) {
    const height = scene.clientHeight || 360;
    const item = document.createElement('span');
    item.className = 'pg-bubble';
    const size = 14 + Math.random() * 28;
    item.style.width = size + 'px';
    item.style.left = (6 + Math.random() * 88) + '%';
    item.style.bottom = (8 + Math.random() * 28) + '%';
    item.style.setProperty('--dx', ((Math.random() - 0.5) * 100) + 'px');
    item.style.setProperty('--rise', (-(height * (0.55 + Math.random() * 0.35))) + 'px');
    item.style.setProperty('--time', (3.3 + Math.random() * 2) + 's');
    if (!staticBubble) item.addEventListener('animationend', () => item.remove(), { once: true });
    fx.append(item);
    while (fx.children.length > 26) fx.firstElementChild.remove();
  }

  function featherHop(targets) {
    if (meadow.mode !== 'feather') return;
    feather.classList.remove('hop');
    void feather.offsetWidth;
    feather.classList.add('hop');
    setTimeout(() => feather.classList.remove('hop'), 520);
    const list = targets?.length ? targets : visiblePets();
    list.forEach(pet => brief(pet, 35, 540));
    const rect = feather.getBoundingClientRect();
    const sceneRect = scene.getBoundingClientRect();
    sparkAt(rect.left - sceneRect.left + 24, rect.top - sceneRect.top + 24);
    status.textContent = list.length === 1
      ? `${PETS[list[0].dataset.pet]}朝羽毛扑了过去`
      : '伙伴们一起朝羽毛扑了过去';
    addPlay();
  }

  /* Ball */
  function ballMetrics() {
    ball.size = ballEl.offsetWidth || 42;
    return scene.getBoundingClientRect();
  }
  function setBallPos(x, y) {
    ball.x = x;
    ball.y = y;
    ballEl.style.transform = `translate3d(${x}px, ${y}px, 0)`;
  }
  function resetBall() {
    const rect = ballMetrics();
    setBallPos((rect.width - ball.size) / 2, Math.max(10, rect.height - ball.size - 16));
    ball.vx = 0;
    ball.vy = 0;
    ball.moving = false;
  }
  function ballLoopStop() {
    ball.loop = false;
    ball.last = 0;
    clearInterval(meadow.airTimer);
    meadow.airTimer = 0;
  }
  function ballLoopStart() {
    if (ball.loop) return;
    ball.loop = true;
    requestAnimationFrame(stepBall);
  }
  function startAirReaction() {
    clearInterval(meadow.airTimer);
    meadow.airTimer = setInterval(() => {
      if (!meadowActive() || !ball.moving) return;
      meadow.airTick++;
      visiblePets().forEach((pet, i) => {
        if (!meadow.busy.has(pet)) brief(pet, 34 + ((meadow.airTick + i) % 2), 270);
      });
    }, 210);
  }
  function toss(vx, vy) {
    if (meadow.mode !== 'ball') return;
    ballMetrics();
    ball.vx = clamp(vx, -1100, 1100);
    ball.vy = clamp(vy, -1400, 500);
    ball.moving = true;
    ball.paused = false;
    ball.last = 0;
    ballLoopStart();
    startAirReaction();
    addPlay();
    status.textContent = '网球飞出去了';
  }
  function tossRandom() {
    toss((Math.random() * 2 - 1) * 240, -(720 + Math.random() * 200));
  }
  function stepBall(now) {
    if (!ball.loop) return;
    if (!meadowActive()) {
      ball.loop = false;
      ball.paused = true;
      ball.last = 0;
      clearInterval(meadow.airTimer);
      meadow.airTimer = 0;
      return;
    }
    const rect = scene.getBoundingClientRect();
    const dt = ball.last ? Math.min(0.034, (now - ball.last) / 1000) : 0.016;
    ball.last = now;
    const floor = rect.height - ball.size - 16;
    ball.vy += 1900 * dt;
    ball.x += ball.vx * dt;
    ball.y += ball.vy * dt;
    const maxX = rect.width - ball.size - 8;
    if (ball.x < 8) { ball.x = 8; ball.vx = Math.abs(ball.vx) * 0.62; }
    if (ball.x > maxX) { ball.x = maxX; ball.vx = -Math.abs(ball.vx) * 0.62; }
    if (ball.y < 6) { ball.y = 6; ball.vy = Math.abs(ball.vy) * 0.5; }
    if (ball.y > floor) {
      ball.y = floor;
      if (ball.vy > 240) {
        ball.vy = -ball.vy * 0.58;
        ball.vx *= 0.84;
      } else {
        ball.vy = 0;
        ball.vx *= 0.86;
        if (Math.abs(ball.vx) < 26) {
          ball.vx = 0;
          ball.moving = false;
        }
      }
    }
    setBallPos(ball.x, ball.y);
    if (!ball.moving) {
      ballLoopStop();
      refreshPets();
      status.textContent = '球停下来了，再甩一次吧';
      return;
    }
    requestAnimationFrame(stepBall);
  }
  ballEl.addEventListener('pointerdown', event => {
    if (meadow.mode !== 'ball') return;
    event.preventDefault();
    ballLoopStop();
    ball.moving = false;
    ball.paused = false;
    ballEl.setPointerCapture?.(event.pointerId);
    const rect = scene.getBoundingClientRect();
    ball.drag = {
      id: event.pointerId,
      sx: event.clientX,
      sy: event.clientY,
      ox: event.clientX - rect.left - ball.x,
      oy: event.clientY - rect.top - ball.y,
      lx: event.clientX,
      ly: event.clientY,
      lt: performance.now(),
      vx: 0,
      vy: 0,
      moved: false
    };
  });
  ballEl.addEventListener('pointermove', event => {
    const drag = ball.drag;
    if (!drag || drag.id !== event.pointerId) return;
    const rect = scene.getBoundingClientRect();
    const now = performance.now();
    const nx = clamp(event.clientX - rect.left - drag.ox, 8, Math.max(8, rect.width - ball.size - 8));
    const ny = clamp(event.clientY - rect.top - drag.oy, 6, Math.max(6, rect.height - ball.size - 14));
    const elapsed = Math.max(1, now - drag.lt) / 1000;
    if (Math.hypot(event.clientX - drag.lx, event.clientY - drag.ly) > 1.2) {
      drag.vx = (event.clientX - drag.lx) / elapsed;
      drag.vy = (event.clientY - drag.ly) / elapsed;
    }
    drag.lx = event.clientX;
    drag.ly = event.clientY;
    drag.lt = now;
    if (Math.hypot(event.clientX - drag.sx, event.clientY - drag.sy) > 4) drag.moved = true;
    setBallPos(nx, ny);
  });
  function releaseBall(event) {
    const drag = ball.drag;
    if (!drag || (event.pointerId !== undefined && drag.id !== event.pointerId)) return;
    ball.drag = null;
    if (event.type === 'pointercancel' || !drag.moved || Math.hypot(drag.vx, drag.vy) < 90) {
      tossRandom();
      return;
    }
    toss(drag.vx * 0.62, drag.vy * 0.62 - 120);
  }
  ballEl.addEventListener('pointerup', releaseBall);
  ballEl.addEventListener('pointercancel', releaseBall);
  ballEl.addEventListener('click', event => {
    if (event.detail === 0) tossRandom();
  });
  window.addEventListener('resize', () => {
    if (meadow.mode === 'ball' && !ball.moving && !ball.drag) resetBall();
  });

  /* Meadow events */
  petButtons.forEach(pet => {
    pet.addEventListener('click', () => {
      if (meadow.mode === 'feather') {
        featherHop([pet]);
      } else {
        greet(pet);
      }
    });
  });
  rosterButtons.forEach(button => {
    button.addEventListener('click', () => {
      const roster = button.dataset.roster;
      meadow.roster = roster;
      rosterButtons.forEach(other => other.setAttribute('aria-pressed', String(other === button)));
      petButtons.forEach(pet => {
        pet.hidden = roster !== 'all' && pet.dataset.pet !== roster;
      });
      field.classList.toggle('solo', roster !== 'all');
      status.textContent = roster === 'all'
        ? '三位伙伴都回到了草坪'
        : `${PETS[roster]}留在草坪值班，其他伙伴回小屋休息了`;
      refreshPets();
    });
  });
  playButtons.forEach(button => {
    const type = button.dataset.play;
    if (!type) return;
    button.addEventListener('click', () => {
      if (type === 'greet') {
        const list = visiblePets();
        list.forEach(pet => greet(pet, true));
        addPlay();
        status.textContent = list.length === 1
          ? `${PETS[list[0].dataset.pet]}向你挥了挥爪`
          : '三只伙伴一起向你挥爪';
        return;
      }
      setMode(type);
    });
  });

  scene.addEventListener('pointermove', event => {
    if (meadow.mode !== 'feather') return;
    const rect = scene.getBoundingClientRect();
    const x = clamp(event.clientX - rect.left, 28, rect.width - 28);
    const y = clamp(event.clientY - rect.top, 44, rect.height - 28);
    feather.style.left = x + 'px';
    feather.style.top = y + 'px';
    const now = performance.now();
    if (now - (scene._featherMove || 0) > 360 && !reduced.matches) {
      scene._featherMove = now;
      const pet = visiblePets().find(item => !meadow.busy.has(item));
      if (pet) brief(pet, 34, 260);
    }
  });
  scene.addEventListener('pointerdown', event => {
    if (meadow.mode !== 'feather') return;
    if (event.target.closest('.pg-pet, .roster, .pg-ball')) return;
    const rect = scene.getBoundingClientRect();
    feather.style.left = clamp(event.clientX - rect.left, 28, rect.width - 28) + 'px';
    feather.style.top = clamp(event.clientY - rect.top, 44, rect.height - 28) + 'px';
    featherHop();
  });

  typingInput.addEventListener('input', () => {
    if (!meadow.typing) addPlay();
    meadow.typing = true;
    meadow.typingTick++;
    if (!meadow.typingTimer) {
      meadow.typingTimer = setInterval(() => {
        if (!meadow.typing || !meadowActive()) return;
        meadow.typingTick++;
        petButtons.forEach(pet => {
          if (!meadow.busy.has(pet)) setFrame($('.pg-portrait', pet), baseFrame(pet));
        });
      }, 260);
    }
    clearTimeout(meadow.typingIdle);
    petButtons.forEach(pet => {
      if (!meadow.busy.has(pet)) setFrame($('.pg-portrait', pet), baseFrame(pet));
    });
    status.textContent = '它们正跟着你的节奏拍爪';
    meadow.typingIdle = setTimeout(() => {
      meadow.typing = false;
      clearInterval(meadow.typingTimer);
      meadow.typingTimer = 0;
      refreshPets();
      status.textContent = defaultHint();
    }, 900);
  });
  typingInput.addEventListener('focus', () => {
    hint.textContent = '在输入框里敲字，它们会跟着拍爪';
  });
  typingInput.addEventListener('blur', () => {
    hint.textContent = defaultHint();
  });

  function meadowVisible() {
    refreshPets();
    startModeLoops();
    if (meadow.mode === 'ball' && ball.paused) {
      ball.paused = false;
      ball.last = 0;
      ballLoopStart();
      startAirReaction();
    }
    if (meadow.mode === 'bubbles' && !fx.querySelector('.pg-bubble')) startModeLoops();
  }

  if ('IntersectionObserver' in window) {
    new IntersectionObserver(([entry]) => {
      meadow.consoleVisible = entry.isIntersecting;
      if (meadow.consoleVisible) meadowVisible();
      else {
        stopModeLoops();
        clearInterval(meadow.airTimer);
        meadow.airTimer = 0;
        ballLoopStopIfHidden();
      }
    }).observe(playground);
  }
  function ballLoopStopIfHidden() {
    if (ball.loop) {
      ball.loop = false;
      ball.paused = true;
      ball.last = 0;
    }
  }
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      stopModeLoops();
      clearInterval(meadow.airTimer);
      meadow.airTimer = 0;
      ballLoopStopIfHidden();
    } else if (currentTab === 'meadow') {
      meadowVisible();
    }
  });
  reduced.addEventListener('change', () => {
    if (currentTab === 'meadow') {
      stopModeLoops();
      startModeLoops();
    }
  });

  /* ------------------------------------------------------------ Wardrobe */

  const WEAR_VIEWBOX = { hat: '0 0 100 55', eyewear: '0 0 100 34', neck: '0 0 100 54', outfit: '0 0 100 80' };
  const WEAR = {
    hat: {
      beret: '<ellipse cx="50" cy="30" rx="40" ry="15" fill="#a93c30"/><ellipse cx="42" cy="25" rx="15" ry="4" fill="#c95a4b" opacity=".65"/><path d="M17 30c11-12 38-16 63-9" fill="none" stroke="#7d2a21" stroke-width="2.6" stroke-linecap="round"/><path d="M50 16c.5-5 2.4-8 6.5-9.5" fill="none" stroke="#7d2a21" stroke-width="4" stroke-linecap="round"/>',
      beanie: '<path d="M17 42C18 22 31 10 50 10s32 12 33 32Z" fill="#d7773f"/><path d="M30 19l3 23M42 12l2 30M55 12l-2 30M68 19l-5 23" fill="none" stroke="#b65e2c" stroke-width="2.2" stroke-linecap="round" opacity=".8"/><rect x="13" y="40" width="74" height="11" rx="5.5" fill="#b85f2d"/><circle cx="50" cy="8" r="6.5" fill="#f3d8b8"/>',
      strawHat: '<ellipse cx="50" cy="41" rx="47" ry="11" fill="#e8c47a"/><path d="M27 41C27 25 37 15 50 15s23 10 23 26Z" fill="#f0d391"/><path d="M27 36c11 5 35 5 46 0" fill="none" stroke="#c27a3d" stroke-width="6"/><path d="M34 26c2 4 2 8 1 12M50 18v12M66 26c-2 4-2 8-1 12" fill="none" stroke="#d9b267" stroke-width="1.8" opacity=".8"/>',
      crown: '<path d="M22 49 15 17l19 13 16-22 16 22 19-13-7 32Z" fill="#f2c34c" stroke="#c58d22" stroke-width="2.8" stroke-linejoin="round"/><rect x="21" y="43" width="58" height="8" rx="3" fill="#e3ad33" stroke="#c58d22" stroke-width="2.2"/><circle cx="50" cy="38" r="3.6" fill="#dd5147"/><circle cx="33" cy="38" r="2.8" fill="#69b3e4"/><circle cx="67" cy="38" r="2.8" fill="#69b3e4"/><circle cx="50" cy="14" r="3" fill="#fff0ae"/>',
      bow: '<path d="M48 27C34 7 6 6 9 27c3 19 28 17 39 6Z" fill="#d24a65" stroke="#a93350" stroke-width="2.4"/><path d="M52 27c14-20 42-21 39 0-3 19-28 17-39 6Z" fill="#d24a65" stroke="#a93350" stroke-width="2.4"/><path d="M24 21c5 3 11 6 17 8M76 21c-5 3-11 6-17 8" fill="none" stroke="#f18aa0" stroke-width="2.2" stroke-linecap="round" opacity=".8"/><circle cx="50" cy="29" r="8.5" fill="#b93752"/>',
      chef: '<path d="M27 40c-12-1-17-13-7-20 1-10 15-15 24-7 9-7 23-3 26 7 12 6 8 18-2 20Z" fill="#fffaf0" stroke="#d6ccb8" stroke-width="2.8"/><path d="M31 27c3-5 8-7 13-7M56 22c5 0 9 2 12 6" fill="none" stroke="#e6ddcc" stroke-width="2.2" stroke-linecap="round"/><rect x="26" y="38" width="48" height="12" rx="4.5" fill="#f4edde" stroke="#d6ccb8" stroke-width="2.8"/>',
      santa: '<path d="M21 38C26 18 43 8 62 12c13 3 19 14 17 26Z" fill="#cc3d36"/><path d="M26 36c12-7 34-8 50 0" fill="none" stroke="#a92d28" stroke-width="2" opacity=".65"/><rect x="17" y="35" width="64" height="12" rx="6" fill="#fffaf0" stroke="#e5dac6" stroke-width="2"/><circle cx="81" cy="39" r="8" fill="#fffaf0" stroke="#e5dac6" stroke-width="2"/>'
    },
    eyewear: {
      roundGold: '<g fill="none" stroke="#d7a12b" stroke-width="3.2" stroke-linecap="round"><circle cx="29" cy="18" r="12"/><circle cx="71" cy="18" r="12"/><path d="M41 16c5-4 13-4 18 0M17 15 3 12M83 15l14-3"/></g><circle cx="29" cy="18" r="9" fill="#bfe3ef" opacity=".25"/><circle cx="71" cy="18" r="9" fill="#bfe3ef" opacity=".25"/><path d="M22 13c3-3 8-4 12-2" fill="none" stroke="#fff8dc" stroke-width="2" stroke-linecap="round" opacity=".8"/>',
      sunglasses: '<path d="M8 12h22c5 0 9 4 9 9l-2 6c-1 4-5 6-9 6h-6c-5 0-8-3-10-7l-3-7c-1-4 0-7-1-7ZM92 12H70c-5 0-9 4-9 9l2 6c1 4 5 6 9 6h6c5 0 8-3 10-7l3-7c1-4 0-7 1-7Z" fill="#23262c"/><path d="M40 16c7-4 13-4 20 0" fill="none" stroke="#23262c" stroke-width="4" stroke-linecap="round"/><path d="M17 14c5-1 10 0 14 2M69 14c5-1 10 0 14 2" fill="none" stroke="#6d7680" stroke-width="2.2" stroke-linecap="round" opacity=".9"/>',
      heartShades: '<path d="M28 29C10 17 14 4 28 12 42 4 46 17 28 29Z" fill="#df4a78" stroke="#b72d5c" stroke-width="2.2"/><path d="M72 29c18-12 14-25 0-17-14-8-18 5 0 17Z" fill="#df4a78" stroke="#b72d5c" stroke-width="2.2"/><path d="M40 15c7-4 13-4 20 0" fill="none" stroke="#b72d5c" stroke-width="3.4" stroke-linecap="round"/><path d="M19 12c3-2 7-2 10 0M71 12c3-2 7-2 10 0" fill="none" stroke="#ffd4e2" stroke-width="2.2" stroke-linecap="round" opacity=".85"/>',
      goggles: '<path d="M3 17c0-5 5-8 10-5M97 17c0-5-5-8-10-5" fill="none" stroke="#7b5532" stroke-width="4" stroke-linecap="round"/><rect x="14" y="5" width="30" height="25" rx="11" fill="#8cc6e6" stroke="#a9773c" stroke-width="4"/><rect x="56" y="5" width="30" height="25" rx="11" fill="#8cc6e6" stroke="#a9773c" stroke-width="4"/><path d="M44 16c4-3 8-3 12 0" fill="none" stroke="#a9773c" stroke-width="4" stroke-linecap="round"/><path d="M21 11c4-3 9-4 13-2M63 11c4-3 9-4 13-2" fill="none" stroke="#e6f6ff" stroke-width="2.2" stroke-linecap="round" opacity=".9"/>'
    },
    neck: {
      plaidScarf: '<path d="M20 8c17 10 43 10 60 0l3 13c-19 10-47 10-66 0Z" fill="#b83a32"/><path d="M60 22c5 10 9 20 11 30-5 2-11 3-16 1-1-11-3-21-6-28Z" fill="#a5322c"/><g fill="none" stroke="#e5a95c" stroke-width="1.6" opacity=".7"><path d="M27 10v14M40 14v14M53 16v14M66 14v14"/><path d="M21 16c18 7 40 7 58 0M54 32h15M55 40h17"/></g><path d="M60 22c5 10 9 20 11 30l-5 1c-2-10-5-20-10-29Z" fill="#d0574a" opacity=".55"/>',
      bowtie: '<path d="M47 27C36 12 12 5 10 15c-2 11 2 21 12 24 10 3 19-3 25-12Z" fill="#253c63" stroke="#182b4b" stroke-width="2.2"/><path d="M53 27c11-15 35-22 37-12 2 11-2 21-12 24-10 3-19-3-25-12Z" fill="#253c63" stroke="#182b4b" stroke-width="2.2"/><path d="M27 20c5 2 10 5 15 8M73 20c-5 2-10 5-15 8" fill="none" stroke="#5a79ab" stroke-width="2" stroke-linecap="round" opacity=".8"/><circle cx="50" cy="27" r="7.5" fill="#1a2f52"/>',
      bellCollar: '<path d="M20 12c18 10 42 10 60 0l2 11c-20 10-44 10-64 0Z" fill="#9c4a34"/><path d="M26 18c15 8 33 8 48 0" fill="none" stroke="#d28f5f" stroke-width="2" stroke-dasharray="3 5" opacity=".8"/><circle cx="50" cy="36" r="10" fill="#f2c14d" stroke="#c48c1e" stroke-width="2.6"/><path d="M50 35v5M45 40c3 2 7 2 10 0" fill="none" stroke="#8e6416" stroke-width="2.4" stroke-linecap="round"/><circle cx="44" cy="31" r="2.2" fill="#fff0b0"/>',
      sailorTie: '<path d="M20 8c17 8 43 8 60 0l-5 11c-15 7-35 7-50 0Z" fill="#c53b33"/><path d="M20 9c16 7 44 7 60 0" fill="none" stroke="#fff5e8" stroke-width="3"/><path d="M37 19h26L50 52Z" fill="#b2332c"/><path d="M43 31h14M45 40h10" fill="none" stroke="#fff5e8" stroke-width="2.2" opacity=".85"/>',
      pearl: '<g fill="#f6ead2" stroke="#cbb58f" stroke-width="1.6"><circle cx="22" cy="21" r="5"/><circle cx="31" cy="27" r="5.4"/><circle cx="41" cy="31" r="5.6"/><circle cx="50" cy="33" r="5.8"/><circle cx="59" cy="31" r="5.6"/><circle cx="69" cy="27" r="5.4"/><circle cx="78" cy="21" r="5"/></g><g fill="#fffdf4"><circle cx="29" cy="25" r="1.7"/><circle cx="48" cy="31" r="1.8"/><circle cx="67" cy="25" r="1.7"/></g>'
    },
    outfit: {
      knitSweater: '<path d="M31 10c9 7 29 7 38 0 12 4 17 16 14 26l-7 36H26l-7-36C16 26 20 14 31 10Z" fill="#c66a37"/><path d="M36 11c8 8 20 8 28 0" fill="none" stroke="#9e4e23" stroke-width="4" stroke-linecap="round"/><path d="M34 30c-1 12-1 24 1 36M50 28v40M66 30c1 12 1 24-1 36" fill="none" stroke="#e09a63" stroke-width="3" stroke-linecap="round" opacity=".85"/><rect x="25" y="68" width="50" height="8" fill="#a95428"/><path d="M30 68v8M38 68v8M46 68v8M54 68v8M62 68v8M70 68v8" stroke="#8d411c" stroke-width="2"/>',
      sherpa: '<path d="M31 12c9 7 29 7 38 0 11 4 16 15 13 25l-6 34H24l-6-34c-3-10 2-21 13-25Z" fill="#ead3b3"/><g fill="#f7e8d2"><circle cx="25" cy="24" r="7"/><circle cx="34" cy="18" r="6"/><circle cx="44" cy="21" r="5"/><circle cx="56" cy="21" r="5"/><circle cx="66" cy="18" r="6"/><circle cx="75" cy="24" r="7"/><circle cx="22" cy="38" r="6"/><circle cx="78" cy="38" r="6"/><circle cx="24" cy="54" r="6"/><circle cx="76" cy="54" r="6"/><circle cx="26" cy="68" r="6"/><circle cx="74" cy="68" r="6"/></g><path d="M35 13c8 8 22 8 30 0" fill="none" stroke="#bfa27e" stroke-width="3.4" stroke-linecap="round"/><circle cx="50" cy="42" r="3" fill="#9e7a55"/><circle cx="50" cy="55" r="3" fill="#9e7a55"/><path d="M39 45c-2 8-2 15 0 23M61 45c2 8 2 15 0 23" fill="none" stroke="#d4b792" stroke-width="2.4" stroke-linecap="round" opacity=".9"/>',
      sailor: '<path d="M31 11c9 7 29 7 38 0 11 4 16 15 13 25l-6 35H24l-6-35c-3-10 2-21 13-25Z" fill="#284a7c"/><path d="M34 11c9 7 23 7 32 0l4 9-20 18-20-18Z" fill="#fff8ea"/><path d="M38 14c7 5 17 5 24 0" fill="none" stroke="#d9c9ae" stroke-width="2" stroke-linecap="round"/><path d="M47 29h6L50 50Z" fill="#c83a32"/><rect x="28" y="64" width="44" height="7" fill="#1e3a63"/><path d="M29 64v7M36 64v7M43 64v7M50 64v7M57 64v7M64 64v7M71 64v7" stroke="#fff8ea" stroke-width="2.4"/>',
      hoodie: '<path d="M31 11c9 7 29 7 38 0 11 4 16 15 13 25l-6 35H24l-6-35c-3-10 2-21 13-25Z" fill="#3f9382"/><path d="M33 12c4-7 11-9 17-9s13 2 17 9c-2 9-10 14-17 14s-15-5-17-14Z" fill="#2f7a6b"/><path d="M37 14c4 5 9 8 13 8s9-3 13-8" fill="none" stroke="#7ac2b3" stroke-width="2.6" stroke-linecap="round"/><path d="M43 30c-1 6-1 11 1 16M57 30c1 6 1 11-1 16" fill="none" stroke="#fff8e8" stroke-width="2.4" stroke-linecap="round"/><rect x="32" y="52" width="36" height="14" fill="#347d6f"/><path d="M32 55h36" fill="none" stroke="#5da797" stroke-width="2.4"/><rect x="25" y="69" width="50" height="6" fill="#2b6c60"/>',
      overalls: '<path d="M31 11c9 7 29 7 38 0 11 4 16 15 13 25l-6 35H24l-6-35c-3-10 2-21 13-25Z" fill="#f4ead8"/><path d="M37 10 32 26l6 3 6-16ZM63 10l5 16-6 3-6-16Z" fill="#3f6598"/><rect x="28" y="30" width="44" height="19" fill="#3f6598"/><rect x="28" y="46" width="44" height="27" fill="#375a89"/><rect x="40" y="52" width="20" height="12" fill="#2e4d76"/><circle cx="33" cy="33" r="2.6" fill="#f2c14d"/><circle cx="67" cy="33" r="2.6" fill="#f2c14d"/><path d="M29 30c8 3 34 3 42 0" fill="none" stroke="#6b8ebc" stroke-width="2" opacity=".8"/>',
      cape: '<path d="M32 11c9 7 27 7 36 0 13 3 19 15 17 26-4 16-12 27-22 36H37C27 64 19 53 15 37c-2-11 4-23 17-26Z" fill="#b9322e"/><path d="M33 11c9 8 25 8 34 0l3 11c-11 8-29 8-40 0Z" fill="#8f2421"/><path d="M34 13c9 7 23 7 32 0" fill="none" stroke="#e2b55a" stroke-width="2.6"/><circle cx="50" cy="28" r="5" fill="#f2c14d" stroke="#b47c1f" stroke-width="1.8"/><path d="M28 46c-2 8-2 16 0 24M72 46c2 8 2 16 0 24" fill="none" stroke="#d85a50" stroke-width="2.4" stroke-linecap="round" opacity=".65"/>',
      tartanVest: '<path d="M31 11c9 7 29 7 38 0 11 4 16 15 13 25l-6 35H24l-6-35c-3-10 2-21 13-25Z" fill="#f7f0e2"/><path d="M37 11 27 26l8 48H24l-6-35c-3-10 2-21 13-25ZM63 11l10 15-8 48h11l6-35c3-10-2-21-13-25Z" fill="#7c3a2d"/><path d="M33 11l8 12-4 6-7-13ZM67 11l-8 12 4 6 7-13Z" fill="#8f4637"/><g fill="none" stroke="#c47a57" stroke-width="2" opacity=".65"><path d="M25 37h11M24 50h12M25 62h12M64 37h11M64 50h12M63 62h12"/><path d="M29 20v56M71 20v56"/></g><path d="M42 12c6 5 10 11 8 20M58 12c-6 5-10 11-8 20" fill="none" stroke="#fff8ea" stroke-width="2.4" stroke-linecap="round"/><path d="M50 34v34" stroke="#5a2a21" stroke-width="3"/><circle cx="50" cy="41" r="2.4" fill="#e8bd5d"/><circle cx="50" cy="53" r="2.4" fill="#e8bd5d"/><circle cx="50" cy="65" r="2.4" fill="#e8bd5d"/>',
      raincoat: '<path d="M31 11c9 7 29 7 38 0 11 4 16 15 13 25l-6 35H24l-6-35c-3-10 2-21 13-25Z" fill="#efc23c"/><path d="M32 11c9 9 28 9 37 0l4 12c-12 9-33 9-45 0Z" fill="#f8d768"/><path d="M36 13c8 7 20 7 28 0" fill="none" stroke="#d3a127" stroke-width="2.4"/><path d="M50 26v44" stroke="#c9991f" stroke-width="2.4"/><circle cx="50" cy="36" r="2.6" fill="#8d6a16"/><circle cx="50" cy="49" r="2.6" fill="#8d6a16"/><circle cx="50" cy="62" r="2.6" fill="#8d6a16"/><rect x="30" y="50" width="12" height="10" fill="#e5b52e"/><rect x="58" y="50" width="12" height="10" fill="#e5b52e"/><rect x="22" y="70" width="56" height="5" fill="#d3a127"/>'
    }
  };
  const WD_CATS = [
    { key: 'hat', label: '头饰', options: [['none', '不戴'], ['beret', '贝雷帽'], ['beanie', '毛线帽'], ['strawHat', '草帽'], ['crown', '小皇冠'], ['bow', '蝴蝶结'], ['chef', '主厨帽'], ['santa', '小红帽']] },
    { key: 'eyewear', label: '眼镜', options: [['none', '不戴'], ['roundGold', '金丝镜'], ['sunglasses', '墨镜'], ['heartShades', '桃心镜'], ['goggles', '飞行镜']] },
    { key: 'neck', label: '颈饰', options: [['none', '不戴'], ['plaidScarf', '围巾'], ['bowtie', '领结'], ['bellCollar', '铃铛圈'], ['sailorTie', '航海巾'], ['pearl', '珍珠链']] },
    { key: 'outfit', label: '衣服', options: [['none', '不穿'], ['knitSweater', '麻花毛衣'], ['sherpa', '羊羔绒'], ['sailor', '水手服'], ['hoodie', '卫衣'], ['overalls', '背带装'], ['cape', '小红斗篷'], ['tartanVest', '格纹马甲'], ['raincoat', '雨衣']] }
  ];
  const WD_PRESETS = [
    { id: 'none', title: '原生态', look: { hat: 'none', eyewear: 'none', neck: 'none', outfit: 'none' } },
    { id: 'teddy', title: '软萌小熊', look: { hat: 'bow', eyewear: 'none', neck: 'bellCollar', outfit: 'sherpa' } },
    { id: 'scholar', title: '学院小学霸', look: { hat: 'none', eyewear: 'roundGold', neck: 'bowtie', outfit: 'tartanVest' } },
    { id: 'painter', title: '法式小画家', look: { hat: 'beret', eyewear: 'none', neck: 'plaidScarf', outfit: 'knitSweater' } },
    { id: 'sailor', title: '夏日航海家', look: { hat: 'strawHat', eyewear: 'none', neck: 'sailorTie', outfit: 'sailor' } },
    { id: 'street', title: '街头酷盖', look: { hat: 'none', eyewear: 'sunglasses', neck: 'bellCollar', outfit: 'hoodie' } },
    { id: 'royal', title: '皇家小殿下', look: { hat: 'crown', eyewear: 'none', neck: 'pearl', outfit: 'cape' } },
    { id: 'rainy', title: '雨天小可爱', look: { hat: 'bow', eyewear: 'none', neck: 'none', outfit: 'raincoat' } },
    { id: 'aviator', title: '牛仔飞行员', look: { hat: 'beanie', eyewear: 'goggles', neck: 'none', outfit: 'overalls' } }
  ];
  const wdPetEl = $('#wd-pet');
  const wdPortrait = $('#wd-portrait');
  const wdDress = $('#wd-dress');
  const wdLine = $('#wd-line');
  const wdStatus = $('#wd-status');
  const wdPresets = $('#wd-presets');
  const wdCats = $('#wd-cats');
  const wdPetButtons = $$('[data-wd-pet]', playground);
  const wardrobe = {
    pet: 'bai',
    looks: {
      bai: { hat: 'bow', eyewear: 'none', neck: 'bellCollar', outfit: 'sherpa' },
      liu: { hat: 'none', eyewear: 'sunglasses', neck: 'bellCollar', outfit: 'hoodie' },
      fan: { hat: 'beret', eyewear: 'none', neck: 'plaidScarf', outfit: 'knitSweater' }
    }
  };

  function wearSvg(category, id) {
    const body = WEAR[category]?.[id];
    if (!body) return '';
    return `<svg viewBox="${WEAR_VIEWBOX[category]}" aria-hidden="true" focusable="false"><g stroke="none">${body}</g></svg>`;
  }
  function reactionFor(pet, look) {
    const name = PETS[pet];
    const empty = Object.values(look).every(value => value === 'none');
    if (empty) return `${name}抖了抖毛：「还是原生态最自在！」`;
    if (look.outfit === 'raincoat') return `${name}：「下雨也不怕淋湿蓬松毛毛啦！」`;
    if (look.hat === 'crown' || look.outfit === 'cape') return `${name}抬起小下巴：「优雅，实在太优雅了～」`;
    if (look.eyewear === 'sunglasses') return `${name}酷酷回头：「今日出街气场全开！」`;
    if (look.eyewear === 'roundGold' || look.outfit === 'tartanVest') return `${name}推推眼镜：「今天也要陪你认真写代码！」`;
    if (look.outfit === 'sherpa' || look.outfit === 'knitSweater') return `${name}蹭蹭你：「软乎乎的，好暖和呀～」`;
    if (look.outfit === 'sailor' || look.hat === 'strawHat') return `${name}：「准备好一起出海吹海风了吗？」`;
    if (look.hat === 'beret') return `${name}：「左岸咖啡馆首席模特已就位！」`;
    if (look.outfit === 'overalls' || look.eyewear === 'goggles') return `${name}：「背带扣好，准备去草坪探险！」`;
    return pet === 'bai' ? `${name}开心摇尾巴：「新衣服真合身，汪！」` : `${name}眯眼呼噜：「勉强满意，再摸摸头吧～」`;
  }
  function buildWardrobeControls() {
    wdPresets.innerHTML = '';
    WD_PRESETS.forEach(preset => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'chip';
      button.dataset.preset = preset.id;
      button.setAttribute('aria-pressed', 'false');
      button.textContent = preset.title;
      button.addEventListener('click', () => {
        wardrobe.looks[wardrobe.pet] = { ...preset.look };
        renderWardrobe(true);
        wdStatus.textContent = `已给${PETS[wardrobe.pet]}换上「${preset.title}」`;
        addPlay();
      });
      wdPresets.append(button);
    });
    wdCats.innerHTML = '';
    WD_CATS.forEach(category => {
      const row = document.createElement('div');
      row.className = 'wd-cat';
      const label = document.createElement('span');
      label.className = 'control-label';
      label.textContent = category.label;
      const group = document.createElement('div');
      group.className = 'chip-row';
      category.options.forEach(([id, title]) => {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'chip';
        button.dataset.cat = category.key;
        button.dataset.value = id;
        button.setAttribute('aria-pressed', 'false');
        button.textContent = title;
        button.addEventListener('click', () => {
          wardrobe.looks[wardrobe.pet][category.key] = id;
          renderWardrobe(true);
          wdStatus.textContent = `${PETS[wardrobe.pet]}换上了${title === '不戴' || title === '不穿' ? '新造型' : '「' + title + '」'}`;
        });
        group.append(button);
      });
      row.append(label, group);
      wdCats.append(row);
    });
  }
  function renderWardrobe(pop = false) {
    const pet = wardrobe.pet;
    const look = wardrobe.looks[pet];
    wdPetEl.dataset.pet = pet;
    wdPortrait.dataset.pet = pet;
    setFrame(wdPortrait, 0);
    wdDress.innerHTML = ['outfit', 'neck', 'eyewear', 'hat']
      .filter(category => look[category] !== 'none')
      .map((category, index) => `<span class="wear ${category}" data-wear="${look[category]}" style="animation-delay:${index * 35}ms">${wearSvg(category, look[category])}</span>`)
      .join('');
    wdLine.textContent = reactionFor(pet, look);
    wdPetButtons.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.wdPet === pet)));
    $$('[data-cat]', wdCats).forEach(button => {
      button.setAttribute('aria-pressed', String(look[button.dataset.cat] === button.dataset.value));
    });
    $$('[data-preset]', wdPresets).forEach(button => {
      const preset = WD_PRESETS.find(item => item.id === button.dataset.preset);
      const match = preset && Object.keys(preset.look).every(key => preset.look[key] === look[key]);
      button.setAttribute('aria-pressed', String(!!match));
    });
    if (pop) {
      const rect = wdPetEl.getBoundingClientRect();
      const stageRect = wdPetEl.parentElement.getBoundingClientRect();
      // Use a light heart pulse near the pet's head.
      const heart = document.createElement('span');
      heart.className = 'pg-heart';
      heart.textContent = '♥';
      heart.style.left = (rect.left - stageRect.left + rect.width * 0.72) + 'px';
      heart.style.top = (rect.top - stageRect.top + rect.height * 0.18) + 'px';
      heart.style.zIndex = '3';
      heart.addEventListener('animationend', () => heart.remove(), { once: true });
      wdPetEl.parentElement.append(heart);
      setTimeout(() => heart.remove(), 1400);
    }
  }
  wdPetButtons.forEach(button => {
    button.addEventListener('click', () => {
      wardrobe.pet = button.dataset.wdPet;
      renderWardrobe(false);
      wdStatus.textContent = `现在给${PETS[wardrobe.pet]}换装`;
    });
  });
  $('#wd-random').addEventListener('click', () => {
    const categories = ['hat', 'eyewear', 'neck', 'outfit'];
    const look = {};
    let any = false;
    categories.forEach(category => {
      const options = WD_CATS.find(item => item.key === category).options.slice(1);
      if (Math.random() < 0.78) {
        look[category] = options[Math.floor(Math.random() * options.length)][0];
        any = true;
      } else {
        look[category] = 'none';
      }
    });
    if (!any) look.outfit = 'sherpa';
    wardrobe.looks[wardrobe.pet] = look;
    renderWardrobe(true);
    wdStatus.textContent = `给${PETS[wardrobe.pet]}随机搭了一套`;
    addPlay();
  });
  $('#wd-to-sticker').addEventListener('click', () => {
    sticker.pet = wardrobe.pet;
    syncStickerControls();
    activateTab('sticker', true);
    drawSticker();
  });

  /* ------------------------------------------------------------- Sticker */

  const PALETTES = {
    honey: { top: '#fff0cf', bottom: '#ffd08f', ink: '#d95f22', deco: '#fff2c4', name: '蜂蜜' },
    pink: { top: '#ffe9f0', bottom: '#ffb9d2', ink: '#d52c62', deco: '#ffe5ee', name: '樱花' },
    mint: { top: '#e0faea', bottom: '#93e0cb', ink: '#0c7568', deco: '#d8fbef', name: '薄荷' },
    ice: { top: '#e3f6ff', bottom: '#96c8ff', ink: '#2d63c9', deco: '#dff3ff', name: '冰蓝' },
    lilac: { top: '#f2e9ff', bottom: '#c7b2ff', ink: '#7743c0', deco: '#f0e8ff', name: '丁香' },
    lemon: { top: '#fffac4', bottom: '#ffd955', ink: '#cf5311', deco: '#fff7ba', name: '柠檬' },
    night: { top: '#2b2a58', bottom: '#6f61a0', ink: '#6a4a0f', deco: '#ffe08a', name: '夜空' }
  };
  const STICKER_MOODS = [
    { id: 'hello', label: '打招呼', frame: 3, caption: '收到！', palette: 'honey', deco: 'sparkles' },
    { id: 'love', label: '贴贴', frame: 2, caption: '贴贴', palette: 'pink', deco: 'hearts' },
    { id: 'typing', label: '在敲了', frame: 8, caption: '在敲了', palette: 'mint', deco: 'keys' },
    { id: 'cheer', label: '好耶', frame: 1, caption: '好耶！', palette: 'lemon', deco: 'stars' },
    { id: 'rush', label: '先溜了', frame: 4, caption: '我先溜了', palette: 'ice', deco: 'speed' },
    { id: 'sleep', label: '晚安', frame: 11, caption: '晚安啦', palette: 'night', deco: 'sleep' }
  ];
  const STICKER_CAPTIONS = ['收到！', '贴贴', '在敲了', '好耶！', '我先溜了', '晚安啦'];
  const stickerCanvas = $('#sticker-canvas');
  const stickerCtx = stickerCanvas?.getContext('2d');
  const stickerDownload = $('#sticker-download');
  const stickerCaption = $('#sticker-caption');
  const stickerStatus = $('#sticker-status');
  const stickerPets = $('#sticker-pets');
  const stickerMoods = $('#sticker-moods');
  const stickerPalettes = $('#sticker-palettes');
  const stickerCaptions = $('#sticker-captions');
  const sticker = { pet: 'bai', mood: 'hello', palette: 'honey', caption: '收到！', dirty: true };
  const spriteImages = {};

  function buildStickerControls() {
    stickerPets.innerHTML = '';
    PET_IDS.forEach(id => {
      const button = document.createElement('button');
      button.type = 'button';
      button.dataset.stickerPet = id;
      button.setAttribute('aria-pressed', 'false');
      button.textContent = PETS[id];
      button.addEventListener('click', () => {
        sticker.pet = id;
        markStickerDirty();
        syncStickerControls();
        drawSticker();
      });
      stickerPets.append(button);
    });
    stickerMoods.innerHTML = '';
    STICKER_MOODS.forEach(mood => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'chip';
      button.dataset.stickerMood = mood.id;
      button.setAttribute('aria-pressed', 'false');
      button.textContent = mood.label;
      button.addEventListener('click', () => {
        sticker.mood = mood.id;
        sticker.palette = mood.palette;
        sticker.caption = mood.caption;
        stickerCaption.value = mood.caption;
        markStickerDirty();
        syncStickerControls();
        drawSticker();
      });
      stickerMoods.append(button);
    });
    stickerPalettes.innerHTML = '';
    Object.entries(PALETTES).forEach(([id, palette]) => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'swatch';
      button.dataset.stickerPalette = id;
      button.setAttribute('aria-pressed', 'false');
      button.setAttribute('aria-label', palette.name + '底色');
      button.title = palette.name;
      button.style.background = `linear-gradient(180deg, ${palette.top}, ${palette.bottom})`;
      button.addEventListener('click', () => {
        sticker.palette = id;
        markStickerDirty();
        syncStickerControls();
        drawSticker();
      });
      stickerPalettes.append(button);
    });
    stickerCaptions.innerHTML = '';
    STICKER_CAPTIONS.forEach(text => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'chip';
      button.dataset.stickerCaption = text;
      button.textContent = text;
      button.addEventListener('click', () => {
        sticker.caption = text;
        stickerCaption.value = text;
        markStickerDirty();
        syncStickerControls();
        drawSticker();
      });
      stickerCaptions.append(button);
    });
    stickerCaption.addEventListener('input', () => {
      sticker.caption = stickerCaption.value.slice(0, 12);
      markStickerDirty();
      syncStickerControls();
      drawSticker();
    });
  }
  function syncStickerControls() {
    $$('[data-sticker-pet]', stickerPets).forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.stickerPet === sticker.pet));
    });
    $$('[data-sticker-mood]', stickerMoods).forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.stickerMood === sticker.mood));
    });
    $$('[data-sticker-palette]', stickerPalettes).forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.stickerPalette === sticker.palette));
    });
    $$('[data-sticker-caption]', stickerCaptions).forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.stickerCaption === sticker.caption));
    });
    if (stickerCaption.value !== sticker.caption) stickerCaption.value = sticker.caption;
    stickerDownload.setAttribute('aria-disabled', String(sticker.dirty));
  }
  function markStickerDirty() {
    sticker.dirty = true;
    stickerDownload.setAttribute('aria-disabled', 'true');
  }
  function roundRect(g, x, y, w, h, radius) {
    const r = Math.min(radius, w / 2, h / 2);
    g.beginPath();
    g.moveTo(x + r, y);
    g.arcTo(x + w, y, x + w, y + h, r);
    g.arcTo(x + w, y + h, x, y + h, r);
    g.arcTo(x, y + h, x, y, r);
    g.arcTo(x, y, x + w, y, r);
    g.closePath();
  }
  function drawHeart(g, x, y, size) {
    g.beginPath();
    g.moveTo(x, y + size * 0.32);
    g.bezierCurveTo(x - size * 1.1, y - size * 0.4, x - size * 0.42, y - size * 1.05, x, y - size * 0.38);
    g.bezierCurveTo(x + size * 0.42, y - size * 1.05, x + size * 1.1, y - size * 0.4, x, y + size * 0.32);
    g.closePath();
    g.fill();
  }
  function drawStar(g, x, y, radius, points = 4) {
    g.beginPath();
    for (let i = 0; i < points * 2; i++) {
      const angle = -Math.PI / 2 + (i * Math.PI) / points;
      const r = i % 2 ? radius * 0.42 : radius;
      const px = x + Math.cos(angle) * r;
      const py = y + Math.sin(angle) * r;
      if (i === 0) g.moveTo(px, py);
      else g.lineTo(px, py);
    }
    g.closePath();
    g.fill();
  }
  function drawStickerDeco(g, palette, deco) {
    g.save();
    g.fillStyle = palette.deco;
    g.strokeStyle = palette.deco;
    g.globalAlpha = 0.88;
    if (deco === 'sparkles') {
      drawStar(g, 70, 78, 17, 4);
      drawStar(g, 414, 98, 12, 4);
      drawStar(g, 402, 330, 15, 4);
      drawStar(g, 62, 300, 10, 4);
      g.globalAlpha = 0.5;
      [[104, 122, 5], [372, 62, 4], [434, 246, 5], [92, 356, 4]].forEach(([x, y, r]) => {
        g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
      });
    } else if (deco === 'hearts') {
      drawHeart(g, 76, 96, 18);
      drawHeart(g, 410, 112, 14);
      drawHeart(g, 400, 328, 17);
      drawHeart(g, 72, 304, 12);
    } else if (deco === 'keys') {
      g.lineCap = 'round';
      g.lineWidth = 10;
      [[54, 70, 42], [54, 100, 30], [54, 130, 24]].forEach(([x, y, w]) => {
        g.beginPath(); g.moveTo(x, y); g.lineTo(x + w, y); g.stroke();
      });
      g.globalAlpha = 0.55;
      [[410, 84, 9], [428, 114, 6], [396, 312, 8], [70, 322, 7]].forEach(([x, y, r]) => {
        g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
      });
    } else if (deco === 'stars') {
      drawStar(g, 70, 84, 19, 5);
      drawStar(g, 414, 96, 14, 5);
      drawStar(g, 404, 328, 16, 5);
      drawStar(g, 66, 310, 11, 5);
    } else if (deco === 'speed') {
      g.lineCap = 'round';
      g.lineWidth = 7;
      [[30, 96, 54], [18, 122, 42], [38, 148, 34], [392, 88, 52], [404, 114, 40], [410, 140, 28]].forEach(([x, y, w]) => {
        g.beginPath(); g.moveTo(x, y); g.lineTo(x + w, y); g.stroke();
      });
      g.globalAlpha = 0.5;
      [[384, 330, 6], [414, 306, 4], [68, 318, 5]].forEach(([x, y, r]) => {
        g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
      });
    } else if (deco === 'sleep') {
      g.font = '700 38px "Avenir Next", "PingFang SC", sans-serif';
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.fillText('z', 396, 96);
      g.font = '700 26px "Avenir Next", "PingFang SC", sans-serif';
      g.fillText('z', 424, 66);
      g.beginPath();
      g.arc(74, 78, 20, 0.6, Math.PI * 2 - 0.2);
      g.fill();
      g.globalCompositeOperation = 'destination-out';
      g.beginPath();
      g.arc(82, 72, 17, 0, Math.PI * 2);
      g.fill();
      g.globalCompositeOperation = 'source-over';
    }
    g.restore();
  }
  function drawSticker() {
    if (!stickerCtx) return;
    const g = stickerCtx;
    const palette = PALETTES[sticker.palette];
    const mood = STICKER_MOODS.find(item => item.id === sticker.mood) || STICKER_MOODS[0];
    g.clearRect(0, 0, 480, 480);
    const gradient = g.createLinearGradient(0, 0, 0, 480);
    gradient.addColorStop(0, palette.top);
    gradient.addColorStop(1, palette.bottom);
    g.fillStyle = gradient;
    g.fillRect(0, 0, 480, 480);
    const glow = g.createRadialGradient(175, 120, 20, 175, 120, 330);
    glow.addColorStop(0, 'rgba(255,255,255,.4)');
    glow.addColorStop(1, 'rgba(255,255,255,0)');
    g.fillStyle = glow;
    g.fillRect(0, 0, 480, 480);
    g.save();
    g.globalAlpha = 0.14;
    g.fillStyle = '#ffffff';
    g.beginPath(); g.arc(412, 82, 78, 0, Math.PI * 2); g.fill();
    g.beginPath(); g.arc(48, 386, 96, 0, Math.PI * 2); g.fill();
    g.restore();
    drawStickerDeco(g, palette, mood.deco);
    const image = spriteImages[sticker.pet];
    if (image) {
      const sx = (mood.frame % 4) * 320;
      const sy = Math.floor(mood.frame / 4) * 320;
      const size = mood.id === 'rush' ? 352 : 330;
      const dx = (480 - size) / 2;
      const dy = mood.id === 'rush' ? 48 : 56;
      g.save();
      g.fillStyle = 'rgba(50,35,15,.16)';
      g.beginPath();
      g.ellipse(240, 372, 96, 15, 0, 0, Math.PI * 2);
      g.fill();
      if (sticker.pet === 'liu') {
        g.translate(480, 0);
        g.scale(-1, 1);
      }
      g.drawImage(image, sx, sy, 320, 320, dx, dy, size, size);
      g.restore();
    }
    const text = sticker.caption.trim().slice(0, 12);
    if (text) {
      g.font = '700 34px "Hiragino Maru Gothic ProN", "Yuanti SC", "PingFang SC", "Microsoft YaHei", sans-serif';
      const measured = g.measureText(text).width;
      const width = Math.min(412, Math.max(150, measured + 66));
      const x = (480 - width) / 2;
      roundRect(g, x, 402, width, 58, 29);
      g.fillStyle = 'rgba(255,253,244,.95)';
      g.fill();
      g.lineWidth = 2.5;
      g.strokeStyle = palette.ink;
      g.globalAlpha = 0.4;
      g.stroke();
      g.globalAlpha = 1;
      g.fillStyle = palette.ink;
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.fillText(text, 240, 432);
    }
    stickerCanvas.setAttribute('aria-label', `${PETS[sticker.pet]}的表情包预览：${text || '无配文'}`);
  }
  function generateSticker() {
    drawSticker();
    sticker.dirty = false;
    stickerDownload.href = stickerCanvas.toDataURL('image/png');
    const name = sticker.caption.trim().replace(/[\\/:*?"<>|]/g, '') || PETS[sticker.pet];
    stickerDownload.download = `爪爪表情-${name}.png`;
    stickerDownload.setAttribute('aria-disabled', 'false');
    stickerCanvas.classList.remove('pulse');
    void stickerCanvas.offsetWidth;
    stickerCanvas.classList.add('pulse');
    stickerStatus.textContent = `已生成${PETS[sticker.pet]}的表情包，可以保存 PNG 了`;
    addPlay();
  }
  $('#sticker-generate').addEventListener('click', generateSticker);
  $('#sticker-shuffle').addEventListener('click', () => {
    const mood = STICKER_MOODS[Math.floor(Math.random() * STICKER_MOODS.length)];
    const pet = PET_IDS[Math.floor(Math.random() * PET_IDS.length)];
    sticker.pet = pet;
    sticker.mood = mood.id;
    sticker.palette = mood.palette;
    sticker.caption = mood.caption;
    syncStickerControls();
    generateSticker();
    stickerStatus.textContent = `随机给${PETS[pet]}生成了一张「${mood.caption}」`;
  });
  stickerDownload.addEventListener('click', event => {
    if (stickerDownload.getAttribute('aria-disabled') === 'true') {
      event.preventDefault();
      stickerStatus.textContent = '先点「生成表情」，再保存 PNG';
    }
  });
  function loadStickerImages() {
    PET_IDS.forEach(id => {
      const image = new Image();
      image.onload = () => { spriteImages[id] = image; drawSticker(); };
      image.src = `./assets/${id}.webp`;
    });
  }

  /* --------------------------------------------------------------- Focus */

  const ring = $('#focus-ring');
  const RING = 2 * Math.PI * 104;
  const focusClock = $('#focus-clock');
  const focusStateText = $('#focus-state');
  const focusToggle = $('#focus-toggle');
  const focusReset = $('#focus-reset');
  const focusPetButton = $('#focus-pet');
  const focusPortrait = $('#focus-portrait');
  const focusPetName = $('#focus-pet-name');
  const focusTotal = $('#focus-total');
  const playTotal = $('#play-total');
  const focusChart = $('#focus-chart');
  const focusFx = $('#focus-fx');
  const focusStatus = $('#focus-status');
  const focusPresets = $$('[data-focus-min]', playground);
  const focus = {
    minutes: 25,
    total: 25 * 60,
    remaining: 25 * 60,
    running: false,
    endAt: 0,
    timer: 0,
    completed: 0,
    pet: 'bai',
    state: 'idle',
    lastChartMinute: -1
  };
  const SAMPLE_DAYS = [18, 35, 25, 42, 0, 30];
  ring.style.strokeDasharray = String(RING);
  ring.style.strokeDashoffset = String(RING);

  function elapsedFocus() {
    return focus.completed + (focus.running ? focus.total - focus.remaining : 0);
  }
  function focusMinutes() {
    return Math.floor(elapsedFocus() / 60);
  }
  function formatClock(seconds) {
    const whole = Math.max(0, Math.ceil(seconds));
    const m = Math.floor(whole / 60);
    const s = whole % 60;
    return String(m).padStart(2, '0') + ':' + String(s).padStart(2, '0');
  }
  function renderChart() {
    if (!focusChart) return;
    const today = focusMinutes();
    const values = [...SAMPLE_DAYS, today];
    const max = Math.max(45, ...values);
    const labels = ['日', '一', '二', '三', '四', '五', '六'];
    const now = new Date();
    const days = [];
    for (let i = 6; i >= 0; i--) {
      const date = new Date(now);
      date.setDate(now.getDate() - i);
      days.push(i === 0 ? '今天' : '周' + labels[date.getDay()]);
    }
    focusChart.innerHTML = '';
    values.forEach((value, index) => {
      const bar = document.createElement('div');
      bar.className = 'bar' + (index === 6 ? ' today' : '');
      bar.title = `${days[index]}：${value} 分钟`;
      const valueEl = document.createElement('em');
      valueEl.textContent = String(value);
      const track = document.createElement('span');
      track.className = 'track';
      const fill = document.createElement('i');
      fill.style.setProperty('--h', Math.max(4, Math.round((value / max) * 100)) + '%');
      track.append(fill);
      const label = document.createElement('span');
      label.textContent = days[index];
      bar.append(valueEl, track, label);
      focusChart.append(bar);
    });
    focusChart.setAttribute('aria-label', '近 7 天专注分钟：' + days.map((day, index) => `${day} ${values[index]} 分钟`).join('，'));
    focus.lastChartMinute = today;
  }
  function updateStats() {
    if (focusTotal) focusTotal.textContent = focusMinutes() + ' 分钟';
    if (playTotal) playTotal.textContent = playCount + ' 次';
    if (focusChart && focus.lastChartMinute !== focusMinutes()) renderChart();
  }
  function updateFocusVisual() {
    const remaining = Math.max(0, focus.remaining);
    focusClock.textContent = formatClock(remaining);
    const ratio = focus.total > 0 ? remaining / focus.total : 0;
    ring.style.strokeDashoffset = String(RING * ratio);
    const toggleUse = focusToggle.querySelector('use');
    const toggleText = focusToggle.querySelector('span');
    if (focus.running) {
      toggleUse.setAttribute('href', '#pause');
      toggleText.textContent = '暂停专注';
    } else if (focus.state === 'done') {
      toggleUse.setAttribute('href', '#play');
      toggleText.textContent = '再来一轮';
    } else if (focus.state === 'paused') {
      toggleUse.setAttribute('href', '#play');
      toggleText.textContent = '继续专注';
    } else {
      toggleUse.setAttribute('href', '#play');
      toggleText.textContent = '开始专注';
    }
    focusStateText.textContent = focus.running ? '专注中 · 伙伴安静陪着你' : focus.state === 'paused' ? '已暂停' : focus.state === 'done' ? '完成啦' : '准备开始';
    focusPresets.forEach(button => {
      button.setAttribute('aria-pressed', String(Number(button.dataset.focusMin) === focus.minutes));
      button.disabled = focus.running;
    });
    updateStats();
  }
  function renderFocus() {
    focusPortrait.dataset.pet = focus.pet;
    focusPetName.textContent = `${PETS[focus.pet]}陪你`;
    setFrame(focusPortrait, focus.running ? 10 : focus.state === 'done' ? 3 : 0);
    updateFocusVisual();
    renderChart();
  }
  function clearFocusTimer() {
    clearInterval(focus.timer);
    focus.timer = 0;
  }
  function focusTick() {
    focus.remaining = Math.max(0, (focus.endAt - performance.now()) / 1000);
    if (focus.remaining <= 0) {
      completeFocus();
      return;
    }
    updateFocusVisual();
  }
  function startFocus() {
    if (focus.state === 'done') {
      focus.remaining = focus.total;
      focus.state = 'idle';
    }
    focus.running = true;
    focus.state = 'running';
    focus.endAt = performance.now() + focus.remaining * 1000;
    clearFocusTimer();
    focus.timer = setInterval(focusTick, 250);
    setFrame(focusPortrait, 10);
    updateFocusVisual();
    focusStatus.textContent = `开始专注，${PETS[focus.pet]}会安静陪着你`;
  }
  function pauseFocus() {
    focus.remaining = Math.max(0, (focus.endAt - performance.now()) / 1000);
    focus.running = false;
    focus.state = 'paused';
    clearFocusTimer();
    updateFocusVisual();
    focusStatus.textContent = '已暂停，准备好后可以继续';
  }
  function completeFocus() {
    focus.running = false;
    focus.state = 'done';
    focus.remaining = 0;
    focus.completed += focus.total;
    clearFocusTimer();
    setFrame(focusPortrait, 3);
    soundApi()?.play(focus.pet);
    for (let i = 0; i < 6; i++) {
      const item = document.createElement('span');
      item.className = i % 2 ? 'pg-spark' : 'pg-heart';
      item.textContent = i % 2 ? '✦' : '♥';
      item.style.left = (20 + Math.random() * 60) + '%';
      item.style.top = (26 + Math.random() * 30) + '%';
      item.addEventListener('animationend', () => item.remove(), { once: true });
      focusFx.append(item);
    }
    updateFocusVisual();
    renderChart();
    focusStatus.textContent = '专注完成！起来伸个懒腰吧';
  }
  function resetFocus() {
    focus.running = false;
    focus.state = 'idle';
    focus.remaining = focus.total;
    clearFocusTimer();
    setFrame(focusPortrait, 0);
    updateFocusVisual();
    focusStatus.textContent = '计时已重置';
  }
  focusToggle.addEventListener('click', () => {
    if (focus.running) pauseFocus();
    else startFocus();
  });
  focusReset.addEventListener('click', resetFocus);
  focusPresets.forEach(button => {
    button.addEventListener('click', () => {
      if (focus.running) return;
      focus.minutes = Number(button.dataset.focusMin);
      focus.total = focus.minutes * 60;
      focus.remaining = focus.total;
      focus.state = 'idle';
      setFrame(focusPortrait, 0);
      updateFocusVisual();
      focusStatus.textContent = `已选择 ${focus.minutes} 分钟`;
    });
  });
  focusPetButton.addEventListener('click', () => {
    focus.pet = PET_IDS[(PET_IDS.indexOf(focus.pet) + 1) % PET_IDS.length];
    focusPetButton.setAttribute('aria-label', `切换陪伴伙伴，现在是${PETS[focus.pet]}，点一下换下一位`);
    renderFocus();
    focusStatus.textContent = `现在由${PETS[focus.pet]}陪你`;
  });

  /* ------------------------------------------------------------- AI tasks */

  const aiBubble = $('#ai-bubble');
  const aiPlaceholder = $('#ai-placeholder');
  const aiTitle = $('#ai-title');
  const aiMeta = $('#ai-meta');
  const aiText = $('#ai-text');
  const aiProgress = $('#ai-progress');
  const aiProgressBar = $('#ai-progress-bar');
  const aiActions = $('#ai-actions');
  const aiPet = $('#ai-pet');
  const aiStatus = $('#ai-status');
  let aiTimers = [];
  function clearAiTimers() {
    aiTimers.forEach(clearTimeout);
    aiTimers = [];
  }
  function aiLater(delay, callback) {
    aiTimers.push(setTimeout(callback, delay));
  }
  function aiShow({ title, meta, text, progress = null, actions = null }) {
    clearAiTimers();
    aiBubble.hidden = false;
    if (aiPlaceholder) aiPlaceholder.hidden = true;
    aiTitle.textContent = title;
    aiMeta.textContent = meta;
    aiText.textContent = text;
    if (progress === null) {
      aiProgress.hidden = true;
    } else {
      aiProgress.hidden = false;
      aiProgressBar.style.width = progress + '%';
    }
    aiActions.replaceChildren();
    aiActions.hidden = !actions || !actions.length;
    (actions || []).forEach(action => {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = action.label;
      if (action.secondary) button.className = 'secondary';
      button.addEventListener('click', action.run);
      aiActions.append(button);
    });
    aiBubble.style.animation = 'none';
    void aiBubble.offsetWidth;
    aiBubble.style.animation = '';
  }
  function aiSpawnHearts() {
    const sceneEl = $('.ai-scene', playground);
    for (let i = 0; i < 4; i++) {
      const item = document.createElement('span');
      item.className = 'pg-heart';
      item.textContent = '♥';
      item.style.left = (16 + Math.random() * 26) + '%';
      item.style.top = (34 + Math.random() * 22) + '%';
      item.addEventListener('animationend', () => item.remove(), { once: true });
      sceneEl.append(item);
      setTimeout(() => item.remove(), 1500);
    }
  }
  function aiAsk() {
    setFrame(aiPet, 2);
    aiShow({
      title: 'Codex 搭子',
      meta: '需要你确认',
      text: '要现在把整理好的计划写入今天的日程吗？',
      actions: [
        { label: '继续', run: aiContinue },
        { label: '稍后再说', secondary: true, run: aiLaterReply }
      ]
    });
    aiStatus.textContent = '桌宠在等你选择：继续，或稍后再说';
  }
  function aiContinue() {
    setFrame(aiPet, 8);
    aiShow({ title: 'Codex 搭子', meta: '活跃会话直投', text: '正在写入日程…', progress: 74 });
    aiStatus.textContent = '桌宠正在写入日程';
    aiLater(1050, () => {
      aiText.textContent = '正在核对写入结果…';
      aiProgressBar.style.width = '100%';
    });
    aiLater(1900, () => {
      setFrame(aiPet, 3);
      aiShow({ title: '任务完成', meta: '已完成', text: '✓ 今日计划已写入 3 条日程。' });
      aiSpawnHearts();
      aiStatus.textContent = '任务完成：今日计划已写入 3 条日程';
    });
  }
  function aiLaterReply() {
    setFrame(aiPet, 0);
    aiShow({ title: '已放回待办', meta: '稍后提醒', text: '好的，等你有空再继续。草稿会在本机保留。' });
    aiStatus.textContent = '已放回待办';
  }
  function aiStart() {
    setFrame(aiPet, 8);
    aiShow({ title: 'Codex 搭子', meta: '活跃会话直投', text: '正在整理本周待办…', progress: 36 });
    aiStatus.textContent = '桌宠开始跟进任务';
    aiLater(1000, () => {
      aiText.textContent = '正在核对日程与截止时间…';
      aiProgressBar.style.width = '68%';
    });
    aiLater(2150, aiAsk);
  }
  function aiAskExport() {
    setFrame(aiPet, 2);
    aiShow({
      title: 'Codex 搭子',
      meta: '需要你确认',
      text: '要我把这份周报导出为 PDF 吗？',
      actions: [
        { label: '导出 PDF', run: aiExport },
        { label: '先不导出', secondary: true, run: aiLaterReply }
      ]
    });
    aiStatus.textContent = '桌宠在等你选择：导出 PDF，或先不导出';
  }
  function aiExport() {
    setFrame(aiPet, 8);
    aiShow({ title: 'Codex 搭子', meta: '活跃会话直投', text: '正在导出周报…', progress: 62 });
    aiLater(1200, () => {
      setFrame(aiPet, 3);
      aiShow({ title: '任务完成', meta: '已完成', text: '✓ 周报已导出为 PDF。' });
      aiSpawnHearts();
      aiStatus.textContent = '任务完成：周报已导出为 PDF';
    });
  }
  function aiDone() {
    setFrame(aiPet, 3);
    aiShow({ title: '任务完成', meta: '已完成', text: '✓ 构建完成，全部检查通过。' });
    aiSpawnHearts();
    aiStatus.textContent = '任务完成：全部检查通过';
  }
  $('#ai-start').addEventListener('click', aiStart);
  $('#ai-ask').addEventListener('click', aiAskExport);
  $('#ai-done').addEventListener('click', aiDone);
  setFrame(aiPet, 0);

  /* ------------------------------------------------------------- Market */

  const PLUGINS = [
    {
      id: 'studio.codex', name: 'Codex 搭子', version: '1.0.0', category: '开发', author: 'PawTrio Lab', icon: 'sparkles',
      summary: '让桌宠跟进 Codex 任务，提醒你做决定。你也可以直接回复或补充指令。'
    },
    {
      id: 'studio.input', name: '输入法搭子', version: '1.0.0', category: '输入法', author: 'PawTrio Lab', icon: 'keyboard',
      summary: '切到中文时挥爪，切到英文时歪头。可以为不同语言挑动作，选择显示标识或输入法名称。'
    },
    {
      id: 'paw.companion', name: '应用搭档', version: '1.0', category: '效率', author: 'PawTrio Lab', icon: 'paw',
      summary: '让接入的应用发来动作、进度和选择题。'
    }
  ].map(plugin => ({ ...plugin, installed: false }));
  const marketList = $('#market-list');
  const marketSearch = $('#market-search');
  const marketFilter = $('#market-filter');
  const marketFoot = $('#market-foot');
  const marketStatus = $('#market-status');
  const market = { query: '', category: 'all' };

  function renderMarket() {
    const query = market.query.trim().toLowerCase();
    const list = PLUGINS.filter(plugin => {
      if (market.category !== 'all' && plugin.category !== market.category) return false;
      if (!query) return true;
      return [plugin.name, plugin.id, plugin.category, plugin.author, plugin.summary]
        .some(value => value.toLowerCase().includes(query));
    });
    marketList.replaceChildren();
    if (!list.length) {
      const empty = document.createElement('p');
      empty.className = 'market-empty';
      empty.textContent = '没有找到匹配的插件，换个关键词试试。';
      marketList.append(empty);
    }
    list.forEach(plugin => {
      const card = document.createElement('article');
      card.className = 'plugin';
      const icon = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
      icon.setAttribute('aria-hidden', 'true');
      const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
      use.setAttribute('href', '#' + plugin.icon);
      icon.append(use);
      const iconWrap = document.createElement('span');
      iconWrap.className = 'plugin-icon';
      iconWrap.append(icon);
      const main = document.createElement('div');
      main.className = 'plugin-main';
      const title = document.createElement('div');
      title.className = 'plugin-title';
      title.append(document.createTextNode(plugin.name));
      const meta = document.createElement('small');
      meta.textContent = `${plugin.category} · v${plugin.version} · ${plugin.author}`;
      title.append(meta);
      const summary = document.createElement('p');
      summary.textContent = plugin.summary;
      main.append(title, summary);
      const install = document.createElement('button');
      install.type = 'button';
      install.className = 'install';
      install.setAttribute('aria-pressed', String(plugin.installed));
      install.textContent = plugin.installed ? '已安装 ✓' : '安装';
      install.setAttribute('aria-label', `${plugin.installed ? '卸载' : '安装'}插件：${plugin.name}`);
      install.addEventListener('click', () => {
        plugin.installed = !plugin.installed;
        marketStatus.textContent = plugin.installed ? `已安装插件：${plugin.name}` : `已卸载插件：${plugin.name}`;
        renderMarket();
      });
      card.append(iconWrap, main, install);
      marketList.append(card);
    });
    const installed = PLUGINS.filter(plugin => plugin.installed).length;
    marketFoot.textContent = `已安装 ${installed} 个 · 共 ${PLUGINS.length} 个插件 · 演示市场不会修改你的电脑。`;
  }
  marketSearch.addEventListener('input', () => {
    market.query = marketSearch.value;
    renderMarket();
  });
  $$('[data-market-cat]', marketFilter).forEach(button => {
    button.addEventListener('click', () => {
      market.category = button.dataset.marketCat;
      $$('[data-market-cat]', marketFilter).forEach(other => other.setAttribute('aria-pressed', String(other === button)));
      renderMarket();
    });
  });
  renderMarket();

  /* -------------------------------------------------------------- Cursor */

  const pad = $('#cursor-pad');
  const cursorPaw = $('#cursor-paw');
  const cursorPicker = $$('[data-cursor]', playground);
  let cursorHidden = true;
  function moveCursor(event) {
    const rect = pad.getBoundingClientRect();
    const x = clamp(event.clientX - rect.left, 0, rect.width);
    const y = clamp(event.clientY - rect.top, 0, rect.height);
    showCursorAt(x, y);
  }
  function showCursorAt(x, y) {
    cursorHidden = false;
    cursorPaw.hidden = false;
    pad.classList.add('active');
    cursorPaw.style.transform = `translate(${x}px, ${y}px) translate(-9px, -7px) rotate(-8deg)`;
  }
  pad.addEventListener('pointermove', event => {
    if (event.pointerType === 'touch' && event.buttons === 0 && cursorHidden) return;
    moveCursor(event);
  });
  pad.addEventListener('pointerenter', moveCursor);
  pad.addEventListener('pointerdown', event => {
    moveCursor(event);
    cursorPaw.classList.add('press');
  });
  const releaseCursor = () => cursorPaw.classList.remove('press');
  pad.addEventListener('pointerup', releaseCursor);
  pad.addEventListener('pointercancel', releaseCursor);
  pad.addEventListener('pointerleave', event => {
    if (event.pointerType === 'touch') return;
    cursorPaw.hidden = true;
    cursorHidden = true;
    pad.classList.remove('active', 'press');
  });
  cursorPicker.forEach(button => {
    button.addEventListener('click', () => {
      cursorPicker.forEach(other => other.setAttribute('aria-pressed', String(other === button)));
      cursorPaw.src = `./assets/${button.dataset.cursor}-paw.png`;
    });
  });
  if (isWindows) {
    const actions = $('.cursor-cta .actions', playground);
    const windows = actions.querySelector('.windows');
    const mac = actions.querySelector('.mac');
    if (windows && mac) {
      windows.classList.replace('glass', 'download');
      mac.classList.replace('download', 'glass');
      actions.prepend(windows);
    }
  }

  /* ---------------------------------------------------------------- Init */

  buildWardrobeControls();
  buildStickerControls();
  syncStickerControls();
  loadStickerImages();
  renderWardrobe(false);
  renderFocus();
  renderChart();
  petButtons.forEach(pet => setFrame($('.pg-portrait', pet), 0));
  if (reduced.matches) startModeLoops();
  if (currentTab === 'meadow') startModeLoops();
})();
