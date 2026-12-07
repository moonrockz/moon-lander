type ConsoleMethod = "debug" | "info" | "warn" | "error";

interface ConsoleLike {
  debug?: (...args: unknown[]) => void;
  info?: (...args: unknown[]) => void;
  warn?: (...args: unknown[]) => void;
  error?: (...args: unknown[]) => void;
  log?: (...args: unknown[]) => void;
}

function methodForLevel(level: number): ConsoleMethod {
  switch (level) {
    case 0:
    case 1:
      return "debug";
    case 2:
      return "info";
    case 3:
      return "warn";
    case 4:
    case 5:
      return "error";
    default:
      return "info";
  }
}

export function emit(level: number, text: string, dataJson: string): void {
  const target: ConsoleLike | undefined = globalThis.console;
  if (!target) return;
  const method = methodForLevel(level);
  const fn = target[method] ?? target.log;
  if (typeof fn !== "function") return;
  if (dataJson.length > 0) {
    fn.call(target, text, JSON.parse(dataJson));
  } else {
    fn.call(target, text);
  }
}

export function nowMs(): number {
  return Date.now();
}
