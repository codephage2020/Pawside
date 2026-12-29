// Offline GIF89a writer for opaque, fixed-size sticker frames.
(() => {
  'use strict';

  // Use one palette for the whole loop so the same pixel never flickers between
  // colours. A six-bit/channel histogram also bounds work on photographic art.
  class Palette {
    count = new Uint32Array(1 << 18);
    sums = Array.from({ length: 3 }, () => new Uint32Array(1 << 18));
    bins = [];

    add(rgba) {
      const [red, green, blue] = this.sums;
      const keys = new Uint32Array(rgba.length / 4);
      for (let i = 0, j = 0; i < rgba.length; i += 4) {
        const r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
        const key = ((r >> 2) << 12) | ((g >> 2) << 6) | (b >> 2);
        keys[j++] = key;
        if (!this.count[key]++) this.bins.push(key);
        red[key] += r;
        green[key] += g;
        blue[key] += b;
      }
      return keys;
    }

    // Split the most diverse region at its weighted median. Keeping colour
    // range in the score protects small highlights on the eyes and clothes.
    box(bins) {
      const lo = [64,64,64], hi = [0,0,0];
      let weight = 0;
      for (const k of bins) {
        weight += this.count[k];
        for (let ch = 0; ch < 3; ch++) {
          const v = (k >> (ch * 6)) & 63;
          lo[ch] = Math.min(lo[ch], v);
          hi[ch] = Math.max(hi[ch], v);
        }
      }
      const spans = hi.map((v, i) => v - lo[i]);
      const range = Math.max(...spans);
      return { bins, shift: spans.indexOf(range) * 6, weight, score: range * Math.sqrt(weight) };
    }

    finish() {
      const boxes = [this.box(this.bins)];
      while (boxes.length < 255) { // index 255 means "keep the previous pixel"
        let best = 0;
        for (let i = 1; i < boxes.length; i++) {
          if (boxes[i].score > boxes[best].score) best = i;
        }
        const { bins, shift, weight, score } = boxes[best];
        if (!score) break;
        bins.sort((a, b) => ((a >> shift) & 63) - ((b >> shift) & 63));
        let split = 1;
        let left = this.count[bins[0]];
        while (left < weight / 2 && split < bins.length - 1) left += this.count[bins[split++]];
        boxes[best] = this.box(bins.slice(0, split));
        boxes.push(this.box(bins.slice(split)));
      }
      const table = new Uint8Array(256 * 3);
      boxes.forEach(({ bins, weight }, i) => {
        this.sums.forEach((channel, c) => {
          table[i * 3 + c] = Math.round(bins.reduce((sum, k) => sum + channel[k], 0) / weight);
        });
      });
      const index = new Uint8Array(this.count.length);
      const [red, green, blue] = this.sums;
      for (const k of this.bins) {
        const r = red[k] / this.count[k], g = green[k] / this.count[k], b = blue[k] / this.count[k];
        let nearest = Infinity;
        for (let i = 0; i < boxes.length; i++) {
          const dr = r - table[i*3], dg = g - table[i*3+1], db = b - table[i*3+2];
          const distance = 3*dr*dr + 4*dg*dg + 2*db*db;
          if (distance < nearest) { nearest = distance; index[k] = i; }
        }
      }
      return { table, index };
    }
  }

  // LSB-first LZW codes packed in GIF sub-blocks of at most 255 bytes.
  function compress(pixels) {
    const clear = 256, end = 257;
    const dict = new Map();
    const bytes = new Uint8Array(2 * pixels.length + 16);
    let block = 0, pos = 1, bits = 0, buffered = 0, width = 9, next = 258;
    function emit(code) {
      buffered |= code << bits;
      bits += width;
      while (bits >= 8) {
        bytes[pos++] = buffered & 255;
        buffered >>>= 8;
        bits -= 8;
        if (pos - block === 256) { bytes[block] = 255; block = pos++; }
      }
      // The decoder builds a dictionary entry after consuming this code.
      if (next === (1 << width) && width < 12) width++;
    }
    emit(clear);
    let prefix = pixels[0];
    for (let i = 1; i < pixels.length; i++) {
      const pixel = pixels[i], key = (prefix << 8) | pixel;
      const code = dict.get(key);
      if (code !== undefined) { prefix = code; continue; }
      emit(prefix);
      if (next < 4096) dict.set(key, next++);
      else { emit(clear); dict.clear(); width = 9; next = 258; }
      prefix = pixel;
    }
    emit(prefix);
    emit(end);
    if (bits) bytes[pos++] = buffered & 255;
    bytes[block] = pos - block - 1;
    if (bytes[block]) bytes[pos++] = 0;
    return bytes.subarray(0, pos);
  }

  // Retain the previous frame and only transmit its changed rectangle.
  function delta(curr, prev, width, height) {
    if (!prev) return { x: 0, y: 0, w: width, h: height, pixels: curr };
    let x = width, y = height, right = -1, bottom = -1;
    for (let i = 0; i < curr.length; i++) {
      if (curr[i] === prev[i]) continue;
      const col = i % width, row = Math.floor(i / width);
      x = Math.min(x, col); y = Math.min(y, row);
      right = Math.max(right, col); bottom = row;
    }
    if (right < 0) return { x: 0, y: 0, w: 1, h: 1, pixels: Uint8Array.of(255) };
    const w = right - x + 1, h = bottom - y + 1;
    const pixels = new Uint8Array(w*h);
    for (let row = y, j = 0; row <= bottom; row++) {
      for (let i = row*width + x; i <= row*width + right; i++) {
        pixels[j++] = curr[i] === prev[i] ? 255 : curr[i];
      }
    }
    return { x, y, w, h, pixels };
  }

  // Yield between frames to keep editing, tab changes and window movement live.
  const tick = () => new Promise(resolve => setTimeout(resolve, 0));
  const word = n => [n & 255, n >> 8];
  window.PawGIF = async (width, height, count, delayCs, renderRGBA) => {
    const palette = new Palette(), frames = [];
    for (let i = 0; i < count; i++) {
      frames.push(palette.add(renderRGBA(i)));
      await tick();
    }
    const { table, index } = palette.finish();
    const parts = ['GIF89a', Uint8Array.of(...word(width), ...word(height), 0xf7, 0, 0),
      table, Uint8Array.of(0x21, 0xff, 11), 'NETSCAPE2.0', Uint8Array.of(3, 1, 0, 0, 0)];
    let prev;
    for (const keys of frames) {
      const curr = new Uint8Array(keys.length);
      for (let i = 0; i < keys.length; i++) curr[i] = index[keys[i]];
      const { x, y, w, h, pixels } = delta(curr, prev, width, height);
      parts.push(Uint8Array.of(0x21, 0xf9, 4, prev ? 5 : 4, ...word(delayCs), 255, 0,
        0x2c, ...word(x), ...word(y), ...word(w), ...word(h), 0, 8), compress(pixels));
      prev = curr;
      await tick();
    }
    parts.push(Uint8Array.of(0x3b));
    return new Blob(parts, { type: 'image/gif' });
  };
})();
