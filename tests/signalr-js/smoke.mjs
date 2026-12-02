// Smoke test of a Moon-Lander hub server with the stock @microsoft/signalr client.
// Usage: node smoke.mjs <hub URL> [signalr-10 | signalr-11]
// It invokes add(2, 3), echo("héllo") and the stream counter(3), and writes "ok".
const [url, client = "signalr-11"] = process.argv.slice(2);
const signalR = await import(client);

const fail = (message) => {
  console.error(`${client}: ${message}`);
  process.exit(1);
};

const connection = new signalR.HubConnectionBuilder()
  .withUrl(url)
  .configureLogging(signalR.LogLevel.Warning)
  .build();
await connection.start();

const sum = await connection.invoke("add", 2, 3);
if (sum !== 5) fail(`add(2, 3) gave ${sum}`);

const echo = await connection.invoke("echo", "héllo");
if (echo !== "héllo") fail(`echo gave ${echo}`);

const items = [];
await new Promise((resolve, reject) => {
  connection.stream("counter", 3).subscribe({
    next: (item) => items.push(item),
    complete: resolve,
    error: reject,
  });
});
if (JSON.stringify(items) !== "[1,2,3]") fail(`counter(3) gave ${JSON.stringify(items)}`);

await connection.stop();
console.log(`ok ${client}`);
