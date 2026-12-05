#include "moonbit.h"
#ifdef _WIN32
#include <windows.h>
static BOOL WINAPI spike_ignore_event(DWORD e) { (void)e; return TRUE; }
MOONBIT_FFI_EXPORT int32_t spike_ignore_signals(void) { return SetConsoleCtrlHandler(spike_ignore_event, TRUE) ? 0 : 1; }
#else
#include <signal.h>
MOONBIT_FFI_EXPORT int32_t spike_ignore_signals(void) {
  return signal(SIGINT, SIG_IGN) == SIG_ERR || signal(SIGTERM, SIG_IGN) == SIG_ERR;
}
#endif
