// The first paint also works in an offline WebView. Updates are data only.
(function linkPet(mount, initial) {
  "use strict";
  const script = document.currentScript;
  const options = {...script.dataset};
  delete options.editor;
  const base = new URL(".", script.src);
  const online = /^https?:$/.test(base.protocol);
  const local = ["localhost", "127.0.0.1", "[::1]"].includes(base.hostname);
  const interval = local ? 3000 : 60000;
  const link = initial.link;
  // A route change can run the same entry script again.
  if (window.PawPet?.link === link) {
    if (window.PawPet.mounted) { void window.PawPet.sync(); return; }
    window.PawPet.destroy();
  }
  let revision = initial.revision;
  let pet = mount(initial.pet, options, true);
  let pending, timer, request, ai, disposed = false, failures = 0;

  function destroy() {
    if (disposed) return;
    disposed = true;
    clearTimeout(timer);
    document.removeEventListener("visibilitychange", resume);
    window.removeEventListener("online", resume);
    request?.abort();
    ai = undefined;
    pet.destroy();
  }
  async function read(path, signal) {
    const response = await fetch(new URL(path, base), {
      cache: "no-store", credentials: "omit", referrerPolicy: "no-referrer", signal
    });
    if (!response.ok) throw new Error("Pet link temporarily unavailable");
    return response;
  }
  async function update() {
    request = new AbortController();
    const signal = request.signal;
    const timeout = setTimeout(() => request?.abort(), 30000);
    try {
      const info = await (await read("version.json", signal)).json();
      if (disposed || info?.link !== link || info.version !== 1) return false;
      if (info.revoked === true) { destroy(); return false; }
      if (info.revision === revision) { failures = 0; return false; }
      if (!/^[a-f0-9]{64}$/.test(info.revision)) return false;
      const text = await (await read("paw.js?rev=" + info.revision, signal)).text();
      const source = text.replaceAll("\r\n", "\n");
      // Never execute the fetched script. Read just its trailing JSON argument.
      const start = source.lastIndexOf("\n/*paw-payload*/\n");
      if (start < 0 || disposed) return false;
      const next = JSON.parse(source.slice(start + "\n/*paw-payload*/\n".length).split("\n", 1)[0]);
      if (next.link !== link || next.revision !== info.revision || next.version !== 1) return false;
      const candidate = mount(next.pet, options, true);
      try { await candidate.ready; } catch (e) { candidate.destroy(); throw e; }
      if (disposed || signal.aborted) { candidate.destroy(); return false; }
      pet.destroy();
      pet = candidate;
      revision = next.revision;
      failures = 0;
      if (ai) void pet.connectAI(...ai);
      window.dispatchEvent(new CustomEvent("pawpet:sync", {detail: {revision}}));
      return true;
    } catch {
      failures = Math.min(5, failures + 1);
      return false; // Keep the last decoded pet while a site deploys or is offline.
    } finally {
      clearTimeout(timeout);
      request = undefined;
    }
  }
  function schedule() {
    clearTimeout(timer);
    if (!disposed && online && !document.hidden)
      timer = setTimeout(sync, Math.min(interval * 2 ** failures, 300000));
  }
  function sync() {
    if (disposed || !online) return Promise.resolve(false);
    clearTimeout(timer);
    if (!pending) pending = update().finally(() => { pending = undefined; schedule(); });
    return pending;
  }
  function resume() {
    if (document.hidden) clearTimeout(timer);
    else void sync();
  }
  // Keep references held by the host valid across revisions.
  const api = {
    link, get revision() { return revision; }, sync, destroy,
    connectAI(...args) { const result = pet.connectAI(...args); ai = args; return result; },
    disconnectAI() { ai = undefined; pet.disconnectAI(); }
  };
  for (const key of Object.keys(pet)) {
    if (Object.hasOwn(api, key)) continue;
    if (typeof pet[key] === "function") api[key] = (...args) => pet[key](...args);
    else Object.defineProperty(api, key, {enumerable: true, get: () => pet[key]});
  }
  window.PawPet = Object.freeze(api);
  if (online) {
    document.addEventListener("visibilitychange", resume);
    window.addEventListener("online", resume);
    pet.ready.then(resume, schedule);
  }
})(null/*PAW_PLAYER*/,
/*paw-payload*/
null/*PAW_DATA*/
);
