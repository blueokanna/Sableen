const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const { chromium } = require("playwright-core");

const root = path.resolve(process.argv[2]);
const mime = {
  ".html": "text/html",
  ".js": "text/javascript",
  ".wasm": "application/wasm",
  ".mp4": "video/mp4",
  ".json": "application/json",
};
let disconnected = false;
const server = http.createServer((req, res) => {
  if (disconnected) {
    req.socket.destroy();
    return;
  }
  const pathname = new URL(req.url, "http://localhost").pathname;
  const file = path.resolve(
    root,
    "." + (pathname === "/" ? "/index.html" : decodeURIComponent(pathname)),
  );
  if (
    !file.startsWith(root + path.sep) ||
    !fs.statSync(file, { throwIfNoEntry: false })?.isFile()
  ) {
    res.writeHead(404).end();
    return;
  }
  const size = fs.statSync(file).size;
  const headers = {
    "Content-Type": mime[path.extname(file)] || "application/octet-stream",
    "Content-Length": size,
    "Accept-Ranges": "bytes",
    ...(path.extname(file) === ".mp4" ? {"Cache-Control": "no-store"} : {}),
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "credentialless",
  };
  if (req.headers.range) {
    const range = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range);
    const start = range ? Number(range[1]) : size;
    const end = range?.[2] ? Math.min(size - 1, Number(range[2])) : size - 1;
    if (start > end)
      return res.writeHead(416, { "Content-Range": `bytes */${size}` }).end();
    res.writeHead(206, {
      ...headers,
      "Content-Range": `bytes ${start}-${end}/${size}`,
      "Content-Length": end - start + 1,
    });
    fs.createReadStream(file, { start, end }).pipe(res);
    return;
  }
  res.writeHead(200, headers);
  fs.createReadStream(file).pipe(res);
});

function fullEpisodes(drama) {
  const files = new Map(
    drama.episodes
      .filter(
        (e) =>
          e.sha256 &&
          e.bytes > 0 &&
          e.listedMs > 0 &&
          e.durationMs > 0 &&
          Math.abs(e.listedMs - e.durationMs) <= 1000,
      )
      .map((e) => [e.id, e]),
  );
  return drama.published_ids.map((id) => files.get(id));
}

function playbackSource(episode, renditions, base) {
  const converted = renditions[episode.sha256];
  return new URL(
    converted
      ? `assets/assets/renditions/${converted.sha256}.mp4`
      : episode.url,
    base,
  ).href;
}

async function checkOnlineDiscovery(browser, url) {
  const context = await browser.newContext({ serviceWorkers: "block" });
  try {
    const title = "实时榜单分集验证";
    const id = "7810000000000000000";
    const guest = `https://hongguoduanju.com/player/${id}/v1_secondkey`;
    const actor = "https://hongguoduanju.com/character/7910000000000000000";
    const bundled = JSON.parse(
      fs.readFileSync(
        path.join(root, "assets/assets/catalogs/hongguo.json"),
        "utf8",
      ),
    ).dramas[0];
    const savedGuests = JSON.parse(
      fs.readFileSync(
        path.join(root, "assets/assets/publishers/hongguo-guests.json"),
        "utf8",
      ),
    ).series[bundled.id];
    const existing = bundled.published_ids
      .slice(1, 3)
      .map((episode) => savedGuests[episode].split("/").pop());
    const fourth = `https://hongguoduanju.com/player/${bundled.id}/v1_guesttest4`;
    await context.route(new URL("api/discovery", url).href, (route) =>
      route.fulfill({
        json: {
          updated: Math.floor(Date.now() / 1000),
          titles: [
            {
              id,
              title,
              tags: ["家庭"],
              episode_count: 80,
              cover: null,
              guest_keys: ["v1_firstkey", "v1_secondkey"],
              comic: false,
            },
            {
              id: bundled.id,
              title: bundled.title,
              tags: [],
              episode_count: bundled.published_ids.length,
              guest_keys: ["first", ...existing, "v1_guesttest4"],
              comic: false,
            },
          ],
        },
      }),
    );
    await context.route(new URL(`api/series/${id}/cast`, url).href, (route) =>
      route.fulfill({
        json: [
          { id: "7910000000000000000", name: "测试演员", role: "饰 角色" },
        ],
      }),
    );
    await context.route(actor, (route) =>
      route.fulfill({ body: "Actor profile" }),
    );
    await context.route(guest, (route) =>
      route.fulfill({ body: "Guest player" }),
    );
    await context.route(fourth, (route) =>
      route.fulfill({ body: "New public episode" }),
    );
    const page = await context.newPage();
    await page.goto(url);
    await page.locator("flt-semantics-placeholder").dispatchEvent("click");
    const card = page.getByRole("button", { name: new RegExp(title) });
    await card.press("Enter");
    await page.getByRole("button", { name: "剧目简介" }).press("Enter");
    const [actorTab] = await Promise.all([
      context.waitForEvent("page"),
      page.getByRole("button", { name: /测试演员/ }).press("Enter"),
    ]);
    await actorTab.waitForURL(actor);
    await actorTab.close();
    await page
      .getByRole("button", { name: "关闭", exact: true })
      .last()
      .press("Enter");
    const second = page.getByRole("button", { name: /第2集.*官网观看/s });
    const [guestTab] = await Promise.all([
      context.waitForEvent("page"),
      second.press("Enter"),
    ]);
    await guestTab.waitForURL(guest);
    await guestTab.close();
    await page.keyboard.press("Escape");
    await page
      .getByRole("checkbox", { name: "全部", exact: true })
      .press("Space");
    const search = page.getByRole("searchbox");
    await search.fill(bundled.title);
    await search.press("Enter");
    await page
      .getByRole("button", { name: new RegExp(bundled.title) })
      .first()
      .press("Enter");
    const episode = page.getByRole("button", { name: /第4集.*官网观看/s });
    const [newGuestTab] = await Promise.all([
      context.waitForEvent("page"),
      episode.press("Enter"),
    ]);
    await newGuestTab.waitForURL(fourth);
    await newGuestTab.close();
    const preview = bundled.episodes.find(e => e.sha256 && e.durationMs < e.listedMs - 1000);
    if (preview) {
      const requests = [];
      await context.route(preview.url, route => {
        requests.push(route.request().url());
        return route.abort();
      });
      await page.getByRole('button', {name: new RegExp(`${preview.title}.*播放片段`, 's')}).press('Enter');
      await page.getByText('在线播放需要浏览器启用 Service Worker', {exact: true}).waitFor();
      assert.deepEqual(requests, []);
      assert.deepEqual(await page.locator('video').evaluateAll(videos => videos.map(v => v.currentSrc).filter(Boolean)), []);
    }
  } finally {
    await context.close();
  }
}

async function checkEpisodeTransition(browser, url, drama, renditions) {
  const episodes = fullEpisodes(drama);
  const index = episodes.findIndex(Boolean);
  assert(
    index >= 0 && episodes[index + 1],
    `Two consecutive full episodes are needed to verify autoplay for ${drama.title}`,
  );
  const context = await browser.newContext();
  try {
    const page = await context.newPage();
    await page.goto(url);
    await page.locator("flt-semantics-placeholder").dispatchEvent("click");
    await page
      .getByRole("checkbox", { name: "全部", exact: true })
      .press("Space");
    await page
      .getByRole("button", { name: drama.title, exact: false })
      .first()
      .press("Enter");
    await page.waitForFunction(
      () => document.querySelector("video")?.currentTime > 0.25,
    );
    const element = await page.locator("video").elementHandle();
    const original = await element.evaluate((v) => v.currentSrc);
    assert.equal(original, playbackSource(episodes[index], renditions, url));
    const next = playbackSource(episodes[index + 1], renditions, url);
    // Trigger the real ended event and observe the next source playing in the same view.
    await element.evaluate((v) => {
      v.currentTime = v.duration - 0.5;
    });
    await page.waitForFunction(
      ({ element, next }) =>
        element.isConnected &&
        element.currentSrc === next &&
        !element.paused &&
        element.videoWidth > 0 &&
        element.currentTime > 0.25,
      { element, next },
    );
    const { width, height } = await page.evaluate(() => ({
      width: innerWidth,
      height: innerHeight,
    }));
    await page.mouse.move(width / 2, height * 0.35);
    await page.mouse.down();
    await page.mouse.move(width / 2, height * 0.65, { steps: 8 });
    await page.mouse.up();
    await page.waitForFunction(
      ({ element, original }) =>
        element.isConnected &&
        element.currentSrc === original &&
        !element.paused &&
        element.currentTime > 0.25,
      { element, original },
    );
    await page.mouse.move(width / 2, height * 0.65);
    await page.mouse.down();
    await page.mouse.move(width / 2, height * 0.35, { steps: 8 });
    await page.mouse.up();
    await page.waitForFunction(
      ({ element, next }) =>
        element.isConnected &&
        element.currentSrc === next &&
        !element.paused &&
        element.videoWidth > 0 &&
        element.currentTime > 0.25,
      { element, next },
    );
    await page.mouse.move(80, 75);
    await page.getByRole("button", { name: "选集" }).press("Enter");
    if (index % 15 === 14) {
      const start = index + 2;
      await page
        .getByRole("button", {
          name: `${start}–${Math.min(start + 14, episodes.length)}`,
          exact: true,
        })
        .press("Enter");
      await page
        .getByRole("button", {
          name: `${start - 15}–${start - 1}`,
          exact: true,
        })
        .press("Enter");
    }
    await page.getByText(episodes[index].title, { exact: true }).last().click();
    await page.waitForFunction(
      ({ element, original }) =>
        element.isConnected &&
        element.currentSrc === original &&
        !element.paused &&
        element.currentTime > 0.25,
      { element, original },
    );
  } finally {
    await context.close();
  }
}

async function checkStreamingRanges(browser, appUrl) {
  // One second of mono PCM. Make the origin cacheable so a second play must
  // reach the server through the app's no-store worker.
  const wav = Buffer.alloc(44 + 16000);
  wav.write('RIFF', 0); wav.writeUInt32LE(wav.length - 8, 4);
  wav.write('WAVEfmt ', 8); wav.writeUInt32LE(16, 16);
  wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22);
  wav.writeUInt32LE(8000, 24); wav.writeUInt32LE(16000, 28);
  wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34);
  wav.write('data', 36); wav.writeUInt32LE(wav.length - 44, 40);
  const ranges = [];
  const publisher = http.createServer((req, res) => {
    ranges.push(req.headers.range);
    const match = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range || '');
    const start = match ? Number(match[1]) : 0;
    const end = match?.[2] ? Math.min(Number(match[2]), wav.length - 1) : wav.length - 1;
    res.writeHead(match ? 206 : 200, {
      'Content-Type': 'audio/wav', 'Content-Length': end - start + 1,
      'Access-Control-Allow-Origin': '*', 'Accept-Ranges': 'bytes',
      'Cache-Control': 'public, max-age=86400',
      ...(match ? {'Content-Range': `bytes ${start}-${end}/${wav.length}`} : {}),
    }).end(wav.subarray(start, end + 1));
  });
  await new Promise(resolve => publisher.listen(0, '127.0.0.1', resolve));
  const context = await browser.newContext();
  try {
    const page = await context.newPage();
    for (let i = 0; i < 2; i++) {
      await page.goto(appUrl);
      await page.waitForFunction(() => typeof window.sableenMediaReady === 'function');
      assert.equal(await page.evaluate(() => window.sableenMediaReady()), true);
      const before = ranges.length;
      await page.evaluate(async url => {
        const audio = new Audio(url);
        audio.muted = true;
        document.body.appendChild(audio);
        await audio.play();
      }, `http://127.0.0.1:${publisher.address().port}/sample.wav`);
      assert(ranges.length > before && ranges.slice(before).every(Boolean), 'Expected fresh byte ranges');
      const previous = ranges.length;
      const length = await page.evaluate(url => new Promise((resolve, reject) => {
        const xhr = new XMLHttpRequest();
        xhr.open('GET', url);
        xhr.responseType = 'arraybuffer';
        xhr.setRequestHeader('Cache-Control', 'no-store');
        xhr.setRequestHeader('Range', 'bytes=0-43');
        xhr.onload = () => resolve(xhr.response.byteLength);
        xhr.onerror = () => reject(new Error('Cross-origin segment request failed'));
        xhr.send();
      }), `http://127.0.0.1:${publisher.address().port}/segment`);
      assert.equal(length, 44);
      assert(ranges.slice(previous).includes('bytes=0-43'), 'Expected a fresh segment request');
      assert.deepEqual(await page.evaluate(() => caches.keys()), []);
    }
    await page.evaluate(() => navigator.serviceWorker.register(
      new URL('sableen-offline.js', document.baseURI),
    ).then(() => undefined));
    await page.waitForFunction(() => navigator.serviceWorker.controller?.scriptURL.endsWith('/sableen-offline.js'),
      undefined, {timeout: 120000});
    await context.setOffline(true);
    await page.reload();
    await page.waitForFunction(() => typeof window.sableenMediaReady === 'function');
    assert.equal(await page.evaluate(() => window.sableenMediaReady()), true);
    assert(await page.evaluate(async () => (await caches.keys()).some(name => name.startsWith('sableen-shell:'))));
  } finally {
    await context.close();
    publisher.close();
  }
}

async function test() {
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const browser = await chromium.launch({ channel: "chrome" });
  try {
    const url = `http://127.0.0.1:${server.address().port}/`;
    await checkStreamingRanges(browser, url);
    await checkOnlineDiscovery(browser, url);
    const context = await browser.newContext({
      viewport: { width: 1000, height: 780 },
    });
    const page = await context.newPage();
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    page.on("requestfailed", (req) =>
      console.error(
        "Request failed",
        new URL(req.url()).hostname,
        req.failure()?.errorText,
      ),
    );
    page.on("response", (res) => {
      if (res.status() >= 400)
        console.error("HTTP", res.status(), new URL(res.url()).hostname);
    });
    await page.goto(`http://127.0.0.1:${server.address().port}`);
    await page.locator("flt-semantics-placeholder").dispatchEvent("click");
    const recommended = page.getByRole("checkbox", {
      name: "猜你喜欢",
      exact: true,
    });
    await recommended.waitFor();
    assert.equal(await recommended.getAttribute("aria-checked"), "true");
    await page
      .getByRole("checkbox", { name: "全部", exact: true })
      .press("Space");
    const renditions = JSON.parse(
      fs.readFileSync(
        path.join(root, "assets/assets/renditions/index.json"),
        "utf8",
      ),
    );
    const charts = [
      ["红果短剧", "hongguo"],
      ["红果漫剧", "comic"],
    ].map(([label, file]) => [
      label,
      JSON.parse(
        fs.readFileSync(
          path.join(root, "assets/assets/catalogs", file + ".json"),
          "utf8",
        ),
      ).dramas[0],
    ]);
    const cards = charts.map(([, drama]) =>
      page.getByRole("button", { name: drama.title, exact: false }).first(),
    );
    await Promise.all(cards.map((card) => card.waitFor()));
    const firstRow = await Promise.all(cards.map((card) => card.boundingBox()));
    assert(
      firstRow.every((box) => box && box.y >= 0 && box.y + box.height < 780),
    );
    assert(
      Math.abs(firstRow[0].y - firstRow[1].y) < 2 &&
        firstRow[0].x < firstRow[1].x,
    );
    await page.getByRole("button", { name: "切换为单列" }).press("Enter");
    await page.getByRole("button", { name: "切换为双列" }).press("Enter");
    const favorites = page.getByRole("checkbox", { name: "收藏", exact: true });
    const addFavorite = page
      .getByRole("button", { name: "收藏剧目", exact: true })
      .first();
    const removeFavorite = page.getByRole("button", {
      name: "取消收藏",
      exact: true,
    });
    await addFavorite.press("Enter");
    await removeFavorite.waitFor();
    await page.reload();
    await page.locator("flt-semantics-placeholder").dispatchEvent("click");
    await page
      .getByRole("checkbox", { name: "全部", exact: true })
      .press("Space");
    await favorites.press("Space");
    await cards[0].waitFor();
    await cards[1].waitFor({ state: "hidden" });
    await removeFavorite.press("Enter");
    await page.getByText("没有匹配的收藏", { exact: true }).waitFor();
    await favorites.press("Space");
    await Promise.all(cards.map((card) => card.waitFor()));
    assert.deepEqual(errors, []);
    if (process.env.SABLEEN_VERIFY_PLAYBACK === "false") {
      const preview = charts.findIndex(
        ([, drama]) => !fullEpisodes(drama).some(Boolean),
      );
      if (preview >= 0) {
        const count = charts[preview][1].episode_count;
        await cards[preview].press("Enter");
        const picker = page.getByRole("dialog");
        await picker.waitFor();
        if (count > 15)
          await picker
            .getByRole("button", { name: "1–15", exact: true })
            .waitFor();
        const drama = charts[preview][1];
        const guest = JSON.parse(
          fs.readFileSync(
            path.join(root, "assets/assets/publishers/hongguo-guests.json"),
            "utf8",
          ),
        );
        const openGuest = picker
          .getByRole("button", { name: /官网观看/ })
          .first();
        const guestUrl = guest.series[drama.id][drama.published_ids[0]];
        await context.route(guestUrl, (route) =>
          route.fulfill({ body: "Guest player" }),
        );
        const [guestTab] = await Promise.all([
          context.waitForEvent("page"),
          openGuest.press("Enter"),
        ]);
        await guestTab.waitForURL(guestUrl);
        await guestTab.close();
        await picker.waitFor();
      }
      console.log(
        "Verified the Web catalog, streaming cache policy, and offline shell. Live publisher playback was skipped.",
      );
      return;
    }
    const titles = charts.map(([label, drama]) => {
      const episode = fullEpisodes(drama).find(Boolean);
      assert(
        episode,
        `No full episode for playback verification of ${drama.title}`,
      );
      return [
        label,
        drama.title,
        episode,
        drama.episode_count,
        drama.published_ids.indexOf(episode.id),
      ];
    });
    await checkEpisodeTransition(browser, page.url(), charts[0][1], renditions);
    const savedSizes = new Map();
    for (const [publisher, title, episode, total, index] of titles) {
      console.log("Testing", publisher, title);
      await page.getByRole("checkbox", { name: publisher }).press("Space");
      await page
        .getByRole("button", { name: title, exact: false })
        .first()
        .press("Enter");
      await page.waitForFunction(
        () => {
          const video = document.querySelector("video");
          return video?.currentTime >= 1 && video.videoWidth > 0;
        },
        null,
        { timeout: 45000 },
      );
      await page.mouse.move(80, 60);
      await page.getByRole("button", { name: "选集" }).press("Enter");
      if (total > 15) {
        const first = Math.floor(index / 15) * 15 + 1;
        await page
          .getByRole("button", {
            name: `${first}–${Math.min(first + 14, total)}`,
            exact: true,
          })
          .waitFor();
      } else {
        await page
          .getByText(`全 ${total} 集`, { exact: false })
          .first()
          .waitFor();
      }
      assert(
        (await page.locator("body").ariaSnapshot()).includes(`全 ${total} 集`),
      );
      await page.keyboard.press("Escape");
      let saved = episode;
      await page
        .getByRole("button", { name: "1×", exact: true })
        .press("Enter");
      await page.getByText("1.25×", { exact: true }).last().click();
      await page.waitForFunction(
        () => document.querySelector("video")?.playbackRate === 1.25,
      );
      if (
        publisher === "红果漫剧" &&
        (await page.evaluate(() => document.pictureInPictureEnabled))
      ) {
        await page.mouse.move(80, 80);
        await page.getByRole("button", { name: "小窗播放" }).press("Enter");
        await page.waitForFunction(
          () => document.pictureInPictureElement?.tagName === "VIDEO",
        );
        const time = await page.evaluate(
          () => document.pictureInPictureElement.currentTime,
        );
        await page.waitForFunction(
          (t) => document.pictureInPictureElement?.currentTime > t + 0.4,
          time,
        );
        await page.evaluate(() => document.exitPictureInPicture());
      }
      if (publisher === "红果短剧") {
        await page
          .locator("video")
          .first()
          .evaluate((v) => {
            v.currentTime = v.duration * 0.45;
          });
        await page.waitForFunction(() => {
          const v = document.querySelector("video");
          return v?.currentTime >= v?.duration * 0.5;
        });
        await page.mouse.move(60, 60);
        await page
          .getByRole("button", { name: "返回", exact: true })
          .first()
          .evaluate((el) => el.click());
        await page
          .getByRole("button", { name: title, exact: false })
          .first()
          .press("Enter");
        await page.waitForFunction(
          () => {
            const v = document.querySelector("video");
            return v?.currentTime >= v?.duration * 0.45;
          },
          null,
          { timeout: 4500 },
        );
      }
      if (episode.encodings?.length > 1) {
        const alternate = episode.encodings.find(
          (f) => f.sha256 !== episode.sha256,
        );
        await page.mouse.move(110, 90);
        await page
          .getByRole("button", { name: "暂停", exact: true })
          .last()
          .press("Enter");
        await page.waitForFunction(
          () => document.querySelector("video")?.paused === true,
        );
        const before = await page
          .locator("video")
          .first()
          .evaluate((v) => ({
            w: v.videoWidth,
            h: v.videoHeight,
            time: v.currentTime,
          }));
        await page
          .getByRole("button", { name: `${before.w}×${before.h}`, exact: true })
          .press("Enter");
        await page
          .getByText(`${alternate.width}×${alternate.height}`, { exact: true })
          .last()
          .click();
        await page.waitForFunction(
          ({ width, height, time }) => {
            const v = document.querySelector("video");
            return (
              v?.paused &&
              v.videoWidth === width &&
              v.videoHeight === height &&
              Math.abs(v.currentTime - time) < 0.75
            );
          },
          { ...alternate, time: before.time },
        );
        saved = alternate;
        savedSizes.set(title, [alternate.width, alternate.height]);
      }
      await page.mouse.move(70, 70);
      await page
        .getByRole("button", { name: "离线下载" })
        .first()
        .press("Enter");
      await page
        .getByRole("button", { name: `下载 ${episode.title}`, exact: true })
        .press("Enter");
      const downloadedSize = episode.encodings?.find(
        (f) => f.sha256 === saved.sha256,
      );
      const suffix = downloadedSize
        ? ` · ${downloadedSize.width}×${downloadedSize.height}`
        : "";
      await page
        .getByRole("group", {
          name: `${title} · ${episode.title}${suffix} 已保存`,
          exact: true,
        })
        .waitFor();
      const digest = renditions[saved.sha256]?.sha256 ?? saved.sha256;
      assert.equal(
        await page.evaluate(async (hash) => {
          const cache = await caches.open("sableen-episodes-v1");
          const response = await cache.match(
            new URL(`media/${hash}.mp4`, document.baseURI),
          );
          const bytes = await response.arrayBuffer();
          const verified = new Uint8Array(
            await crypto.subtle.digest("SHA-256", bytes),
          );
          return Array.from(verified, (b) =>
            b.toString(16).padStart(2, "0"),
          ).join("");
        }, digest),
        digest,
      );
      await page.keyboard.press("Escape");
      await page.mouse.move(100, 70);
      assert.equal(page.context().pages().length, 1);
      await page
        .getByRole("button", { name: "返回", exact: true })
        .first()
        .evaluate((el) => el.click());
      await page.getByRole("tab", { name: "历史纪录" }).waitFor();
    }
    await page.reload();
    await page.locator("flt-semantics-placeholder").dispatchEvent("click");
    await page.getByRole("tab", { name: "历史纪录" }).press("Enter");
    for (const [, title] of titles)
      await page
        .getByRole("button", { name: title, exact: false })
        .first()
        .waitFor();
    await page.getByRole("tab", { name: "下载" }).press("Enter");
    disconnected = true;
    await page.context().setOffline(true);
    await page.close();
    const offlinePage = await context.newPage();
    offlinePage.on("pageerror", (error) => errors.push(error.message));
    await offlinePage.goto(`http://127.0.0.1:${server.address().port}`);
    await offlinePage
      .locator("flt-semantics-placeholder")
      .dispatchEvent("click");
    await offlinePage.getByRole("tab", { name: "下载" }).press("Enter");
    for (const [, title] of titles) {
      await offlinePage
        .getByRole("button", { name: title, exact: false })
        .first()
        .press("Enter");
      await offlinePage.waitForFunction(() => {
        const v = document.querySelector("video");
        return (
          v?.currentSrc.startsWith("blob:") &&
          v.videoWidth > 0 &&
          v.currentTime > 0.5
        );
      });
      if (savedSizes.has(title)) {
        assert.deepEqual(
          await offlinePage
            .locator("video")
            .first()
            .evaluate((v) => [v.videoWidth, v.videoHeight]),
          savedSizes.get(title),
        );
      }
      await offlinePage.mouse.move(80, 60);
      await offlinePage
        .getByRole("button", { name: "返回", exact: true })
        .first()
        .evaluate((el) => el.click());
    }
    assert.deepEqual(errors, []);
  } finally {
    await browser.close();
  }
}

test()
  .catch((error) => {
    console.error(error);
    process.exitCode = 1;
  })
  .finally(() => server.close());
