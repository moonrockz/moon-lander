// WebSocket transport of the js SignalR client (openspec add-signalr-hubs, CLI-1).
// It uses only the global WebSocket of browsers, Node.js and Bun, and imports
// nothing. scripts/build-websocket-adapter.mbtx bundles this entry point into
// pkgs/signalr/client/websocket.generated.js.mbt.

export interface Socket {
  // Wait for the next message. Resolves 1 when a message can be taken, and 0
  // when the WebSocket closed and no message is left, or when signal aborts.
  next(signal: AbortSignal): Promise<number>;
  // Take the next message. Call it only after next() resolved 1.
  take(): string;
  send(text: string): void;
  close(): void;
}

// The global WebSocket of Node.js and Bun takes request headers as a
// non-standard option. A browser does not, and neither does a page in a desktop
// shell that also has a process global, so a document means no headers.
type HeaderWebSocket = new (
  url: string,
  options: { headers: Record<string, string> },
) => WebSocket;

// 1 when the WebSocket of this host can send an Authorization header, else 0.
export function supportsHeaders(): number {
  const host = globalThis as {
    document?: unknown;
    process?: { versions?: { node?: string; bun?: string } };
  };
  const versions = host.process?.versions;
  const server = versions?.node !== undefined || versions?.bun !== undefined;
  return server && host.document === undefined ? 1 : 0;
}

// Open a WebSocket at url. A token that is not empty goes into the
// Authorization header; pass one only when supportsHeaders() gives 1. Resolves
// when the WebSocket is open; rejects when it fails to open. When signal aborts
// before that, the WebSocket closes.
export function open(url: string, token: string, signal: AbortSignal): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const ws =
      token === ""
        ? new WebSocket(url)
        : new (WebSocket as unknown as HeaderWebSocket)(url, {
            headers: { Authorization: `Bearer ${token}` },
          });
    ws.binaryType = "arraybuffer";
    const queue: string[] = [];
    let closed = false;
    let opened = false;
    let waiter: ((ready: number) => void) | null = null;
    const wake = () => {
      if (waiter !== null) {
        const resolveNext = waiter;
        waiter = null;
        resolveNext(queue.length > 0 ? 1 : 0);
      }
    };
    ws.onmessage = (event: MessageEvent) => {
      const data = event.data;
      queue.push(typeof data === "string" ? data : new TextDecoder().decode(data));
      wake();
    };
    ws.onclose = (event: CloseEvent) => {
      closed = true;
      wake();
      if (!opened) reject(new Error(`The WebSocket closed with code ${event.code}`));
    };
    ws.onerror = () => {
      // The URL can hold the access token, so the error does not name it.
      if (!opened) reject(new Error("The WebSocket failed to open"));
    };
    const abort = () => {
      ws.close();
      reject(new Error("The start of the WebSocket was cancelled"));
    };
    signal.addEventListener("abort", abort, { once: true });
    ws.onopen = () => {
      opened = true;
      signal.removeEventListener("abort", abort);
      resolve({
        next: (nextSignal: AbortSignal) => {
          if (queue.length > 0) return Promise.resolve(1);
          if (closed || nextSignal.aborted) return Promise.resolve(0);
          return new Promise<number>((resolveNext) => {
            waiter = resolveNext;
            nextSignal.addEventListener("abort", wake, { once: true });
          });
        },
        take: () => queue.shift() ?? "",
        send: (text: string) => ws.send(text),
        close: () => ws.close(1000),
      });
    };
  });
}
