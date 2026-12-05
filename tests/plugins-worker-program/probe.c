/*
 * The probe plugin of the worker scenarios (openspec add-service-plugins, group 5). It runs in
 * a worker process, and each event does one thing that a plugin in a worker can do: wait, never
 * return, crash, write to standard output or standard error, or read the environment.
 */
#include "../../pkgs/plugins/abi/moonlander_plugin.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#include <process.h>
#else
#include <time.h>
#include <unistd.h>
#endif

typedef struct {
  const moonlander_host *host;
  int hang_in_stop;
} Probe;

static uint32_t
respond(const moonlander_host *host, moonlander_buffer *response, uint32_t status, const void *data, uint64_t length)
{
  response->data = NULL;
  response->length = 0;
  if (length == 0) {
    return status;
  }
  uint8_t *bytes = host->alloc(host->context, length);
  if (bytes == NULL) {
    return MOONLANDER_STATUS_FAILURE;
  }
  memcpy(bytes, data, (size_t)length);
  response->data = bytes;
  response->length = length;
  return status;
}

static uint32_t
get_u32(const uint8_t *in)
{
  return (uint32_t)in[0] | ((uint32_t)in[1] << 8) | ((uint32_t)in[2] << 16) | ((uint32_t)in[3] << 24);
}

/* The next step "idle": kind 0 and no time. */
static const uint8_t idle[8] = {0, 0, 0, 0, 0, 0, 0, 0};

/* A handled reply: the next step "idle" and `text`. */
static uint32_t
handled(Probe *probe, moonlander_buffer *response, const char *text, size_t length)
{
  uint8_t reply[512];
  if (length > sizeof reply - 8) {
    length = sizeof reply - 8;
  }
  memcpy(reply, idle, 8);
  memcpy(reply + 8, text, length);
  return respond(probe->host, response, MOONLANDER_STATUS_SUCCESS, reply, 8 + length);
}

static void
sleep_millis(uint32_t millis)
{
#ifdef _WIN32
  Sleep(millis);
#else
  struct timespec time = {(time_t)(millis / 1000), (long)(millis % 1000) * 1000000L};
  nanosleep(&time, NULL);
#endif
}

static uint32_t
probe_create(const moonlander_host *host, void **state)
{
  Probe *probe = (Probe *)calloc(1, sizeof(Probe));
  if (probe == NULL) {
    return 1;
  }
  probe->host = host;
  *state = probe;
  return 0;
}

static uint32_t
probe_describe(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  static const char text[] =
      "{\"contract\":1,\"name\":\"probe\",\"version\":\"0.1.0\",\"events\":[\"probe.sleep\",\"probe.stuck\","
      "\"probe.crash\",\"probe.stdout\",\"probe.stderr\",\"probe.env\",\"probe.pid\",\"probe.hang-stop\"]}";
  return respond(((Probe *)state)->host, response, MOONLANDER_STATUS_SUCCESS, text, sizeof text - 1);
}

static uint32_t
probe_idle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  return respond(((Probe *)state)->host, response, MOONLANDER_STATUS_SUCCESS, idle, sizeof idle);
}

static int
event_is(const uint8_t *name, uint32_t length, const char *expected)
{
  return length == strlen(expected) && memcmp(name, expected, length) == 0;
}

static uint32_t
probe_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  Probe *probe = (Probe *)state;
  if (length < 4 || get_u32(request) > length - 4) {
    static const char text[] = "no event";
    return respond(probe->host, response, MOONLANDER_STATUS_FAILURE, text, sizeof text - 1);
  }
  uint32_t name_length = get_u32(request);
  const uint8_t *name = request + 4;
  const uint8_t *payload = name + name_length;
  size_t payload_length = (size_t)(length - 4 - name_length);
  char text[256];
  size_t text_length = payload_length < sizeof text - 1 ? payload_length : sizeof text - 1;
  memcpy(text, payload, text_length);
  text[text_length] = 0;

  if (event_is(name, name_length, "probe.sleep")) {
    /* The payload is the time in milliseconds as decimal text. */
    sleep_millis((uint32_t)strtoul(text, NULL, 10));
    return handled(probe, response, "slept", 5);
  }
  if (event_is(name, name_length, "probe.stuck")) {
    volatile uint64_t turns = 0;
    for (;;) {
      turns += 1;
    }
  }
  if (event_is(name, name_length, "probe.crash")) {
    /* Read an invalid address. */
    volatile int *address = (volatile int *)(uintptr_t)8;
    return handled(probe, response, "unreachable", (size_t)*address);
  }
  if (event_is(name, name_length, "probe.stdout")) {
    fputs("plain text from the plugin\n", stdout);
    fflush(stdout);
    return handled(probe, response, "written", 7);
  }
  if (event_is(name, name_length, "probe.stderr")) {
    /* The payload is the text; "long" writes a line of 10000 characters. */
    if (strcmp(text, "long") == 0) {
      for (int index = 0; index < 10000; index += 1) {
        fputc('x', stderr);
      }
      fputc('\n', stderr);
    } else {
      fputs(text, stderr);
      fputc('\n', stderr);
    }
    fflush(stderr);
    return handled(probe, response, "written", 7);
  }
  if (event_is(name, name_length, "probe.env")) {
    const char *value = getenv(text);
    if (value == NULL) {
      static const char unset[] = "unset";
      return respond(probe->host, response, MOONLANDER_STATUS_REJECTED, unset, sizeof unset - 1);
    }
    return handled(probe, response, value, strlen(value));
  }
  if (event_is(name, name_length, "probe.pid")) {
#ifdef _WIN32
    int written = snprintf(text, sizeof text, "%d", _getpid());
#else
    int written = snprintf(text, sizeof text, "%d", (int)getpid());
#endif
    return handled(probe, response, text, (size_t)written);
  }
  if (event_is(name, name_length, "probe.hang-stop")) {
    probe->hang_in_stop = 1;
    return handled(probe, response, "armed", 5);
  }
  static const char unknown[] = "unknown event";
  return respond(probe->host, response, MOONLANDER_STATUS_FAILURE, unknown, sizeof unknown - 1);
}

static uint32_t
probe_stop(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Probe *probe = (Probe *)state;
  if (probe->hang_in_stop) {
    for (;;) {
      sleep_millis(1000);
    }
  }
  static const char text[] = "probe stopped";
  probe->host->log(probe->host->context, MOONLANDER_LOG_INFO, (const uint8_t *)text, sizeof text - 1);
  response->data = NULL;
  response->length = 0;
  return MOONLANDER_STATUS_SUCCESS;
}

static void
probe_destroy(void *state)
{
  free(state);
}

static const moonlander_service probe_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), probe_create, probe_describe, probe_idle,
  probe_handle,           probe_idle,                 probe_stop,   probe_destroy,
};

const moonlander_service *
fixture_probe(void)
{
  return &probe_service;
}
