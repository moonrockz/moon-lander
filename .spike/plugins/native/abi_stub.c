#include "moonbit.h"
#include "moonlander_plugin.h"
#include <stdlib.h>
#include <string.h>

#ifdef _MSC_VER
#include <windows.h>
typedef volatile LONG flag_t;
#define FLAG_SET(f) InterlockedExchange((f), 1)
#define FLAG_TAKE(f) InterlockedExchange((f), 0)
#else
typedef int flag_t;
#define FLAG_SET(f) __atomic_store_n((f), 1, __ATOMIC_SEQ_CST)
#define FLAG_TAKE(f) __atomic_exchange_n((f), 0, __ATOMIC_SEQ_CST)
#endif

typedef struct {
  moonlander_host host;
  const moonlander_service *service;
  void *instance;
  flag_t wake;
  char log[4096];
  size_t log_length;
  moonlander_buffer out;
} plugin_t;

static uint8_t *host_alloc(void *c, uint64_t n) { (void)c; return malloc(n ? (size_t)n : 1); }
static void host_free(void *c, uint8_t *p) { (void)c; free(p); }
static void host_wake(void *c) { FLAG_SET(&((plugin_t *)c)->wake); }
static void host_log(void *c, uint32_t level, const uint8_t *text, uint64_t n) {
  plugin_t *p = c;
  (void)level;
  if (n > sizeof p->log - p->log_length) n = sizeof p->log - p->log_length;
  memcpy(p->log + p->log_length, text, (size_t)n);
  p->log_length += (size_t)n;
}

MOONBIT_FFI_EXPORT plugin_t *spike_open(const moonlander_service *s) {
  if (s->abi_version != MOONLANDER_ABI_VERSION || s->struct_size < sizeof *s) return NULL;
  plugin_t *p = calloc(1, sizeof *p);
  if (!p) return NULL;
  p->service = s;
  p->host.abi_version = MOONLANDER_ABI_VERSION;
  p->host.struct_size = sizeof p->host;
  p->host.context = p;
  p->host.alloc = host_alloc;
  p->host.free = host_free;
  p->host.log = host_log;
  p->host.wake = host_wake;
  if (s->create(&p->host, &p->instance) != 0) { free(p); return NULL; }
  return p;
}
MOONBIT_FFI_EXPORT int32_t spike_is_null(void *p) { return p == NULL; }
MOONBIT_FFI_EXPORT int32_t spike_call(plugin_t *p, int32_t op, moonbit_bytes_t request, int32_t length) {
  const moonlander_service *s = p->service;
  uint32_t (*f)(void *, const uint8_t *, uint64_t, moonlander_buffer *) =
      op == 0 ? s->describe : op == 1 ? s->start : op == 2 ? s->handle : op == 3 ? s->tick : s->stop;
  p->out.data = NULL;
  p->out.length = 0;
  return (int32_t)f(p->instance, request, (uint64_t)length, &p->out);
}
MOONBIT_FFI_EXPORT moonbit_bytes_t spike_take_out(plugin_t *p) {
  moonbit_bytes_t b = moonbit_make_bytes((int32_t)p->out.length, 0);
  if (p->out.length) memcpy(b, p->out.data, (size_t)p->out.length);
  free(p->out.data);
  p->out.data = NULL;
  p->out.length = 0;
  return b;
}
MOONBIT_FFI_EXPORT moonbit_bytes_t spike_take_log(plugin_t *p) {
  moonbit_bytes_t b = moonbit_make_bytes((int32_t)p->log_length, 0);
  memcpy(b, p->log, p->log_length);
  p->log_length = 0;
  return b;
}
MOONBIT_FFI_EXPORT int32_t spike_take_wake(plugin_t *p) { return FLAG_TAKE(&p->wake); }
MOONBIT_FFI_EXPORT void spike_close(plugin_t *p) { p->service->destroy(p->instance); free(p); }
