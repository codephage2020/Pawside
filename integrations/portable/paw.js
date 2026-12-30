// Pawside portable pet. The exported copy contains its own transparent sprite sheet.
(function mountPawPet(art, previousOptions, linked) {
  "use strict";
  const options = previousOptions || document.currentScript.dataset;
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  const expanded = (art.baseCount ?? art.count) === 60;
  const walk = expanded ? [4,48,5,49,6,50,7,51] : [4,5,6,7];
  const run = expanded ? [16,52,17,53,18,54,19,55] : [16,17,18,19];
  const turn = expanded ? [36,59,37,58,38,57,56] : [36,37,38,39];
  const back = turn.slice().reverse();

  // Frame numbers follow the desktop PhotoMotion base sheets, then 12 optional inbetweens.
  // Hold key poses for several beats. Ballistic lift is sampled separately from the art.
  const clips = {
    idle:    ["待着", 2400, [0]],
    greet:   ["挥爪", 1500, [0,2,3,3,3,2,2,3,3,3,2,0]],
    jump:    ["跳跃", 1350, [0,12,13,21,21,41,22,22,22,22,42,21,13,12,0]],
    stretch: ["伸懒腰", 2050, [0,12,13,39,40,20,20,20,20,20,20,20,40,39,13,12,0]],
    nap:     ["打盹", 3600, [0,12,46,10,11,11,11,11,11,11,11,11,11,11,11,11,10,46,12,0]],
    belly:   ["露肚皮", 2500, [0,12,46,10,23,23,23,23,23,23,23,10,46,12,0]],
    chase:   ["扑抓", 1650, [12,13,24,25,28,41,29,29,42,30,30,31,24,13,12,0]],
    lick:    ["舔鼻子", 1400, [0,15,15,0,15,15,1,0]],
    snack:   ["吃零食", 2100, [0,12,31,31,12,14,14,15,15,1,0]],
    petting: ["摸摸头", 1900, [0,1,1,0,1,1,1,0]],
    type:    ["打字", 1800, [0,8,9,8,9,8,9,8,9,8,9,0]],
    walk:    ["散步", 2600, [...turn,...walk,...walk,...walk,...back]],
    run:     ["奔跑", 1850, [...turn,...run,...run,...run,...run,...back]],
    reach:   ["够一够", 1600, [0,12,13,43,32,33,34,34,33,32,43,13,12,0]]
  };
  // Custom timing comes from the saved artwork, never from executable text.
  // A duration override scales the complete timeline, keeping each hold in proportion.
  const custom = new Map();
  Object.setPrototypeOf(clips, null);
  const reserved = new Set([...Object.keys(clips), ...Object.values(clips).map(c => c[0]),
    "custom", "__proto__", "constructor", "prototype"]);
  const list = art.customActions || [];
  if (!Array.isArray(list) || list.length > 24) throw new TypeError("每只宠物最多保存 24 个动作");
  function motion(entry) {
    const {name, beats} = entry || {};
    if (typeof name !== "string" || !/^\p{L}[\p{L}\p{M}\p{N}_ -]{0,15}$/u.test(name) || name.trim() !== name)
      throw new TypeError("名字用文字开头，限 16 个字，可加数字、空格、- 和 _");
    if (Object.keys(entry).length !== 2 || !Array.isArray(beats) || !beats.length || beats.length > 60)
      throw new TypeError("每个动作需要名字和 1–60 帧原画");
    for (const b of beats) {
      if (!b || !Number.isInteger(b.frame) || b.frame < 1 || b.frame > art.count)
        throw new TypeError("请选择第 1–" + art.count + " 帧原画");
      if (!Number.isInteger(b.ms) || b.ms < 50 || b.ms > 3000)
        throw new TypeError("每帧停留 50–3000 毫秒");
      if ((b.mirror !== undefined && typeof b.mirror !== "boolean") ||
          Object.keys(b).some(k => !["frame","ms","mirror"].includes(k)))
        throw new TypeError("每帧可设置 frame、ms 和布尔值 mirror");
    }
    let ms = 0;
    const ends = beats.map(b => ms += b.ms);
    if (ms < 400 || ms > 10000) throw new TypeError("请把总时长调到 0.4–10 秒");
    return {name, beats, ms, ends};
  }
  for (const entry of list) {
    const {name, beats, ms, ends} = motion(entry);
    if (reserved.has(name.toLowerCase())) throw new TypeError("已有同名动作，请换一个名字");
    reserved.add(name.toLowerCase());
    clips[name] = [name, ms, beats.map(b => b.frame - 1)];
    custom.set(name, {ends, beats});
  }
  const customActions = Object.freeze([...custom.keys()]);
  const destinations = Object.freeze({left: 0, center: 0.5, right: 1});
  const actions = Object.freeze(Object.keys(clips));
  const labels = Object.freeze(Object.fromEntries(actions.map(key => [key, clips[key][0]])));
  const tool = {
    name: "play_pet",
    description: "让当前页面的小宠物依次做动作、显示文字气泡。只控制页面宠物。" +
      actions.map(key => custom.has(key) ? key : key + "=" + labels[key]).join("，"),
    inputSchema: {
      type: "object", additionalProperties: false, required: ["steps"],
      properties: {
        steps: {
          type: "array", minItems: 1, maxItems: 12,
          items: {
            type: "object", additionalProperties: false, required: ["action"],
            properties: {
              action: { type: "string", enum: actions },
              text: { type: "string", maxLength: 80, description: "可选的气泡文字，建议 20 字以内" },
              to: { type: "string", enum: Object.keys(destinations), description: "散步和奔跑的目的地。默认走向另一边" },
              duration: { type: "integer", minimum: 400, maximum: 10000, description: "可选的动作时长，毫秒" }
            }
          }
        }
      }
    }
  };

  function validate(input) {
    if (typeof input === "string") {
      if (input.length > 16384) throw new RangeError("动作内容过长");
      input = JSON.parse(input);
    }
    if (!input || Object.keys(input).length !== 1 || !Object.hasOwn(input, "steps") ||
        !Array.isArray(input.steps) || input.steps.length < 1 || input.steps.length > 12) {
      throw new TypeError("请提供 1–12 步动作，例如 " + '{"steps":[{"action":"greet"}]}');
    }
    // Take a snapshot before interrupting anything. Never interpret model text as code or HTML.
    return Array.from(input.steps, (step, i) => {
      const fail = message => { throw new TypeError("第 " + (i + 1) + " 步" + message); };
      if (!step || typeof step !== "object" || Array.isArray(step) ||
          Object.keys(step).some(key => !["action","text","duration","to"].includes(key))) fail("含有未知字段");
      if (!Object.hasOwn(step, "action") || !actions.includes(step.action)) fail("请选择支持的动作");
      const { action, text = "", duration = clips[action][1], to } = step;
      if (to !== undefined && (!["walk","run"].includes(action) ||
          typeof to !== "string" || !Object.hasOwn(destinations, to))) fail("只有散步和奔跑支持目标位置 left、center、right");
      if (typeof text !== "string" || text.length > 160 || [...text].length > 80) fail("气泡最多 80 字");
      if (!Number.isInteger(duration) || duration < 400 || duration > 10000) fail("时长应为 400–10000 毫秒");
      return { action, text, duration, to };
    });
  }

  // Remount only after the entire new library passes validation. The preview
  // must explicitly reconnect AI so the assistant sees the updated schema.
  if (previousOptions && !linked) window.PawPet.destroy();
  const sheet = new Image();
  sheet.src = "data:image/png;base64," + art.png;
  if (options.editor === undefined) art.png = "";
  const host = document.createElement("div");
  const root = host.attachShadow({mode: "open"});
  const button = document.createElement("button");
  const canvas = document.createElement("canvas");
  const bubble = document.createElement("div");
  const context = canvas.getContext("2d");
  canvas.width = canvas.height = art.side;
  canvas.style.cssText = "width:100%;height:100%;display:block;filter:drop-shadow(0 4px 3px #38240820)";
  button.type = "button";
  button.setAttribute("aria-label", "摸摸" + art.name);
  button.style.cssText = "display:block;cursor:pointer;width:100%;aspect-ratio:1;border:0;padding:0;background:none;border-radius:35%;pointer-events:auto;touch-action:manipulation";
  bubble.setAttribute("role", "status");
  bubble.style.cssText = "position:absolute;bottom:100%;padding:9px 13px;box-sizing:border-box;width:max-content;max-width:min(248px,85vw);background:#fffef9;color:#303c33;box-shadow:0 3px 16px #273e2524;border-radius:16px;text-align:center;font:500 14px/1.5 system-ui,sans-serif;overflow-wrap:anywhere;white-space:normal;unicode-bidi:plaintext";
  bubble.hidden = true;
  button.append(canvas);
  root.append(button, bubble);
  const size = Math.max(48, Math.min(320, Number(options.size) || 128));
  const inline = options.target !== undefined;
  host.style.cssText = "all:initial;display:block;pointer-events:none;width:min(" + size + "px,100%,80vw,70vh);" +
    (inline ? "position:relative;margin:0" : "position:fixed;bottom:16px;z-index:2147483000");
  // Anchor both sprite and bubble to the same fraction of the available width.
  // This keeps their outer edges inside the viewport, including after a resize.
  let position = inline ? 0.5 : 1;
  function place(x) {
    position = x;
    const anchor = (100 * x) + "%";
    host.style.left = inline ? anchor : "calc(" + anchor + " + " + (16 - x * 32) + "px)";
    host.style.transform = bubble.style.transform = "translateX(-" + anchor + ")";
    bubble.style.left = anchor;
  }
  place(position);

  let current = null, frame = 0, blink = 0, loaded = false, destroyed = false;
  let registration = null;
  function draw(cell, lift = 0, facing = 1) {
    const s = art.side;
    context.clearRect(0, 0, s, s);
    context.drawImage(sheet, cell % art.columns * s, Math.floor(cell / art.columns) * s, s, s, 0, 0, s, s);
    canvas.style.transform = "translateY(" + -lift + "%) scaleX(" + facing + ")";
  }
  function idle() {
    clearTimeout(blink);
    if (destroyed || !loaded) return;
    draw(0);
    if (reduced.matches || document.hidden) return;
    blink = setTimeout(() => {
      draw(1);
      blink = setTimeout(idle, 130);
    }, 3400 + Math.random() * 2700);
  }
  function refresh() { if (!current) idle(); }
  function finish(completed) {
    cancelAnimationFrame(frame);
    bubble.hidden = true;
    bubble.textContent = "";
    host.dataset.action = "idle";
    if (current) current.resolve(completed);
    current = null;
    idle();
  }
  function tick(now) {
    const job = current;
    if (!job) return;
    if (job.start === null) job.start = now;
    const step = job.steps[job.index];
    const u = Math.max(0, (now - job.start) / step.duration);
    if (u >= 1) {
      if (job.end !== undefined) place(job.end);
      if (++job.index === job.steps.length) return finish(true);
      job.start = null;
      job.last = -1;
      return tick(now);
    }
    const moving = step.action === "walk" || step.action === "run";
    const [, duration, cells] = clips[step.action];
    const phase = reduced.matches ? 0.5 : u;
    const clip = custom.get(step.action);
    const index = clip ? clip.ends.findIndex(end => phase * duration < end) : Math.floor(phase * cells.length);
    const cell = cells[index];
    if (job.last === -1) {
      job.from = position;
      job.end = moving ? (destinations[step.to] ?? (position >= 0.5 ? 0 : 1)) : undefined;
      host.dataset.action = step.action;
      bubble.textContent = step.text;
      bubble.hidden = !step.text;
    }
    const facing = clip?.beats[index].mirror || (moving && job.end < job.from) ? -1 : 1;
    const jump = step.action === "jump" || step.action === "chase";
    if (moving) {
      const edge = turn.length / cells.length;
      const progress = reduced.matches ? 1 : Math.max(0, Math.min(1, (u - edge) / (1 - 2 * edge)));
      place(job.from + (job.end - job.from) * progress);
    }
    if (job.last !== cell || job.facing !== facing || (jump && !reduced.matches)) {
      const t = Math.max(0, Math.min(1, (u - 0.333) * 3));
      const lift = jump && !reduced.matches ? 4 * t * (1 - t) * 14 : 0;
      draw(cell, lift, facing);
      job.last = cell;
      job.facing = facing;
    }
    frame = requestAnimationFrame(tick);
  }
  const ready = (async () => {
    if (!document.body) await new Promise(resolve => document.addEventListener("DOMContentLoaded", resolve, {once:true}));
    const target = inline ? document.getElementById(options.target) : document.body;
    if (!target) throw new Error("找不到宠物容器 " + options.target);
    await sheet.decode();
    if (destroyed) return;
    target.append(host);
    loaded = true;
    reduced.addEventListener("change", refresh);
    document.addEventListener("visibilitychange", refresh);
    if (!current) finish(true);
  })();

  function play(input) {
    const steps = validate(input);
    if (destroyed) throw new Error("宠物已移除");
    finish(false);
    clearTimeout(blink);
    return new Promise((resolve, reject) => {
      const job = { steps, resolve, index: 0, start: null, last: -1 };
      current = job;
      ready.then(() => {
        if (current === job) frame = requestAnimationFrame(tick);
      }, reject);
    });
  }
  function act(action, text = "") { return play({steps: [{action, text}]}); }
  button.addEventListener("click", () => act(actions.includes(options.click) ? options.click : "petting"));

  // A host can supply its agent's target independently of the main pet.
  // A visual marker only. No pointer tracking, selector lookup or synthetic input.
  const pointerTool = {
    name: "point_pet",
    description: "让本页宠物短暂指向一个可见位置。坐标以网页可视区左上角为原点，单位为 CSS 像素。只显示位置，点击由原应用完成。",
    inputSchema: {
      type: "object", required: ["x","y"], additionalProperties: false,
      properties: {x: {type: "number", minimum: 0}, y: {type: "number", minimum: 0}}
    }
  };
  let marker, markFrame, markTimer, markEvents, markVersion = 0;
  function clearPointer() {
    markVersion++;
    if (!marker) return;
    clearTimeout(markTimer);
    cancelAnimationFrame(markFrame);
    marker.remove();
    marker = null;
    markEvents.abort();
  }
  function pointAt(target, style = "pet") {
    if (destroyed) throw new Error("宠物已移除");
    if (style !== "pet" && style !== "paw") throw new TypeError("指针样式可选 pet 或 paw");
    if (target instanceof Element && target.ownerDocument === document) {
      const rect = target.getBoundingClientRect();
      const left = Math.max(rect.left, 0), right = Math.min(rect.right, innerWidth);
      const top = Math.max(rect.top, 0), bottom = Math.min(rect.bottom, innerHeight);
      if (right <= left || bottom <= top) throw new RangeError("目标元素需要在页面上显示");
      target = {x: (left + right) / 2, y: (top + bottom) / 2};
    }
    if (!target || Object.keys(target).length !== 2 || !Object.hasOwn(target, "x") || !Object.hasOwn(target, "y") ||
        !Number.isFinite(target.x) || !Number.isFinite(target.y)) throw new TypeError("需要页面元素或一组 x、y 坐标");
    const {x,y} = target;
    if (x < 0 || y < 0 || x >= innerWidth || y >= innerHeight) throw new RangeError("落点超出了页面可视区");
    const {scrollX,scrollY,innerWidth:width,innerHeight:height} = window;
    const moved = () => window.scrollX !== scrollX || window.scrollY !== scrollY ||
      innerWidth !== width || innerHeight !== height;
    clearPointer();
    const version = markVersion;
    return ready.then(() => {
      if (destroyed || version !== markVersion || moved()) return false;
      marker = document.createElement("canvas");
      markEvents = new AbortController();
      marker.width = marker.height = 296;
      marker.inert = true;
      marker.dataset.pawPointer = style;
      marker.setAttribute("aria-hidden", "true");
      marker.style.cssText = "all:initial;position:fixed;display:block;pointer-events:none;z-index:2147483646;" +
        "width:148px;height:148px;filter:drop-shadow(0 1px 2px #170e0659);left:" + (x-74) + "px;top:" + (y-74) + "px";
      const g = marker.getContext("2d"), s = art.side, below = y < 70;
      g.scale(2,2);
      g.translate(74,74);
      function pose(cell, left, top, side) {
        g.drawImage(sheet, cell % art.columns * s, Math.floor(cell / art.columns) * s, s,s,left,top,side,side);
      }
      function ring(radius, fill) {
        g.beginPath();
        g.arc(0,0,radius,0,2*Math.PI);
        if (fill) { g.fillStyle = "#f76426"; g.fill(); }
        g.lineWidth = 2;
        g.strokeStyle = "white";
        g.stroke();
      }
      const started = performance.now();
      function paint(now) {
        if (version !== markVersion) return;
        const t = reduced.matches ? 250 : Math.max(0, now - started);
        g.clearRect(-74,-74,148,148);
        if (!reduced.matches && t < 400) {
          g.globalAlpha = 1 - t/400;
          ring(9.5 + t*0.034, false);
          g.globalAlpha = 1;
          markFrame = requestAnimationFrame(paint);
        }
        if (style === "paw" && Number.isInteger(art.pawCell)) {
          const size = 32 - 4.5 * Math.max(0,1-Math.abs(t-90)/90);
          pose(art.pawCell, -size/2, -size/2, size);
        } else {
          ring(7.5, true);
          const cell = below ? (t < 70 ? 33 : 34) : t < 65 ? 26 : t < 120 || t >= 310 ? 25 : 27;
          g.save();
          if (x < 70) g.scale(-1,1);
          pose(cell, -57, below ? -9 : -56, 62);
          g.restore();
        }
      }
      paint(started);
      document.body.append(marker);
      if (!reduced.matches) marker.animate?.([{opacity:1},{opacity:0}], {delay:1260,duration:200,fill:"forwards"});
      markTimer = setTimeout(clearPointer, 1460);
      // A pending scroll notification can arrive after tapping a control that
      // was just brought into view. Its viewport already matches our point.
      const {signal} = markEvents;
      window.addEventListener("resize", () => { if (moved()) clearPointer(); }, {signal});
      document.addEventListener("scroll", event => {
        if (event.target !== document || moved()) clearPointer();
      }, {signal, capture:true});
      document.addEventListener("visibilitychange", clearPointer, {signal});
      return true;
    });
  }

  async function connectAI({pointer = false, targets} = {}) {
    const model = document.modelContext || navigator.modelContext;
    if (!model?.registerTool || destroyed) return false;
    if (pointer !== false && pointer !== "pet" && pointer !== "paw") throw new TypeError("请选择指针样式");
    if (registration?.pointer === pointer && registration.targets === targets) return registration.promise;
    // Only names explicitly supplied by the host are shared with the assistant.
    const named = new Map(pointer ? Object.entries(targets || {}) : []);
    for (const [name, element] of named) {
      if (!name.trim() || !(element instanceof Element) || element.ownerDocument !== document)
        throw new TypeError("请为每个目标提供名称和本页元素");
    }
    if (registration) disconnectAI();
    const controller = new AbortController();
    const execute = async (input, {signal} = {}) => {
      if (controller.signal.aborted || signal?.aborted) return "已取消";
      const result = play(input);
      const job = current;
      const cancel = () => { if (current === job) finish(false); };
      controller.signal.addEventListener("abort", cancel, {once:true});
      signal?.addEventListener("abort", cancel, {once:true});
      try { return await result ? "动作已完成" : "动作已中断"; }
      finally {
        signal?.removeEventListener("abort", cancel);
        controller.signal.removeEventListener("abort", cancel);
      }
    };
    const promise = ready.then(async () => {
      if (controller.signal.aborted) return false;
      await model.registerTool({...tool, execute}, {signal: controller.signal});
      if (pointer && !controller.signal.aborted) {
        const schema = pointerTool.inputSchema;
        const inputSchema = named.size ? {
          type: "object", additionalProperties: false,
          properties: {...schema.properties, target: {type:"string", enum:[...named.keys()]}},
          oneOf: [{required:["target"],maxProperties:1},{required:["x","y"],maxProperties:2}]
        } : schema;
        const indicate = async (input, {signal} = {}) => {
          if (signal?.aborted || controller.signal.aborted) return "已取消";
          const byName = input && Object.hasOwn(input, "target") && Object.keys(input).length === 1;
          const target = byName ? named.get(input.target) : input;
          return await pointAt(target, pointer) ? "已标出位置" : "已取消";
        };
        await model.registerTool({...pointerTool, inputSchema, execute: indicate}, {signal: controller.signal});
      }
      return !controller.signal.aborted;
    }).catch(() => {
      controller.abort();
      if (registration?.controller === controller) registration = null;
      return false;
    });
    registration = {controller, pointer, targets, promise};
    return promise;
  }
  function disconnectAI() {
    clearPointer();
    registration?.controller.abort();
    registration = null;
  }
  function destroy() {
    destroyed = true;
    disconnectAI();
    finish(false);
    reduced.removeEventListener("change", refresh);
    document.removeEventListener("visibilitychange", refresh);
    host.remove();
    if (loaded) sheet.removeAttribute("src");
  }
  // Enabled only by the bundled local editor. The normal embed and play_pet
  // expose playback only. The new file is generated entirely on this device.
  const editing = options.editor === undefined ? {} : {
    editor: Object.freeze({
      get list() { return structuredClone(list); },
      validate: motion,
      baseCount: art.baseCount ?? art.count,
      poses: Object.freeze(art.poses),
      groups: Object.freeze(art.groups),
      draw(target, beat) {
        const i = beat.frame - 1, s = art.side;
        const g = target.getContext("2d");
        g.clearRect(0,0,target.width,target.height);
        g.drawImage(sheet, i % art.columns * s, Math.floor(i / art.columns) * s, s,s,0,0,target.width,target.height);
        target.style.transform = beat.mirror ? "scaleX(-1)" : "";
      },
      replace(next) {
        if (destroyed) throw new Error("请重新打开编辑器");
        mountPawPet({...art, customActions: structuredClone(next)}, options);
        return window.PawPet.ready;
      },
      file() {
        const json = JSON.stringify(art).replace(/</g,"\\u003c").replace(/\u2028/g,"\\u2028").replace(/\u2029/g,"\\u2029");
        return new Blob(["(", mountPawPet.toString(), ")(", json, ");\n"], {type:"text/javascript;charset=utf-8"});
      }
    })
  };
  const api = Object.freeze({
    get mounted() { return !destroyed && (!loaded || host.isConnected); },
    name: art.name, frameCount: art.count, actions, customActions, labels, ready, play, act,
    moveTo: to => play({steps: [{action: "walk", to}]}),
    say: text => act("idle", text), stop() { clearPointer(); finish(false); }, destroy,
    tool, pointAt, clearPointer, pointerTool, connectAI, disconnectAI, ...editing
  });
  if (!linked) window.PawPet = api;
  return api;
})(/*PAW_ASSET*/);
