// WebView2 DevTools 调试小工具：截图 / 执行 JS
// 用法：
//   node cdp.mjs shot 9223 out.png
//   node cdp.mjs eval 9223 "document.title"
import fs from "node:fs";

const [cmd, portArg, arg3] = process.argv.slice(2);
const port = portArg || "9223";

async function targets() {
  const res = await fetch(`http://127.0.0.1:${port}/json/list`);
  return res.json();
}

function connect(url) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url);
    let id = 0;
    const pending = new Map();
    ws.onopen = () => resolve({
      send(method, params = {}) {
        const mid = ++id;
        ws.send(JSON.stringify({ id: mid, method, params }));
        return new Promise((res, rej) => pending.set(mid, { res, rej }));
      },
      close() { ws.close(); },
    });
    ws.onerror = (e) => reject(new Error("ws error"));
    ws.onmessage = (ev) => {
      const msg = JSON.parse(ev.data);
      if (msg.id && pending.has(msg.id)) {
        const { res, rej } = pending.get(msg.id);
        pending.delete(msg.id);
        msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result);
      }
    };
  });
}

const list = await targets();
const page = list.find((t) => t.type === "page" && /app\.local/.test(t.url)) || list.find((t) => t.type === "page");
if (!page) {
  console.error("找不到页面目标，目标列表：", list.map((t) => `${t.type} ${t.url}`).join("\n"));
  process.exit(1);
}
const c = await connect(page.webSocketDebuggerUrl);
await c.send("Page.enable");

if (cmd === "shot") {
  const { data } = await c.send("Page.captureScreenshot", { format: "png", captureBeyondViewport: false });
  fs.writeFileSync(arg3 || "shot.png", Buffer.from(data, "base64"));
  console.log("saved " + (arg3 || "shot.png"));
} else if (cmd === "eval") {
  const r = await c.send("Runtime.evaluate", { expression: arg3, awaitPromise: true, returnByValue: true });
  console.log(JSON.stringify(r.result?.value ?? r.result, null, 2));
} else if (cmd === "list") {
  console.log(JSON.stringify(list.map((t) => ({ type: t.type, url: t.url, title: t.title })), null, 2));
}
c.close();