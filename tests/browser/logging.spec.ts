import { expect, test, type ConsoleMessage } from "@playwright/test";

interface CapturedConsole {
  type: string;
  args: unknown[];
}

async function captureConsole(
  page: import("@playwright/test").Page,
  action: () => Promise<void>,
): Promise<CapturedConsole[]> {
  const pending: Array<{ type: string; argsPromise: Promise<unknown[]> }> = [];
  const listener = (message: ConsoleMessage) => {
    pending.push({
      type: message.type(),
      argsPromise: Promise.all(message.args().map(arg => arg.jsonValue())),
    });
  };
  page.on("console", listener);
  try {
    await action();
  } finally {
    page.off("console", listener);
  }
  const captured: CapturedConsole[] = [];
  for (const entry of pending) {
    captured.push({ type: entry.type, args: await entry.argsPromise });
  }
  return captured;
}

test("js BrowserConsoleLogger maps levels, escapes control chars, preserves Unicode, and passes structured JS objects", async ({
  page,
}) => {
  const errors: string[] = [];
  page.on("pageerror", error => errors.push(error.message));
  await page.goto("/logging");
  expect(errors).toEqual([]);
  expect(
    await page.evaluate(() => [
      typeof (globalThis as any).process,
      typeof (globalThis as any).require,
      typeof (globalThis as any).Bun,
    ]),
  ).toEqual(["undefined", "undefined", "undefined"]);

  let clockValid = false;
  const messages = await captureConsole(page, async () => {
    clockValid = await page.evaluate(() =>
      (globalThis as any).landerLoggingJs.runSyncLevels(),
    );
  });

  expect(errors).toEqual([]);
  expect(clockValid).toBe(true);
  expect(messages.map(m => m.type)).toEqual([
    "debug",
    "debug",
    "info",
    "warning",
    "error",
    "error",
  ]);

  // Empty properties omit the second argument.
  expect(messages[0].args).toHaveLength(1);
  expect(String(messages[0].args[0])).toContain("js-trace-plain");
  expect(messages[1].args).toHaveLength(1);
  expect(String(messages[1].args[0])).toContain("js-debug-plain");
  expect(messages[3].args).toHaveLength(1);
  expect(String(messages[3].args[0])).toContain("js-warn-plain");
  expect(messages[5].args).toHaveLength(1);
  expect(String(messages[5].args[0])).toContain("js-critical-plain");

  // Structured record: plain escaped text + structured JS object arg.
  expect(messages[2].args).toHaveLength(2);
  const infoText = String(messages[2].args[0]);
  expect(infoText).toContain(
    "js-info alice 🌙🚀 \\x1b[31mred\\x0d\n    injected retries=2",
  );
  expect(infoText).not.toContain("\u001b");
  expect(infoText).not.toContain("\r");
  expect(infoText.endsWith("\n")).toBe(false);
  expect(messages[2].args[1]).toEqual({
    user: "alice",
    emoji: "🌙🚀",
    raw: "\u001b[31mred\r\ninjected",
    retries: 2,
  });

  // Context enrichment + collision-free duplicateProperties separation.
  expect(messages[4].args).toHaveLength(2);
  expect(String(messages[4].args[0])).toContain("js-error-ctx inner payload");
  expect(messages[4].args[1]).toEqual({
    properties: { req: "inner", duplicateProperties: "payload" },
    duplicateProperties: { req: ["outer", "inner"] },
  });
});

test("js bounded session drains to browser_console_destination with report counts", async ({
  page,
}) => {
  const errors: string[] = [];
  page.on("pageerror", error => errors.push(error.message));
  await page.goto("/logging");

  let summary = "";
  const messages = await captureConsole(page, async () => {
    summary = await page.evaluate(() =>
      (globalThis as any).landerLoggingJs.runSession(),
    );
  });

  expect(errors).toEqual([]);
  expect(summary).toBe("accepted=2 written=2 failed=false sink=browser-console");
  expect(messages.map(m => m.type)).toEqual(["info", "warning"]);
  expect(messages[0].args).toHaveLength(1);
  expect(String(messages[0].args[0])).toContain("js-session-plain");
  expect(messages[1].args).toHaveLength(2);
  expect(String(messages[1].args[0])).toContain("js-session-structured 🚀 3");
  expect(messages[1].args[1]).toEqual({
    traceId: "t-1",
    emoji: "🚀",
    count: 3,
  });
});

test("wasm-gc BrowserConsoleLogger logs synchronously without Pump via scalar host imports", async ({
  page,
}) => {
  const errors: string[] = [];
  page.on("pageerror", error => errors.push(error.message));
  await page.goto("/logging");
  expect(
    await page.evaluate(() => (globalThis as any).landerLoggingWasmGc.ready()),
  ).toBe(true);

  let clockValid = 0;
  const messages = await captureConsole(page, async () => {
    clockValid = await page.evaluate(() =>
      (globalThis as any).landerLoggingWasmGc.runSyncLevels(),
    );
  });

  expect(errors).toEqual([]);
  expect(clockValid).toBe(1);
  expect(messages.map(m => m.type)).toEqual([
    "debug",
    "debug",
    "info",
    "warning",
    "error",
    "error",
  ]);

  expect(messages[0].args).toHaveLength(1);
  expect(String(messages[0].args[0])).toContain("gc-trace-plain");
  expect(messages[1].args).toHaveLength(1);
  expect(String(messages[1].args[0])).toContain("gc-debug-plain");
  expect(messages[3].args).toHaveLength(1);
  expect(String(messages[3].args[0])).toContain("gc-warn-plain");
  expect(messages[5].args).toHaveLength(1);
  expect(String(messages[5].args[0])).toContain("gc-critical-plain");

  expect(messages[2].args).toHaveLength(2);
  const infoText = String(messages[2].args[0]);
  expect(infoText).toContain(
    "gc-info bob 🌙🚀 \\x1b[31mred\\x0d\n    injected retries=4",
  );
  expect(infoText).not.toContain("\u001b");
  expect(infoText).not.toContain("\r");
  expect(infoText.endsWith("\n")).toBe(false);
  expect(messages[2].args[1]).toEqual({
    user: "bob",
    emoji: "🌙🚀",
    raw: "\u001b[31mred\r\ninjected",
    retries: 4,
  });

  expect(messages[4].args).toHaveLength(2);
  expect(String(messages[4].args[0])).toContain(
    "gc-error-ctx gc-inner gc-payload",
  );
  expect(messages[4].args[1]).toEqual({
    properties: { req: "gc-inner", duplicateProperties: "gc-payload" },
    duplicateProperties: { req: ["gc-outer", "gc-inner"] },
  });
});

test("wasm-gc bounded session drains through @driver.Pump to browser DevTools console", async ({
  page,
}) => {
  const errors: string[] = [];
  page.on("pageerror", error => errors.push(error.message));
  await page.goto("/logging");
  expect(
    await page.evaluate(() => (globalThis as any).landerLoggingWasmGc.ready()),
  ).toBe(true);

  let outcome: { steps: number; code: number } = { steps: 0, code: -99 };
  const messages = await captureConsole(page, async () => {
    outcome = await page.evaluate(() =>
      (globalThis as any).landerLoggingWasmGc.runSession(),
    );
  });

  expect(errors).toEqual([]);
  expect(outcome.code).toBe(202);
  expect(outcome.steps).toBeGreaterThan(0);
  expect(messages.map(m => m.type)).toEqual(["info", "warning"]);
  expect(messages[0].args).toHaveLength(1);
  expect(String(messages[0].args[0])).toContain("gc-session-plain");
  expect(messages[1].args).toHaveLength(2);
  expect(String(messages[1].args[0])).toContain("gc-session-structured 🚀 5");
  expect(messages[1].args[1]).toEqual({
    traceId: "gc-t-1",
    emoji: "🚀",
    count: 5,
  });
});
