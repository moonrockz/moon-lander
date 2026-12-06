// The Node.js host of the host-pump fixture (task add-runtime-scheduler
// 4.3). It owns the loop: it starts the main task, waits with `setTimeout`,
// puts one event into the queue from sync code, and reads the result.
//
// Usage: node host.mjs <path to pump.wasm>

import { readFile } from "node:fs/promises";

function fail(message) {
  console.error(`❌ ${message}`);
  process.exit(1);
}

const path = process.argv[2];
if (!path) fail("usage: node host.mjs <path to pump.wasm>");
const bytes = await readFile(path);
const { instance } = await WebAssembly.instantiate(bytes, {});
const { start, step, put_event, result_code } = instance.exports;

start();

// Scenario "A timer through the host" and "The step does not block": the
// first step returns at once and reports a wait until time 20.
const first = step(0);
if (first !== 20) fail(`the first step must report a wait until 20, got ${first}`);

// The host waits with its own timer, then steps at the reported time.
await new Promise((resolve) => setTimeout(resolve, 25));
const second = step(25);
if (second !== -2) {
  fail(`the second step must be idle while the task waits for the queue, got ${second}`);
}
if (result_code() !== -1) fail("the main task must still run after the timer");

// Scenario "An event from the host": a sync put, then a step.
if (put_event(7) !== 1) fail("the queue must take the event");
const third = step(25);
if (third !== -2) fail(`the third step must be idle after the main task ends, got ${third}`);
const result = result_code();
if (result !== 107) fail(`the result must be 107, got ${result}`);

console.log("✅ host pump drove the timer and the queue event");
