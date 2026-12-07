type ConsoleMethod = "debug" | "info" | "warn" | "error";

export interface ConsoleLike {
  debug?: (...args: unknown[]) => void;
  info?: (...args: unknown[]) => void;
  warn?: (...args: unknown[]) => void;
  error?: (...args: unknown[]) => void;
  log?: (...args: unknown[]) => void;
}

export interface BrowserConsoleWasmImports {
  moonlander_browser_console: {
    begin: (level: number) => void;
    push_text_unit: (unit: number) => void;
    push_data_unit: (unit: number) => void;
    flush: () => void;
    now_ms: () => bigint;
  };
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

function unitsToString(units: number[]): string {
  const chunk = 4096;
  let out = "";
  for (let i = 0; i < units.length; i += chunk) {
    out += String.fromCharCode(...units.slice(i, i + chunk));
  }
  return out;
}

export function createBrowserConsoleImports(
  consoleTarget: ConsoleLike = globalThis.console,
  now: () => number = () => Date.now(),
): BrowserConsoleWasmImports {
  let currentLevel = 2;
  const textUnits: number[] = [];
  const dataUnits: number[] = [];

  return {
    moonlander_browser_console: {
      begin(level: number) {
        currentLevel = level;
        textUnits.length = 0;
        dataUnits.length = 0;
      },
      push_text_unit(unit: number) {
        textUnits.push(unit & 0xffff);
      },
      push_data_unit(unit: number) {
        dataUnits.push(unit & 0xffff);
      },
      flush() {
        try {
          if (!consoleTarget) return;
          const method = methodForLevel(currentLevel);
          const fn = consoleTarget[method] ?? consoleTarget.log;
          if (typeof fn !== "function") return;
          const text = unitsToString(textUnits);
          if (dataUnits.length > 0) {
            const data = JSON.parse(unitsToString(dataUnits));
            fn.call(consoleTarget, text, data);
          } else {
            fn.call(consoleTarget, text);
          }
        } finally {
          textUnits.length = 0;
          dataUnits.length = 0;
        }
      },
      now_ms() {
        return BigInt(Math.trunc(now()));
      },
    },
  };
}
