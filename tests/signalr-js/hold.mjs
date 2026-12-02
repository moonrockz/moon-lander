// Hold one connection of @microsoft/signalr 11.x until the server ends it
// (openspec add-signalr-hubs, task 5.4). Usage: hold.mjs <hub URL>
// It writes `connected`, and then `reconnecting` when the Close message permits a
// reconnect and has no error, or `closed` with the error.
import * as signalR from "signalr-11";

const connection = new signalR.HubConnectionBuilder()
  .withUrl(process.argv[2])
  .withAutomaticReconnect([30000])
  .configureLogging(signalR.LogLevel.None)
  .build();
const end = new Promise((resolve) => {
  connection.onreconnecting((error) => resolve(error ? `reconnecting ${error.message}` : "reconnecting"));
  connection.onclose((error) => resolve(`closed ${error?.message ?? ""}`));
});
await connection.start();
await connection.invoke("add", 1, 1);
console.log("connected");
console.log(await end);
process.exit(0);
