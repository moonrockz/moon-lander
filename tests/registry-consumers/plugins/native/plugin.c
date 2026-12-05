/* An echo plugin in C for the registry consumer. It needs only the published header. */
#if __has_include("../.mooncakes/moonrockz/moon-lander-plugins/abi/moonlander_plugin.h")
#include "../.mooncakes/moonrockz/moon-lander-plugins/abi/moonlander_plugin.h"
#else
/* The same consumer in the workspace of this repository. */
#include "../../../../pkgs/plugins/abi/moonlander_plugin.h"
#endif

#include <stdlib.h>
#include <string.h>

static const uint8_t idle[8] = {0, 0, 0, 0, 0, 0, 0, 0};

static uint32_t
respond(const moonlander_host *host, moonlander_buffer *response, const void *data, uint64_t length)
{
  response->data = NULL;
  response->length = 0;
  if (length == 0) {
    return MOONLANDER_STATUS_SUCCESS;
  }
  uint8_t *bytes = host->alloc(host->context, length);
  if (bytes == NULL) {
    return MOONLANDER_STATUS_FAILURE;
  }
  memcpy(bytes, data, (size_t)length);
  response->data = bytes;
  response->length = length;
  return MOONLANDER_STATUS_SUCCESS;
}

static uint32_t
echo_create(const moonlander_host *host, void **state)
{
  *state = (void *)host;
  return 0;
}

static uint32_t
echo_describe(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  static const char text[] = "{\"contract\":1,\"name\":\"echo\",\"version\":\"1.0.0\",\"events\":[\"ping\"]}";
  return respond((const moonlander_host *)state, response, text, sizeof text - 1);
}

static uint32_t
echo_idle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  return respond((const moonlander_host *)state, response, idle, sizeof idle);
}

/* The reply is the next step "idle" and the payload of the event. */
static uint32_t
echo_handle(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  uint8_t reply[256];
  uint32_t name_length = length < 4 ? 0 : (uint32_t)request[0] | ((uint32_t)request[1] << 8) |
                                              ((uint32_t)request[2] << 16) | ((uint32_t)request[3] << 24);
  uint64_t payload = length < 4 + (uint64_t)name_length ? 0 : length - 4 - name_length;
  if (payload > sizeof reply - 8) {
    payload = sizeof reply - 8;
  }
  memcpy(reply, idle, 8);
  if (payload > 0) {
    memcpy(reply + 8, request + 4 + name_length, (size_t)payload);
  }
  return respond((const moonlander_host *)state, response, reply, 8 + payload);
}

static uint32_t
echo_stop(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  return respond((const moonlander_host *)state, response, NULL, 0);
}

static void
echo_destroy(void *state)
{
  (void)state;
}

static const moonlander_service echo_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), echo_create, echo_describe, echo_idle,
  echo_handle,            echo_idle,                  echo_stop,   echo_destroy,
};

const moonlander_service *
consumer_echo(void)
{
  return &echo_service;
}
