/* Send SIGINT and then SIGTERM to a worker of the worker scenarios. */
#include <stdint.h>

#ifndef _WIN32
#include <signal.h>
#include <sys/types.h>
#endif

/* Gives 0 when both signals were sent, -1 when a send failed, and 1 on Windows, where a worker
 * has its own hidden console and no console event of the host reaches it. */
int32_t
lander_test_interrupt(int32_t pid)
{
#ifdef _WIN32
  (void)pid;
  return 1;
#else
  if (kill((pid_t)pid, SIGINT) != 0 || kill((pid_t)pid, SIGTERM) != 0) {
    return -1;
  }
  return 0;
#endif
}
