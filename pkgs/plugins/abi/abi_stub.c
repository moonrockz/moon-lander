/*
 * The C stub of the native plugin transport (openspec add-service-plugins, ABI-2, ABI-4 and ABI-5).
 *
 * It reads the service table, calls its function pointers, gives the host table (an allocator, a
 * log function and a wake function), keeps the log entries of a call in a buffer and the wake
 * requests in one atomic flag, and copies bytes. MoonBit reads the buffer and the flag after a
 * call, so no C code calls a MoonBit function and no MoonBit object crosses to the plugin. The
 * stub does no other process or file work.
 */
#include "moonbit.h"
#include "moonlander_plugin.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if defined(_MSC_VER) && !defined(__clang__)
#include <intrin.h>
static void
flag_set(volatile long *flag)
{
  _InterlockedExchange(flag, 1);
}
static int32_t
flag_take(volatile long *flag)
{
  return (int32_t)_InterlockedExchange(flag, 0);
}
#else
static void
flag_set(volatile long *flag)
{
  __atomic_store_n(flag, 1, __ATOMIC_SEQ_CST);
}
static int32_t
flag_take(volatile long *flag)
{
  return (int32_t)__atomic_exchange_n(flag, 0, __ATOMIC_SEQ_CST);
}
#endif

/* ---- The service table ---- */

int32_t
moonlander_abi_table_is_null(const moonlander_service *table)
{
  return table == NULL;
}

uint32_t
moonlander_abi_table_version(const moonlander_service *table)
{
  return table->abi_version;
}

uint32_t
moonlander_abi_table_size(const moonlander_service *table)
{
  return table->struct_size;
}

/* Whether the function with this index is present: 0 create, 1 to 5 the operations in the order
   of the MOONLANDER_OPERATION values, 6 destroy. Only call it after the size check. */
int32_t
moonlander_abi_table_has(const moonlander_service *table, int32_t index)
{
  switch (index) {
  case 0:
    return table->create != NULL;
  case 1:
    return table->describe != NULL;
  case 2:
    return table->start != NULL;
  case 3:
    return table->handle != NULL;
  case 4:
    return table->tick != NULL;
  case 5:
    return table->stop != NULL;
  case 6:
    return table->destroy != NULL;
  default:
    return 0;
  }
}

/* ---- One instance ---- */

typedef struct {
  uint32_t level;
  uint8_t *text;
  uint64_t length;
} LogEntry;

typedef struct {
  moonlander_host host;
  const moonlander_service *service;
  void *state;
  uint32_t create_status;
  int32_t live;
  volatile long wake;
  moonlander_buffer response;
  /* 0 the response is good, 1 it has a length and no data, 2 it is longer than MoonBit bytes. */
  int32_t response_state;
  LogEntry *entries;
  int32_t entry_count;
  int32_t entry_capacity;
} Instance;

/* The MoonBit object that owns an instance. The instance has its own allocation, because the
   plugin keeps the address of its host table. */
typedef struct {
  Instance *instance;
} InstanceObject;

static uint8_t *
host_alloc(void *context, uint64_t size)
{
  (void)context;
  if (size > SIZE_MAX) {
    return NULL;
  }
  return (uint8_t *)malloc(size == 0 ? 1 : (size_t)size);
}

static void
host_free(void *context, uint8_t *data)
{
  (void)context;
  free(data);
}

static void
host_log(void *context, uint32_t level, const uint8_t *text, uint64_t length)
{
  Instance *instance = (Instance *)context;
  if (length > INT32_MAX || (length > 0 && text == NULL)) {
    return;
  }
  if (instance->entry_count == instance->entry_capacity) {
    int32_t capacity = instance->entry_capacity == 0 ? 8 : instance->entry_capacity * 2;
    LogEntry *entries = (LogEntry *)realloc(instance->entries, sizeof(LogEntry) * (size_t)capacity);
    if (entries == NULL) {
      return;
    }
    instance->entries = entries;
    instance->entry_capacity = capacity;
  }
  uint8_t *copy = (uint8_t *)malloc(length == 0 ? 1 : (size_t)length);
  if (copy == NULL) {
    return;
  }
  if (length > 0) {
    memcpy(copy, text, (size_t)length);
  }
  instance->entries[instance->entry_count].level = level;
  instance->entries[instance->entry_count].text = copy;
  instance->entries[instance->entry_count].length = length;
  instance->entry_count += 1;
}

static void
host_wake(void *context)
{
  flag_set(&((Instance *)context)->wake);
}

static void
clear_response(Instance *instance)
{
  free(instance->response.data);
  instance->response.data = NULL;
  instance->response.length = 0;
  instance->response_state = 0;
}

static void
clear_log(Instance *instance)
{
  for (int32_t i = 0; i < instance->entry_count; i++) {
    free(instance->entries[i].text);
  }
  instance->entry_count = 0;
}

/* Ends an instance: destroy runs once, after a create that succeeded. */
static void
end_instance(Instance *instance)
{
  if (instance->live) {
    instance->live = 0;
    instance->service->destroy(instance->state);
  }
  clear_response(instance);
  clear_log(instance);
}

static void
finalize_instance(void *self)
{
  InstanceObject *object = (InstanceObject *)self;
  if (object->instance != NULL) {
    end_instance(object->instance);
    free(object->instance->entries);
    free(object->instance);
    object->instance = NULL;
  }
}

/* Makes an instance and calls create. MoonBit reads the status of create. */
InstanceObject *
moonlander_abi_create(const moonlander_service *service)
{
  InstanceObject *object =
    (InstanceObject *)moonbit_make_external_object(finalize_instance, sizeof(InstanceObject));
  Instance *instance = (Instance *)calloc(1, sizeof(Instance));
  object->instance = instance;
  if (instance == NULL) {
    return object;
  }
  instance->host.abi_version = MOONLANDER_ABI_VERSION;
  instance->host.struct_size = (uint32_t)sizeof(moonlander_host);
  instance->host.context = instance;
  instance->host.alloc = host_alloc;
  instance->host.free = host_free;
  instance->host.log = host_log;
  instance->host.wake = host_wake;
  instance->service = service;
  instance->create_status = service->create(&instance->host, &instance->state);
  instance->live = instance->create_status == 0;
  return object;
}

/* Whether the host had no memory for the instance. Then create did not run. */
int32_t
moonlander_abi_out_of_memory(InstanceObject *object)
{
  return object->instance == NULL;
}

/* The status of create. Call it only when the host had memory for the instance. */
uint32_t
moonlander_abi_create_status(InstanceObject *object)
{
  return object->instance == NULL ? 0 : object->instance->create_status;
}

/* Whether create succeeded and destroy did not run yet. Only then can the host call the plugin. */
int32_t
moonlander_abi_live(InstanceObject *object)
{
  return object->instance != NULL && object->instance->live;
}

void
moonlander_abi_destroy(InstanceObject *object)
{
  if (object->instance != NULL) {
    end_instance(object->instance);
  }
}

/* Calls the operation with the request bytes, and keeps the response. It gives the status of the
   plugin. */
uint32_t
moonlander_abi_call(InstanceObject *object, int32_t operation, moonbit_bytes_t request, int32_t length)
{
  Instance *instance = object->instance;
  clear_response(instance);
  clear_log(instance);
  if (!instance->live) {
    /* MoonBit checks moonlander_abi_live first; the state of a released plugin is gone. */
    return MOONLANDER_STATUS_FAILURE;
  }
  moonlander_call call = NULL;
  switch (operation) {
  case MOONLANDER_OPERATION_DESCRIBE:
    call = instance->service->describe;
    break;
  case MOONLANDER_OPERATION_START:
    call = instance->service->start;
    break;
  case MOONLANDER_OPERATION_HANDLE:
    call = instance->service->handle;
    break;
  case MOONLANDER_OPERATION_TICK:
    call = instance->service->tick;
    break;
  default:
    call = instance->service->stop;
    break;
  }
  static const uint8_t empty[1] = {0};
  const uint8_t *bytes = length > 0 ? (const uint8_t *)request : empty;
  uint32_t status = call(instance->state, bytes, (uint64_t)length, &instance->response);
  if (instance->response.length > 0 && instance->response.data == NULL) {
    instance->response_state = 1;
    instance->response.length = 0;
  } else if (instance->response.length > INT32_MAX) {
    instance->response_state = 2;
  }
  return status;
}

int32_t
moonlander_abi_response_state(InstanceObject *object)
{
  return object->instance->response_state;
}

int32_t
moonlander_abi_response_length(InstanceObject *object)
{
  Instance *instance = object->instance;
  return instance->response_state == 0 ? (int32_t)instance->response.length : 0;
}

/* Copies the response into `out` and releases it. */
void
moonlander_abi_response_take(InstanceObject *object, moonbit_bytes_t out)
{
  Instance *instance = object->instance;
  if (instance->response_state == 0 && instance->response.length > 0) {
    memcpy(out, instance->response.data, (size_t)instance->response.length);
  }
  clear_response(instance);
}

int32_t
moonlander_abi_log_count(InstanceObject *object)
{
  return object->instance->entry_count;
}

uint32_t
moonlander_abi_log_level(InstanceObject *object, int32_t index)
{
  return object->instance->entries[index].level;
}

int32_t
moonlander_abi_log_length(InstanceObject *object, int32_t index)
{
  return (int32_t)object->instance->entries[index].length;
}

void
moonlander_abi_log_copy(InstanceObject *object, int32_t index, moonbit_bytes_t out)
{
  LogEntry *entry = &object->instance->entries[index];
  if (entry->length > 0) {
    memcpy(out, entry->text, (size_t)entry->length);
  }
}

void
moonlander_abi_log_clear(InstanceObject *object)
{
  clear_log(object->instance);
}

/* Whether the plugin asked for a tick since the last time. The flag is clear after it. */
int32_t
moonlander_abi_take_wake(InstanceObject *object)
{
  return object->instance != NULL && flag_take(&object->instance->wake);
}
