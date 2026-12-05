/*
 * The signal stub of a worker process (openspec add-service-plugins, WRK-4 and ABI-5).
 *
 * A terminal sends Ctrl-C to each process of its foreground group, and a service manager can send
 * SIGTERM to each process of a unit. The host decides when its worker ends, so the worker ignores
 * SIGINT and SIGTERM, and on Windows the console events CTRL_C_EVENT and CTRL_BREAK_EVENT. The
 * worker ends when its standard input closes or when the host ends it. The stub does no other work.
 */
#ifdef _WIN32
#include <windows.h>

static BOOL WINAPI
ignore_console_event(DWORD event)
{
  return event == CTRL_C_EVENT || event == CTRL_BREAK_EVENT;
}

void
moonlander_worker_ignore_signals(void)
{
  SetConsoleCtrlHandler(ignore_console_event, TRUE);
}
#else
#include <signal.h>
#include <string.h>

void
moonlander_worker_ignore_signals(void)
{
  struct sigaction action;
  memset(&action, 0, sizeof action);
  action.sa_handler = SIG_IGN;
  sigemptyset(&action.sa_mask);
  sigaction(SIGINT, &action, NULL);
  sigaction(SIGTERM, &action, NULL);
}
#endif
