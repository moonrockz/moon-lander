// Exact application-owned entries only. Names and values are bounded ASCII
// with an extra zero byte supplied by platform.native.mbt. No enumeration.
#include <stdint.h>
#include <string.h>

enum { PROBE, READ_ENTRY, SAVE_ENTRY, REMOVE_ENTRY };
enum { MISSING = -1, UNAVAILABLE = -2, FAILED = -3 };

static int copy_entry(const uint8_t *value, size_t size, uint8_t *out, int cap) {
  if (!value || !size || size > (size_t)cap) return FAILED;
  memcpy(out, value, size);
  return (int)size;
}

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wincred.h>

static int win_error(DWORD error) {
  if (error == ERROR_NOT_FOUND) return MISSING;
  if (error == ERROR_NO_SUCH_LOGON_SESSION || error == ERROR_ACCESS_DENIED ||
      error == ERROR_SERVICE_DISABLED) return UNAVAILABLE;
  return FAILED;
}

static int platform(int op, const char *name, uint8_t *value, int size,
                    uint8_t *out, int cap) {
  WCHAR target[224];
  if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name, -1, target, 224))
    return FAILED;
  HMODULE lib = LoadLibraryExW(L"advapi32.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!lib) return UNAVAILABLE;
  typedef BOOL (WINAPI *ReadFn)(LPCWSTR, DWORD, DWORD, PCREDENTIALW *);
  typedef BOOL (WINAPI *WriteFn)(PCREDENTIALW, DWORD);
  typedef BOOL (WINAPI *DeleteFn)(LPCWSTR, DWORD, DWORD);
  typedef VOID (WINAPI *FreeFn)(PVOID);
  ReadFn read_fn = (ReadFn)GetProcAddress(lib, "CredReadW");
  WriteFn write_fn = (WriteFn)GetProcAddress(lib, "CredWriteW");
  DeleteFn delete_fn = (DeleteFn)GetProcAddress(lib, "CredDeleteW");
  FreeFn free_fn = (FreeFn)GetProcAddress(lib, "CredFree");
  int rc = UNAVAILABLE;
  if (read_fn && write_fn && delete_fn && free_fn) {
    if (op == SAVE_ENTRY) {
      CREDENTIALW record = {0};
      record.Type = CRED_TYPE_GENERIC;
      record.TargetName = target;
      record.UserName = L"Moon-Lander";
      record.Persist = CRED_PERSIST_LOCAL_MACHINE;
      record.CredentialBlob = value;
      record.CredentialBlobSize = (DWORD)size;
      rc = write_fn(&record, 0) ? 0 : win_error(GetLastError());
    } else if (op == REMOVE_ENTRY) {
      rc = delete_fn(target, CRED_TYPE_GENERIC, 0) ? 0 : win_error(GetLastError());
    } else {
      PCREDENTIALW record = NULL;
      if (read_fn(target, CRED_TYPE_GENERIC, 0, &record)) {
        rc = op == PROBE ? 0 : copy_entry(record->CredentialBlob,
            record->CredentialBlobSize, out, cap);
        if (record->CredentialBlob)
          SecureZeroMemory(record->CredentialBlob, record->CredentialBlobSize);
        free_fn(record);
      } else {
        rc = win_error(GetLastError());
      }
    }
  }
  FreeLibrary(lib);
  return rc;
}
#elif defined(__APPLE__)
#include <dlfcn.h>

// Resolve framework symbols at runtime so a cross build needs no SDK paths.
// The dictionaries borrow their keys and values until the call returns.
static int platform(int op, const char *name, uint8_t *value, int size,
                    uint8_t *out, int cap) {
  void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
  void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
  int rc = UNAVAILABLE;
  if (!sec || !cf) goto done;
  typedef const void *Object;
#define FUNCTION(lib, fn, ret, params) \
  ret (*fn) params = (ret (*) params)dlsym(lib, #fn); if (!fn) goto done
#define CONSTANT(lib, name) \
  Object *name = (Object *)dlsym(lib, #name); if (!name || !*name) goto done
  FUNCTION(cf, CFDictionaryCreateMutable, void *, (Object, long, Object, Object));
  FUNCTION(cf, CFDictionarySetValue, void, (void *, Object, Object));
  FUNCTION(cf, CFStringCreateWithCString, Object, (Object, const char *, uint32_t));
  FUNCTION(cf, CFDataCreate, Object, (Object, const uint8_t *, long));
  FUNCTION(cf, CFDataGetLength, long, (Object));
  FUNCTION(cf, CFDataGetBytePtr, const uint8_t *, (Object));
  FUNCTION(cf, CFRelease, void, (Object));
  FUNCTION(sec, SecItemCopyMatching, int32_t, (Object, Object *));
  FUNCTION(sec, SecItemAdd, int32_t, (Object, Object *));
  FUNCTION(sec, SecItemUpdate, int32_t, (Object, Object));
  FUNCTION(sec, SecItemDelete, int32_t, (Object));
  CONSTANT(cf, kCFBooleanTrue);
  CONSTANT(sec, kSecClass);
  CONSTANT(sec, kSecClassGenericPassword);
  CONSTANT(sec, kSecAttrService);
  CONSTANT(sec, kSecAttrAccount);
  CONSTANT(sec, kSecValueData);
  CONSTANT(sec, kSecReturnData);
#undef FUNCTION
#undef CONSTANT
  void *query = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
  Object service = CFStringCreateWithCString(NULL, "moon-lander.device", 0x08000100);
  Object account = CFStringCreateWithCString(NULL, name, 0x08000100);
  Object data = NULL;
  void *changes = NULL;
  rc = FAILED;
  if (!query || !service || !account) goto cleanup;
  CFDictionarySetValue(query, *kSecClass, *kSecClassGenericPassword);
  CFDictionarySetValue(query, *kSecAttrService, service);
  CFDictionarySetValue(query, *kSecAttrAccount, account);
  int32_t status;
  if (op == SAVE_ENTRY) {
    data = CFDataCreate(NULL, value, size);
    changes = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    if (!data || !changes) goto cleanup;
    CFDictionarySetValue(changes, *kSecValueData, data);
    status = SecItemUpdate(query, changes);
    if (status == -25300) { // errSecItemNotFound
      CFDictionarySetValue(query, *kSecValueData, data);
      status = SecItemAdd(query, NULL);
    }
  } else if (op == REMOVE_ENTRY) {
    status = SecItemDelete(query);
  } else if (op == PROBE) {
    status = SecItemCopyMatching(query, NULL);
  } else {
    CFDictionarySetValue(query, *kSecReturnData, *kCFBooleanTrue);
    status = SecItemCopyMatching(query, &data);
  }
  if (status == 0) {
    if (op != READ_ENTRY) rc = 0;
    else if (data) rc = copy_entry(CFDataGetBytePtr(data),
                                    (size_t)CFDataGetLength(data), out, cap);
  } else if (status == -25300) {
    rc = MISSING;
  } else if (status == -25308 || status == -25291 || status == -25293) {
    rc = UNAVAILABLE;
  }
cleanup:
  if (changes) CFRelease(changes);
  if (query) CFRelease(query);
  if (data) CFRelease(data);
  if (account) CFRelease(account);
  if (service) CFRelease(service);
done:
  if (cf) dlclose(cf);
  if (sec) dlclose(sec);
  return rc;
}
#elif defined(__linux__)
#include <dlfcn.h>

// libsecret is optional. Do not try a different backend if it is unavailable.
// Keep registered GLib types loaded for the lifetime of the process.
static int platform(int op, const char *name, uint8_t *value, int size,
                    uint8_t *out, int cap) {
  (void)size;
  void *lib = dlopen("libsecret-1.so.0", RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
  if (!lib) return UNAVAILABLE;
  int rc = UNAVAILABLE;
#define FUNCTION(fn, ret, params) \
  ret (*fn) params = (ret (*) params)dlsym(lib, #fn); if (!fn) goto done
  FUNCTION(secret_schema_new, void *, (const char *, int, ...));
  FUNCTION(secret_schema_unref, void, (void *));
  FUNCTION(secret_service_get_sync, void *, (int, void *, void **));
  FUNCTION(secret_collection_for_alias_sync, void *, (void *, const char *, int, void *, void **));
  FUNCTION(secret_collection_get_locked, int, (void *));
  FUNCTION(secret_password_store_sync, int, (void *, const char *, const char *, const char *, void *, void **, ...));
  FUNCTION(secret_password_clear_sync, int, (void *, void *, void **, ...));
  FUNCTION(secret_password_lookup_sync, char *, (void *, void *, void **, ...));
  FUNCTION(secret_password_free, void, (char *));
  FUNCTION(g_object_unref, void, (void *));
  FUNCTION(g_error_free, void, (void *));
#undef FUNCTION
  void *error = NULL;
  void *collection = NULL;
  // libsecret 0.21.7 requires a live proxy for the synchronous alias lookup.
  void *service = secret_service_get_sync(0, NULL, &error);
  if (!service || error) goto cleanup;
  collection = secret_collection_for_alias_sync(service, "default", 0, NULL, &error);
  if (!collection || error || secret_collection_get_locked(collection)) goto cleanup;
  void *schema = secret_schema_new("org.moonrockz.MoonLander.Device", 0,
                                   "entry", 0, NULL);
  if (!schema) goto cleanup;
  if (op == SAVE_ENTRY) {
    int ok = secret_password_store_sync(schema, "default", "Moon-Lander credential",
                                         (const char *)value, NULL, &error,
                                         "entry", name, NULL);
    rc = ok && !error ? 0 : FAILED;
  } else if (op == REMOVE_ENTRY) {
    int removed = secret_password_clear_sync(schema, NULL, &error, "entry", name, NULL);
    rc = error ? FAILED : (removed ? 0 : MISSING);
  } else {
    char *text = secret_password_lookup_sync(schema, NULL, &error, "entry", name, NULL);
    if (error) rc = FAILED;
    else if (!text) rc = MISSING;
    else rc = op == PROBE ? 0 : copy_entry((const uint8_t *)text, strlen(text), out, cap);
    if (text) secret_password_free(text);
  }
  secret_schema_unref(schema);
cleanup:
  if (collection) g_object_unref(collection);
  if (service) g_object_unref(service);
  if (error) g_error_free(error);
done:
  dlclose(lib);
  return rc;
}
#else
static int platform(int op, const char *name, uint8_t *value, int size,
                    uint8_t *out, int cap) {
  return UNAVAILABLE;
}
#endif

int32_t moonlander_device_store(int32_t op, const char *name, uint8_t *value,
                                int32_t size, uint8_t *out, int32_t cap) {
  static const char prefix[] = "moon-lander.device.";
  if (op < PROBE || op > REMOVE_ENTRY || !name ||
      strncmp(name, prefix, sizeof(prefix) - 1) != 0 ||
      size < 0 || size > 2560 || (op == SAVE_ENTRY && !size) || cap != 2560)
    return FAILED;
  return platform(op, name, value, size, out, cap);
}
