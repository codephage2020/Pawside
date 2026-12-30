'use strict';

// The same four-column, three-row atlas used by the desktop companion.
const pet = document.querySelector('.pet');
const controls = document.querySelectorAll('[data-pose]');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const poses = {
  wave: [3, 2, 3, 2, 0, 1, 0, 2, 3],
  type: [8, 9, 8, 9, 8, 9, 8, 9, 8],
  sleep: [11, 10, 11]
};
let timer;
function showPose(pose) {
  clearTimeout(timer);
  for (const button of controls) {
    button.setAttribute('aria-pressed', String(button.dataset.pose === pose));
  }
  const frames = poses[pose];
  function draw(index) {
    const cell = frames[index];
    pet.style.backgroundPosition = (cell % 4 * 100 / 3) + '% ' + (Math.floor(cell / 4) * 50) + '%';
    if (!reduced.matches && index + 1 < frames.length) {
      timer = setTimeout(() => draw(index + 1), pose === 'sleep' ? 560 : 160);
    }
  }
  draw(0);
}
pet.addEventListener('click', () => showPose('wave'));
for (const button of controls) {
  button.addEventListener('click', () => showPose(button.dataset.pose));
}
