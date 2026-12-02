// Run the js SignalR client program in Chromium (openspec add-signalr-hubs, task 4.4).
// Usage: node browser.mjs <client bundle> <hub URL> [access token]
// The page is routed to the origin of the hub, so negotiate is a same-origin
// request. The program writes globalThis.SIGNALR_RESULT; this script prints it
// and exits nonzero unless it starts with "ok".
import { readFile } from "node:fs/promises";
import { chromium } from "@playwright/test";

const [bundle, hub, token = ""] = process.argv.slice(2);
const origin = new URL(hub).origin;
const browser = await chromium.launch();
try {
  // Playwright fulfills the page, so Chromium does not see it as a loopback page
  // and asks for the local network permission before a WebSocket to 127.0.0.1.
  const context = await browser.newContext();
  await context.grantPermissions(["local-network-access"], { origin });
  const page = await context.newPage();
  const sockets = [];
  page.on("websocket", (socket) => sockets.push(socket.url()));
  await page.route(`${origin}/signalr-test.html`, (route) =>
    route.fulfill({ contentType: "text/html", body: "<!doctype html><title>SignalR client</title>" }),
  );
  await page.goto(`${origin}/signalr-test.html`);
  await page.evaluate(
    ([hubUrl, accessToken]) => {
      globalThis.SIGNALR_HUB = hubUrl;
      if (accessToken) globalThis.SIGNALR_TOKEN = accessToken;
    },
    [hub, token],
  );
  await page.addScriptTag({ content: await readFile(bundle, "utf8") });
  const result = await page.waitForFunction(() => globalThis.SIGNALR_RESULT, null, { timeout: 30000 });
  const text = await result.jsonValue();
  console.log(`${text} websocket=${sockets.join(",")}`);
  if (!text.startsWith("ok")) process.exitCode = 1;
} finally {
  await browser.close();
}
