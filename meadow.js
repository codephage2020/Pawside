(() => {
  'use strict';

  const root = document.documentElement;
  const isWindows = /^Win/i.test(navigator.userAgentData?.platform || navigator.platform);
  const installGuide = document.getElementById(isWindows ? 'windows' : 'install');
  if (isWindows) {
    const actions = document.querySelector('.actions');
    const windows = actions.querySelector('.windows');
    actions.querySelector('.mac').classList.replace('download', 'glass');
    windows.classList.replace('glass', 'download');
    actions.prepend(windows);
    document.querySelector('[data-os="mac"]').hidden = true;
    document.querySelector('[data-os="windows"]').hidden = false;
    document.getElementById('install').open = false;
    installGuide.parentElement.prepend(installGuide);
    installGuide.open = true;
  }
  const field = document.querySelector('.field');
  const effects = field.querySelector('.effects');
  const pets = [...field.querySelectorAll('.pet')];
  const modes = [...document.querySelectorAll('[data-mode]')];
  const status = document.querySelector('[role="status"]');
  const theme = document.querySelector('.theme');
  const soundButtons = [...document.querySelectorAll('.sound')];
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const dark = matchMedia('(prefers-color-scheme: dark)');
  const clips = new Map();
  const poses = [3, 0, 2];
  const busy = new Map();
  let mode = 'wave';
  let audible = false;
  let playing;
  let sequence;
  let manualTheme = false;
  let inView = true;

  function setNight(night) {
    root.toggleAttribute('data-night', night);
    theme.querySelector('use').setAttribute('href', night ? '#sun' : '#moon');
    theme.title = night ? '切换至白天' : '切换至夜晚';
    theme.setAttribute('aria-label', theme.title);
    document.querySelector('meta[name="theme-color"]').content = night ? '#233968' : '#f7efdb';
  }
  setNight(dark.matches);
  dark.addEventListener('change', () => { if (!manualTheme) setNight(dark.matches); });
  theme.addEventListener('click', () => {
    manualTheme = true;
    setNight(!root.hasAttribute('data-night'));
  });

  // Sounds are fetched only in response to a user gesture.
  function syncSound() {
    soundButtons.forEach(button => {
      button.setAttribute('aria-pressed', String(audible));
      button.title = audible ? '关闭伙伴叫声' : '打开伙伴叫声';
      button.setAttribute('aria-label', audible ? '关闭伙伴叫声' : '打开伙伴叫声');
    });
  }
  function voice(name) {
    if (!audible) return;
    if (!clips.has(name)) clips.set(name, new Audio('./assets/' + name + '.wav'));
    playing?.pause();
    playing = clips.get(name);
    playing.currentTime = 0;
    playing.volume = 0.42;
    playing.play().catch(error => {
      if (error.name !== 'AbortError') status.textContent = '暂时无法播放叫声。';
    });
  }
  soundButtons.forEach(button => {
    button.addEventListener('click', () => {
      audible = !audible;
      syncSound();
      if (audible) voice(pets[0].dataset.pet);
      else playing?.pause();
    });
  });
  syncSound();
  window.PawsideSound = {
    get enabled() { return audible; },
    play(name) { voice(name); }
  };

  function pose(pet, frame) {
    pet.querySelector('.portrait').dataset.frame = frame;
  }
  function standard(i) {
    if (mode === 'type') return 8 + (i % 2);
    if (mode === 'play') return [2, 3, 0][i];
    if (mode === 'rest') return 11;
    return poses[i];
  }
  function brief(pet, frame, duration) {
    clearTimeout(busy.get(pet));
    pose(pet, frame);
    busy.set(pet, setTimeout(() => {
      busy.delete(pet);
      pose(pet, standard(pets.indexOf(pet)));
    }, duration));
  }
  function bubble(i) {
    const item = document.createElement('span');
    item.className = 'bubble';
    item.style.left = (4 + ((i * 29 + Math.random() * 24) % 88)) + '%';
    item.style.bottom = (reduced.matches ? 20 + i * 12 : 7 + Math.random() * 22) + '%';
    item.style.setProperty('--width', (2 + Math.random() * 3.8) + 'cqw');
    item.style.setProperty('--drift', (Math.random() - 0.5) * 20 + 'cqw');
    item.style.setProperty('--time', 3 + Math.random() * 2 + 's');
    item.addEventListener('animationend', () => item.remove(), { once: true });
    effects.append(item);
  }
  function greet(pet, i, speak = true) {
    brief(pet, mode === 'rest' ? 10 : 3, 1200);
    if (speak) voice(pet.dataset.pet);
    const heart = document.createElement('span');
    heart.className = 'heart';
    heart.textContent = '♥';
    heart.style.left = pet.offsetLeft + pet.offsetWidth * (i === 1 ? 0.22 : 0.81) + 'px';
    heart.style.top = pet.offsetTop + pet.offsetHeight * (mode === 'rest' ? 0.46 : 0.12) + 'px';
    effects.append(heart);
    setTimeout(() => heart.remove(), 1350);
    status.textContent = pet.querySelector('.autograph').textContent + (mode === 'rest' ? '睁开了眼睛' : '向你挥了挥爪');
  }

  // Pause work when the meadow is offscreen. No keyboard events are monitored.
  function animate() {
    clearInterval(sequence);
    busy.forEach(timer => clearTimeout(timer));
    busy.clear();
    effects.replaceChildren();
    pets.forEach((pet, i) => pose(pet, standard(i)));
    if (!inView || document.hidden) return;
    if (mode === 'play') {
      for (let i = 0; i < 6; i++) bubble(i);
    }
    if (reduced.matches || mode === 'rest') return;
    let tick = 0;
    if (mode === 'type') {
      sequence = setInterval(() => {
        tick++;
        pets.forEach((pet, i) => {
          if (!busy.has(pet)) pose(pet, 8 + (tick + i) % 2);
        });
      }, 260);
    } else if (mode === 'play') {
      sequence = setInterval(() => {
        bubble(tick++);
        if (tick % 3 === 0) {
          const i = (tick / 3) % 3;
          if (!busy.has(pets[i])) brief(pets[i], i === 1 ? 2 : 3, 520);
        }
      }, 420);
    } else {
      sequence = setInterval(() => {
        const i = tick++ % 3;
        if (!busy.has(pets[i])) brief(pets[i], 1, 190);
      }, 3750);
    }
  }
  pets.forEach((pet, i) => {
    pet.disabled = false;
    pet.addEventListener('click', () => greet(pet, i));
  });
  modes.forEach(button => {
    button.addEventListener('click', () => {
      mode = button.dataset.mode;
      field.dataset.mode = mode;
      modes.forEach(other => other.setAttribute('aria-pressed', String(other === button)));
      animate();
      if (mode === 'wave') {
        pets.forEach((pet, i) => greet(pet, i, i === 0));
        status.textContent = '三只伙伴一起向你挥爪';
      }
    });
  });
  reduced.addEventListener('change', animate);
  document.addEventListener('visibilitychange', animate);
  if ('IntersectionObserver' in window) {
    new IntersectionObserver(([entry]) => {
      inView = entry.isIntersecting;
      animate();
    }).observe(field);
  }
  function revealAnchor(hash) {
    const target = document.getElementById(hash.slice(1));
    if (target?.matches('details')) target.open = true;
    if (target?.id === 'guide') installGuide.open = true;
  }
  window.addEventListener('hashchange', () => revealAnchor(location.hash));
  document.querySelectorAll('a[href^="#"]').forEach(link => {
    link.addEventListener('click', () => revealAnchor(link.hash));
  });
  revealAnchor(location.hash);
  root.classList.add('ready');
  animate();
})();
