/* Generated from abi.zig. Do not edit. */
#ifndef MOONLANDER_PLUGIN_H
#define MOONLANDER_PLUGIN_H
#include <stddef.h>
#include <stdint.h>

#define MOONLANDER_ABI_VERSION 1u

typedef struct moonlander_buffer {
  uint8_t * data;
  uint64_t length;
} moonlander_buffer;
typedef char moonlander_buffer_size[(sizeof(moonlander_buffer) == 16) ? 1 : -1];
typedef char moonlander_buffer_data_at[(offsetof(moonlander_buffer, data) == 0) ? 1 : -1];
typedef char moonlander_buffer_length_at[(offsetof(moonlander_buffer, length) == 8) ? 1 : -1];

typedef struct moonlander_host {
  uint32_t abi_version;
  uint32_t struct_size;
  void * context;
  uint8_t * (*alloc)(void *, uint64_t);
  void (*free)(void *, uint8_t *);
  void (*log)(void *, uint32_t, const uint8_t *, uint64_t);
  void (*wake)(void *);
} moonlander_host;
typedef char moonlander_host_size[(sizeof(moonlander_host) == 48) ? 1 : -1];
typedef char moonlander_host_abi_version_at[(offsetof(moonlander_host, abi_version) == 0) ? 1 : -1];
typedef char moonlander_host_struct_size_at[(offsetof(moonlander_host, struct_size) == 4) ? 1 : -1];
typedef char moonlander_host_context_at[(offsetof(moonlander_host, context) == 8) ? 1 : -1];
typedef char moonlander_host_alloc_at[(offsetof(moonlander_host, alloc) == 16) ? 1 : -1];
typedef char moonlander_host_free_at[(offsetof(moonlander_host, free) == 24) ? 1 : -1];
typedef char moonlander_host_log_at[(offsetof(moonlander_host, log) == 32) ? 1 : -1];
typedef char moonlander_host_wake_at[(offsetof(moonlander_host, wake) == 40) ? 1 : -1];

typedef struct moonlander_service {
  uint32_t abi_version;
  uint32_t struct_size;
  uint32_t (*create)(const moonlander_host *, void * *);
  uint32_t (*describe)(void *, const uint8_t *, uint64_t, moonlander_buffer *);
  uint32_t (*start)(void *, const uint8_t *, uint64_t, moonlander_buffer *);
  uint32_t (*handle)(void *, const uint8_t *, uint64_t, moonlander_buffer *);
  uint32_t (*tick)(void *, const uint8_t *, uint64_t, moonlander_buffer *);
  uint32_t (*stop)(void *, const uint8_t *, uint64_t, moonlander_buffer *);
  void (*destroy)(void *);
} moonlander_service;
typedef char moonlander_service_size[(sizeof(moonlander_service) == 64) ? 1 : -1];
typedef char moonlander_service_abi_version_at[(offsetof(moonlander_service, abi_version) == 0) ? 1 : -1];
typedef char moonlander_service_struct_size_at[(offsetof(moonlander_service, struct_size) == 4) ? 1 : -1];
typedef char moonlander_service_create_at[(offsetof(moonlander_service, create) == 8) ? 1 : -1];
typedef char moonlander_service_describe_at[(offsetof(moonlander_service, describe) == 16) ? 1 : -1];
typedef char moonlander_service_start_at[(offsetof(moonlander_service, start) == 24) ? 1 : -1];
typedef char moonlander_service_handle_at[(offsetof(moonlander_service, handle) == 32) ? 1 : -1];
typedef char moonlander_service_tick_at[(offsetof(moonlander_service, tick) == 40) ? 1 : -1];
typedef char moonlander_service_stop_at[(offsetof(moonlander_service, stop) == 48) ? 1 : -1];
typedef char moonlander_service_destroy_at[(offsetof(moonlander_service, destroy) == 56) ? 1 : -1];

#endif
