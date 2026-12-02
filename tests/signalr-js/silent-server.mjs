// A WebSocket server that stops answering (openspec add-signalr-hubs, group 7). No
// stock server does this, so it speaks the few needed bytes of RFC 6455 itself.
// Usage: silent-server.mjs <port>
//
//   /mute   accepts the WebSocket and sends nothing, also no handshake response
//   /quiet  answers the handshake and then sends nothing
import { createHash } from "node:crypto";
import { createServer } from "node:http";

const accept = (key) =>
  createHash("sha1").update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest("base64");

const server = createServer((request, response) => {
  // The readiness probe of the suite asks for a negotiate response.
  response.setHeader("content-type", "application/json");
  response.end('{"negotiateVersion":1,"connectionId":"c","connectionToken":"t","availableTransports":[]}');
});
server.on("upgrade", (request, socket) => {
  socket.on("error", () => {});
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
      `Sec-WebSocket-Accept: ${accept(request.headers["sec-websocket-key"])}\r\n\r\n`,
  );
  if (request.url.startsWith("/quiet")) {
    // One unmasked text frame with the empty handshake response.
    socket.once("data", () => socket.write(Buffer.from([0x81, 3, 0x7b, 0x7d, 0x1e])));
  }
  socket.on("data", () => {});
});
server.listen(Number(process.argv[2]), "127.0.0.1");
