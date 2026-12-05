/*
 * C fixture plugins of the native plugin scenarios (openspec add-service-plugins, group 4). Each
 * plugin uses only the generated header, as an author in C does. The entry functions
 * `acme_heartbeat` and `acme_audit` are two plugins in one program; the others are wrong tables,
 * a plugin with a thread and a plugin with large and odd responses.
 */
#include "../../pkgs/plugins/abi/moonlander_plugin.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#else
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#endif
#if defined(__APPLE__)
#include <mach/mach.h>
#endif

/* ---- Helpers ---- */

static uint32_t
respond(const moonlander_host *host, moonlander_buffer *response, uint32_t status, const void *data, uint64_t length)
{
  if (length == 0) {
    response->data = NULL;
    response->length = 0;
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
respond_text(const moonlander_host *host, moonlander_buffer *response, uint32_t status, const char *text)
{
  return respond(host, response, status, text, strlen(text));
}

static void
put_u32(uint8_t *out, uint32_t value)
{
  out[0] = (uint8_t)value;
  out[1] = (uint8_t)(value >> 8);
  out[2] = (uint8_t)(value >> 16);
  out[3] = (uint8_t)(value >> 24);
}

static uint32_t
get_u32(const uint8_t *in)
{
  return (uint32_t)in[0] | ((uint32_t)in[1] << 8) | ((uint32_t)in[2] << 16) | ((uint32_t)in[3] << 24);
}

/* A next step of the contract: 0 idle, 1 wake after millis. */
static void
put_next(uint8_t *out, uint32_t kind, uint32_t millis)
{
  put_u32(out, kind);
  put_u32(out + 4, millis);
}

/* The event name of a handle request, or 0 when the request is too short. */
static int
event_of(const uint8_t *request, uint64_t length, const uint8_t **name, uint32_t *name_length,
         const uint8_t **payload, uint64_t *payload_length)
{
  if (length < 4) {
    return 0;
  }
  uint32_t size = get_u32(request);
  if (size > length - 4) {
    return 0;
  }
  *name = request + 4;
  *name_length = size;
  *payload = request + 4 + size;
  *payload_length = length - 4 - size;
  return 1;
}

static int
event_is(const uint8_t *name, uint32_t length, const char *expected)
{
  return length == strlen(expected) && memcmp(name, expected, length) == 0;
}

static void
log_text(const moonlander_host *host, uint32_t level, const char *text)
{
  host->log(host->context, level, (const uint8_t *)text, strlen(text));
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

/* The number of service functions that ran, for the wrong tables. */
static volatile int32_t function_calls = 0;

int32_t
fixture_function_calls(void)
{
  return function_calls;
}

/* ---- The heartbeat plugin ---- */

typedef struct {
  const moonlander_host *host;
  uint32_t interval;
  uint32_t count;
} Heartbeat;

static uint32_t
heartbeat_create(const moonlander_host *host, void **state)
{
  function_calls += 1;
  Heartbeat *heartbeat = (Heartbeat *)calloc(1, sizeof(Heartbeat));
  if (heartbeat == NULL) {
    return 1;
  }
  heartbeat->host = host;
  *state = heartbeat;
  return 0;
}

static uint32_t
heartbeat_describe(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *heartbeat = (Heartbeat *)state;
  return respond_text(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS,
                      "{\"contract\":1,\"name\":\"heartbeat\",\"version\":\"0.1.0\",\"events\":[\"heartbeat.count\"]}");
}

static uint32_t
heartbeat_next(Heartbeat *heartbeat, moonlander_buffer *response)
{
  uint8_t next[8];
  put_next(next, 1, heartbeat->interval);
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, next, sizeof next);
}

static uint32_t
heartbeat_start(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  Heartbeat *heartbeat = (Heartbeat *)state;
  if (length != 4 || get_u32(request) == 0 || get_u32(request) > INT32_MAX) {
    return respond_text(heartbeat->host, response, MOONLANDER_STATUS_FAILURE, "no interval");
  }
  heartbeat->interval = get_u32(request);
  return heartbeat_next(heartbeat, response);
}

static uint32_t
heartbeat_tick(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *heartbeat = (Heartbeat *)state;
  heartbeat->count += 1;
  return heartbeat_next(heartbeat, response);
}

static uint32_t
heartbeat_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  Heartbeat *heartbeat = (Heartbeat *)state;
  const uint8_t *name, *payload;
  uint32_t name_length;
  uint64_t payload_length;
  if (!event_of(request, length, &name, &name_length, &payload, &payload_length) ||
      !event_is(name, name_length, "heartbeat.count")) {
    return respond_text(heartbeat->host, response, MOONLANDER_STATUS_FAILURE, "unknown event");
  }
  if (payload_length != 0) {
    log_text(heartbeat->host, MOONLANDER_LOG_WARN, "bad payload");
    return respond_text(heartbeat->host, response, MOONLANDER_STATUS_REJECTED, "bad payload");
  }
  uint8_t reply[32];
  put_next(reply, 1, heartbeat->interval);
  int digits = snprintf((char *)reply + 8, sizeof reply - 8, "%u", heartbeat->count);
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, reply, 8 + (uint64_t)digits);
}

static uint32_t
heartbeat_stop(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *heartbeat = (Heartbeat *)state;
  char text[64];
  snprintf(text, sizeof text, "stopped after %u beats", heartbeat->count);
  log_text(heartbeat->host, MOONLANDER_LOG_INFO, text);
  /* An empty response with no data pointer. */
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, NULL, 0);
}

static void
heartbeat_destroy(void *state)
{
  free(state);
}

static const moonlander_service heartbeat_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), heartbeat_create, heartbeat_describe,
  heartbeat_start,        heartbeat_handle,           heartbeat_tick,   heartbeat_stop,
  heartbeat_destroy,
};

const moonlander_service *
acme_heartbeat(void)
{
  return &heartbeat_service;
}

/* ---- The audit plugin: a second plugin in the same program ---- */

static uint32_t
audit_describe(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *audit = (Heartbeat *)state;
  return respond_text(audit->host, response, MOONLANDER_STATUS_SUCCESS,
                      "{\"contract\":1,\"name\":\"audit\",\"version\":\"0.2.0\",\"events\":[\"audit.record\"]}");
}

static uint32_t
audit_idle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  uint8_t next[8];
  put_next(next, 0, 0);
  return respond(((Heartbeat *)state)->host, response, MOONLANDER_STATUS_SUCCESS, next, sizeof next);
}

/* Each record adds one, and the reply is the number of records. */
static uint32_t
audit_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *audit = (Heartbeat *)state;
  audit->count += 1;
  uint8_t reply[32];
  put_next(reply, 0, 0);
  int digits = snprintf((char *)reply + 8, sizeof reply - 8, "%u", audit->count);
  return respond(audit->host, response, MOONLANDER_STATUS_SUCCESS, reply, 8 + (uint64_t)digits);
}

static uint32_t
audit_stop(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  (void)state;
  response->data = NULL;
  response->length = 0;
  return MOONLANDER_STATUS_SUCCESS;
}

static const moonlander_service audit_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), heartbeat_create, audit_describe, audit_idle,
  audit_handle,           audit_idle,                 audit_stop,       heartbeat_destroy,
};

const moonlander_service *
acme_audit(void)
{
  return &audit_service;
}

/* ---- Wrong tables: the heartbeat table with one change ---- */

static moonlander_service changed_service;

const moonlander_service *
fixture_with_version(uint32_t version)
{
  changed_service = heartbeat_service;
  changed_service.abi_version = version;
  return &changed_service;
}

const moonlander_service *
fixture_with_size(uint32_t size)
{
  changed_service = heartbeat_service;
  changed_service.struct_size = size;
  return &changed_service;
}

/* The heartbeat table with no function at `index`: 0 create, 1 to 5 the operations in the order of
   the MOONLANDER_OPERATION values, 6 destroy. */
const moonlander_service *
fixture_without(int32_t index)
{
  changed_service = heartbeat_service;
  switch (index) {
  case 0:
    changed_service.create = NULL;
    break;
  case 1:
    changed_service.describe = NULL;
    break;
  case 2:
    changed_service.start = NULL;
    break;
  case 3:
    changed_service.handle = NULL;
    break;
  case 4:
    changed_service.tick = NULL;
    break;
  case 5:
    changed_service.stop = NULL;
    break;
  default:
    changed_service.destroy = NULL;
    break;
  }
  return &changed_service;
}

const moonlander_service *
fixture_null_table(void)
{
  return NULL;
}

/* A version 1 table of a later library, with a field that the host does not know. */
typedef struct {
  moonlander_service service;
  void (*later)(void *);
} LargerService;

static LargerService larger_service;

const moonlander_service *
fixture_larger_table(void)
{
  larger_service.service = heartbeat_service;
  larger_service.service.struct_size = sizeof(LargerService);
  larger_service.later = heartbeat_destroy;
  return &larger_service.service;
}

/* A failed create can log why it failed. */
static uint32_t
failing_create(const moonlander_host *host, void **state)
{
  (void)state;
  function_calls += 1;
  log_text(host, MOONLANDER_LOG_ERROR, "settings file missing");
  return 7;
}

static int32_t failing_destroys = 0;

static void
failing_destroy(void *state)
{
  (void)state;
  failing_destroys += 1;
}

static moonlander_service failing_service;

const moonlander_service *
fixture_failing_create(void)
{
  failing_service = heartbeat_service;
  failing_service.create = failing_create;
  failing_service.destroy = failing_destroy;
  return &failing_service;
}

int32_t
fixture_failing_destroys(void)
{
  return failing_destroys;
}

/* ---- A plugin with a thread that asks for ticks ---- */

typedef struct {
  const moonlander_host *host;
  uint32_t ticks;
  uint32_t delay;
  int running;
#ifdef _WIN32
  HANDLE thread;
#else
  pthread_t thread;
#endif
} Waker;

static uint32_t
waker_create(const moonlander_host *host, void **state)
{
  Waker *waker = (Waker *)calloc(1, sizeof(Waker));
  if (waker == NULL) {
    return 1;
  }
  waker->host = host;
  *state = waker;
  return 0;
}

static uint32_t
waker_describe(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  return respond_text(((Waker *)state)->host, response, MOONLANDER_STATUS_SUCCESS,
                      "{\"contract\":1,\"name\":\"waker\",\"version\":\"0.1.0\","
                      "\"events\":[\"waker.later\",\"waker.burst\",\"waker.count\"]}");
}

static uint32_t
waker_idle(Waker *waker, moonlander_buffer *response, const char *reply)
{
  uint8_t bytes[40];
  put_next(bytes, 0, 0);
  size_t length = strlen(reply);
  memcpy(bytes + 8, reply, length);
  return respond(waker->host, response, MOONLANDER_STATUS_SUCCESS, bytes, 8 + length);
}

static uint32_t
waker_start(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  return waker_idle((Waker *)state, response, "");
}

static uint32_t
waker_tick(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Waker *waker = (Waker *)state;
  waker->ticks += 1;
  return waker_idle(waker, response, "");
}

/* The thread of `waker.later`: one wake request after the delay. */
#ifdef _WIN32
static DWORD WINAPI
later_thread(LPVOID argument)
#else
static void *
later_thread(void *argument)
#endif
{
  Waker *waker = (Waker *)argument;
  sleep_millis(waker->delay);
  waker->host->wake(waker->host->context);
  return 0;
}

/* The thread of `waker.burst`: 100 wake requests at once. */
#ifdef _WIN32
static DWORD WINAPI
burst_thread(LPVOID argument)
#else
static void *
burst_thread(void *argument)
#endif
{
  Waker *waker = (Waker *)argument;
  for (int i = 0; i < 100; i++) {
    waker->host->wake(waker->host->context);
  }
  return 0;
}

static void
waker_join(Waker *waker)
{
  if (!waker->running) {
    return;
  }
#ifdef _WIN32
  WaitForSingleObject(waker->thread, INFINITE);
  CloseHandle(waker->thread);
#else
  pthread_join(waker->thread, NULL);
#endif
  waker->running = 0;
}

#ifdef _WIN32
typedef LPTHREAD_START_ROUTINE ThreadMain;
#else
typedef void *(*ThreadMain)(void *);
#endif

static int
waker_spawn(Waker *waker, ThreadMain main)
{
  waker_join(waker);
#ifdef _WIN32
  waker->thread = CreateThread(NULL, 0, main, waker, 0, NULL);
  waker->running = waker->thread != NULL;
#else
  waker->running = pthread_create(&waker->thread, NULL, main, waker) == 0;
#endif
  return waker->running;
}

static uint32_t
waker_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  Waker *waker = (Waker *)state;
  const uint8_t *name, *payload;
  uint32_t name_length;
  uint64_t payload_length;
  if (!event_of(request, length, &name, &name_length, &payload, &payload_length)) {
    return respond_text(waker->host, response, MOONLANDER_STATUS_FAILURE, "bad request");
  }
  if (event_is(name, name_length, "waker.later")) {
    /* The payload is the delay in milliseconds as a u32. */
    waker->delay = payload_length == 4 ? get_u32(payload) : 30;
    if (!waker_spawn(waker, later_thread)) {
      return respond_text(waker->host, response, MOONLANDER_STATUS_FAILURE, "no thread");
    }
    return waker_idle(waker, response, "");
  }
  if (event_is(name, name_length, "waker.burst")) {
    /* All 100 requests come during this call. */
    if (!waker_spawn(waker, burst_thread)) {
      return respond_text(waker->host, response, MOONLANDER_STATUS_FAILURE, "no thread");
    }
    waker_join(waker);
    return waker_idle(waker, response, "");
  }
  char count[16];
  snprintf(count, sizeof count, "%u", waker->ticks);
  return waker_idle(waker, response, count);
}

static uint32_t
waker_stop(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  (void)state;
  response->data = NULL;
  response->length = 0;
  return MOONLANDER_STATUS_SUCCESS;
}

/* The plugin ends its thread before destroy returns. */
static void
waker_destroy(void *state)
{
  Waker *waker = (Waker *)state;
  waker_join(waker);
  free(waker);
}

static const moonlander_service waker_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), waker_create, waker_describe, waker_start,
  waker_handle,           waker_tick,                 waker_stop,   waker_destroy,
};

const moonlander_service *
fixture_waker(void)
{
  return &waker_service;
}

/* ---- A plugin with large and odd responses; it uses the operation code as the case ---- */

static uint32_t
bytes_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  const moonlander_host *host = ((Heartbeat *)state)->host;
  const uint8_t *name, *payload;
  uint32_t name_length;
  uint64_t payload_length;
  if (!event_of(request, length, &name, &name_length, &payload, &payload_length)) {
    return respond_text(host, response, MOONLANDER_STATUS_FAILURE, "bad request");
  }
  if (event_is(name, name_length, "bytes.large")) {
    /* 1 MiB, each byte written, so the memory is in use. */
    uint64_t size = 1024 * 1024;
    uint8_t *data = host->alloc(host->context, size);
    if (data == NULL) {
      return MOONLANDER_STATUS_FAILURE;
    }
    for (uint64_t i = 0; i < size; i++) {
      data[i] = (uint8_t)i;
    }
    response->data = data;
    response->length = size;
    return MOONLANDER_STATUS_SUCCESS;
  }
  if (event_is(name, name_length, "bytes.empty")) {
    response->data = NULL;
    response->length = 0;
    return MOONLANDER_STATUS_SUCCESS;
  }
  if (event_is(name, name_length, "bytes.lost")) {
    response->data = NULL;
    response->length = 5;
    return MOONLANDER_STATUS_SUCCESS;
  }
  if (event_is(name, name_length, "bytes.status")) {
    return respond_text(host, response, 9, "odd");
  }
  if (event_is(name, name_length, "bytes.unused")) {
    /* Memory of alloc that the plugin gives back with free. */
    uint8_t *data = host->alloc(host->context, 64);
    host->free(host->context, data);
    return respond(host, response, MOONLANDER_STATUS_SUCCESS, NULL, 0);
  }
  return respond_text(host, response, MOONLANDER_STATUS_FAILURE, "unknown event");
}

static const moonlander_service bytes_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), heartbeat_create, audit_describe, audit_idle,
  bytes_handle,           audit_idle,                 audit_stop,       heartbeat_destroy,
};

const moonlander_service *
fixture_bytes(void)
{
  return &bytes_service;
}

/* The size of a memory page in bytes. */
int64_t
fixture_page_size(void)
{
#ifdef _WIN32
  SYSTEM_INFO info;
  GetSystemInfo(&info);
  return (int64_t)info.dwPageSize;
#else
  return (int64_t)sysconf(_SC_PAGESIZE);
#endif
}

/* The resident memory of the process in bytes, or -1. On Linux the test reads /proc/self/statm
   itself, so the fixture does no file work. */
int64_t
fixture_resident_bytes(void)
{
#if defined(_WIN32)
  PROCESS_MEMORY_COUNTERS counters;
  if (!K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof counters)) {
    return -1;
  }
  return (int64_t)counters.WorkingSetSize;
#elif defined(__APPLE__)
  mach_task_basic_info_data_t info;
  mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
  if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) {
    return -1;
  }
  return (int64_t)info.resident_size;
#else
  return -1;
#endif
}
