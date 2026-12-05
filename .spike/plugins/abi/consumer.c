#include "moonlander_plugin.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
extern const moonlander_service *heartbeat_plugin(void);
static uint8_t *al(void *c, uint64_t n) { (void)c; return malloc((size_t)n); }
static void fr(void *c, uint8_t *p) { (void)c; free(p); }
static void lg(void *c, uint32_t l, const uint8_t *t, uint64_t n) { (void)c; (void)l; printf("log %.*s\n", (int)n, (const char *)t); }
static void wk(void *c) { (void)c; }
int main(void) {
  moonlander_host h = {MOONLANDER_ABI_VERSION, sizeof h, 0, al, fr, lg, wk};
  const moonlander_service *s = heartbeat_plugin();
  void *i = 0; moonlander_buffer out = {0, 0};
  if (s->create(&h, &i)) return 1;
  uint8_t req[4] = {50, 0, 0, 0};
  uint32_t r = s->start(i, req, 4, &out);
  printf("start %u %u\n", r, (unsigned)out.length);
  free(out.data); s->destroy(i); return 0;
}
