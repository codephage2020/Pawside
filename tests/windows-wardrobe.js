// Exercise the WebView's actual catalog and click handlers without a native host.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

class Element {
  dataset = {};
  classList = { toggle() {} };
  children = [];
  nodes = new Map();
  setAttribute(name, value) { this[name] = value; }
  querySelector(selector) {
    if (!this.nodes.has(selector)) this.nodes.set(selector, new Element());
    return this.nodes.get(selector);
  }
  addEventListener(type, callback) { this[type] = callback; }
  contains() { return false; }
  replaceChildren(...nodes) { this.children = nodes; }
  closest() { return this; }
}

const root = new Element();
const looks = Array.from({ length: 3 }, () => [0, 0, 0, 0]);
let saved = { points: 27, favorites: [[], [], []] };
const host = {
  window: {},
  document: {
    getElementById: () => root, createElement: () => new Element(),
    addEventListener() {}, removeEventListener() {}
  },
  ResizeObserver: class { observe() {} disconnect() {} },
  localStorage: {
    getItem: () => JSON.stringify(saved),
    setItem(key, value) { saved = JSON.parse(value); }
  },
  matchMedia: () => ({ addEventListener() {}, removeEventListener() {} }),
  icon: () => '', appState: { rosterMask: 7 }, PETS: [{ name: '小白' }, { name: '66' }, { name: '饭团' }],
  isNightNow: () => false, activePetIds: () => [0, 1, 2], showToast() {},
  getLook: id => looks[id], setLook: (id, look) => { looks[id] = Array.from(look); },
  requestAnimationFrame: () => 1, cancelAnimationFrame() {}, performance, clearTimeout
};
const filename = path.join(__dirname, '../windows/src/wardrobe.js');
vm.runInNewContext(fs.readFileSync(filename, 'utf8'), host, { filename });
const wardrobe = host.window.PawWardrobe;
const tiles = root.querySelector('.wd-tiles');
function click(action) {
  const target = typeof action === 'string' ? root.querySelector('[data-wd="' + action + '"]') : action;
  if (typeof action === 'string') target.dataset.wd = action;
  assert.ok(!target.disabled, 'Disabled control: ' + target.dataset.wd);
  root.click({ target });
}

wardrobe.render(0);
assert.equal(tiles.children.length, 8);
click('cat1');
assert.equal(tiles.children.length, 4);
click(tiles.children[0]);
assert.deepEqual(looks, [[3, 12, 0, 20], [3, 12, 15, 0], [3, 10, 0, 18]]);
click('clear');
for (const [category, slot, first, count] of [[2, 0, 1, 8], [3, 3, 18, 7], [4, 2, 14, 4], [5, 1, 9, 5]]) {
  click('cat' + category);
  assert.equal(tiles.children.length, count);
  for (let index = 0; index < count; index++) {
    const label = tiles.children[index]['aria-label'];
    assert.ok(label && !label.includes('undefined'));
    click(tiles.children[index]);
    assert.equal(looks[0][slot], first + index);
    assert.equal(tiles.children[index]['aria-pressed'], 'true');
    click(tiles.children[index]);
    assert.equal(looks[0][slot], 0);
  }
}
click('undo');
click('heart');
click('cat6');
assert.equal(tiles.children.length, 1);
assert.deepEqual(saved.favorites[0], [looks[0]]);
assert.equal(saved.points, 27);
wardrobe.render(1);
assert.equal(tiles.children.length, 8);
wardrobe.leave();
console.log('Windows wardrobe OK: 7 categories, 24 pieces, team outfits, undo and favorites');
