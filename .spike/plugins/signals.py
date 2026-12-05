"""Signals, closed input and environment of the worker. Usage: signals.py <worker>."""
import os, signal, subprocess, sys, time

worker = sys.argv[1]
windows = os.name == "nt"


def start(env, **more):
    def default_signals():
        signal.signal(signal.SIGINT, signal.SIG_DFL)
        signal.signal(signal.SIGTERM, signal.SIG_DFL)

    if not windows:
        more["preexec_fn"] = default_signals
    return subprocess.Popen([worker], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, env=env, **more)


def u32(v):
    return v.to_bytes(4, "little")


def call(p, op, body):
    p.stdin.write(u32(op) + u32(len(body)) + body)
    p.stdin.flush()
    head = p.stdout.read(8)
    if len(head) < 8:
        return None
    return int.from_bytes(head[:4], "little"), p.stdout.read(int.from_bytes(head[4:], "little"))


failed = False


def report(label, good, detail):
    global failed
    failed = failed or not good
    print("ok  " if good else "FAIL", label, detail, flush=True)


environments = [("empty", {})]
if windows:
    environments.append(("SystemRoot", {"SystemRoot": os.environ["SystemRoot"]}))
for name, env in environments:
    try:
        p = start(env)
        answer = call(p, 1, u32(50))
        p.stdin.close()
        code = p.wait(10)
        report("environment " + name, answer is not None and code == 0, (answer, code, p.stderr.read()))
    except Exception as error:
        report("environment " + name, False, repr(error))

env = environments[-1][1]
if windows:
    # This script runs in its own console, so the events reach only it and its workers.
    import ctypes
    from ctypes import wintypes
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    handler_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.DWORD)
    keep = handler_type(lambda event: True)
    kernel.SetConsoleCtrlHandler(None, False)
    kernel.SetConsoleCtrlHandler(keep, True)
    events = [("CTRL_C", 0), ("CTRL_BREAK", 1)]
    send = lambda p, number: report("event sent", bool(kernel.GenerateConsoleCtrlEvent(number, 0)), number)
else:
    events = [("SIGINT", signal.SIGINT), ("SIGTERM", signal.SIGTERM)]
    send = lambda p, number: p.send_signal(number)
for name, number in events:
    p = start(env)
    call(p, 1, u32(50))
    # The control has no handler, so it must end. Otherwise the test proves nothing.
    sleeper = [sys.executable, "-c", "import signal,time\nsignal.signal(signal.SIGINT, signal.SIG_DFL)\ntime.sleep(20)"]
    control = subprocess.Popen(sleeper)
    time.sleep(1)
    send(p, number)
    if not windows:
        control.send_signal(number)
    time.sleep(1)
    report(name + " control ended", control.poll() is not None, control.poll())
    report(name + " worker stays", p.poll() is None and call(p, 3, bytes(8)) is not None, p.poll())
    p.kill(); p.wait(); control.kill(); control.wait()

event = b"heartbeat.spin"
request = u32(len(event)) + event
for name, body in (("idle", b""), ("stuck", u32(2) + u32(len(request)) + request)):
    p = start(env)
    call(p, 1, u32(50))
    p.stdin.write(body)
    p.stdin.close()
    time.sleep(1)
    report(name + " worker after closed input", (p.poll() == 0) == (name == "idle"), p.poll())
    p.kill(); p.wait()
sys.exit(1 if failed else 0)
