/*
 * The heartbeat plugin of the plugin guides in C (`docs/guides/plugins/native.md`). It uses only
 * the generated header, as a C author does. The settings are the interval in milliseconds as
 * text, such as "1000".
 */
#include "../../../pkgs/plugins/abi/moonlander_plugin.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Copy the response into memory of the host, and give the status. */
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

static void
log_text(const moonlander_host *host, uint32_t level, const char *text)
{
  host->log(host->context, level, (const uint8_t *)text, strlen(text));
}

typedef struct {
  const moonlander_host *host;
  uint32_t interval;
  uint32_t beats;
} Heartbeat;

/* The next step "wake after the interval": the kind 1 and the time in milliseconds. */
static void
put_wake(uint8_t *out, uint32_t millis)
{
  put_u32(out, 1);
  put_u32(out + 4, millis);
}

static uint32_t
heartbeat_create(const moonlander_host *host, void **state)
{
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
heartbeat_start(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  Heartbeat *heartbeat = (Heartbeat *)state;
  char text[16];
  if (length == 0 || length >= sizeof text) {
    return respond_text(heartbeat->host, response, MOONLANDER_STATUS_FAILURE, "the settings are not milliseconds");
  }
  memcpy(text, request, (size_t)length);
  text[length] = '\0';
  char *end = NULL;
  unsigned long millis = strtoul(text, &end, 10);
  if (*end != '\0' || millis == 0 || millis > INT32_MAX) {
    return respond_text(heartbeat->host, response, MOONLANDER_STATUS_FAILURE, "the settings are not milliseconds");
  }
  heartbeat->interval = (uint32_t)millis;
  log_text(heartbeat->host, MOONLANDER_LOG_INFO, "started");
  uint8_t next[8];
  put_wake(next, heartbeat->interval);
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, next, sizeof next);
}

static uint32_t
heartbeat_tick(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *heartbeat = (Heartbeat *)state;
  heartbeat->beats += 1;
  uint8_t next[8];
  put_wake(next, heartbeat->interval);
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, next, sizeof next);
}

static uint32_t
heartbeat_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  Heartbeat *heartbeat = (Heartbeat *)state;
  /* The request is the length of the event name, the name and the payload. The host sends
     only the events of the description, so this plugin needs no name check. */
  if (length < 4 || get_u32(request) != length - 4) {
    return respond_text(heartbeat->host, response, MOONLANDER_STATUS_REJECTED, "heartbeat.count takes no payload");
  }
  uint8_t reply[32];
  put_wake(reply, heartbeat->interval);
  int digits = snprintf((char *)reply + 8, sizeof reply - 8, "%u", heartbeat->beats);
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, reply, 8 + (uint64_t)digits);
}

static uint32_t
heartbeat_stop(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *heartbeat = (Heartbeat *)state;
  char text[64];
  snprintf(text, sizeof text, "stopped after %u beats", heartbeat->beats);
  log_text(heartbeat->host, MOONLANDER_LOG_INFO, text);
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

/* The entry function: the program calls it to get the service table. */
const moonlander_service *
pulse_heartbeat(void)
{
  return &heartbeat_service;
}
