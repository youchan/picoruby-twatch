#ifndef WIFI_FETCH_H_
#define WIFI_FETCH_H_

#include <stdbool.h>
#include <stddef.h>

/* All strings are copied. */
typedef struct {
  const char *networks;    /* "ssid\npassword\nssid\npassword\n...", in the order to try */
  int wifi_timeout_ms;     /* for each network */
  const char *host;
  int port;
  const char *path;        /* with the query */
  const char *headers;     /* "Name: value\r\n..." or "" */
  const char *ca_pem;      /* NULL: plain http */
  int timeout_ms;          /* for the whole request, once on Wi-Fi */
} wifi_fetch_request_t;

typedef struct {
  int status;              /* HTTP status, 0 when there was no response */
  char *body;              /* the body, or the error message when status is 0 */
  size_t length;
} wifi_fetch_result_t;

/* false: one is running or its result was not taken yet, or no memory */
bool WiFiFetch_start(const wifi_fetch_request_t *request);
/* From the start until the result is taken */
bool WiFiFetch_busy(void);
/* true: *result is filled in and its body is the caller's to free() */
bool WiFiFetch_take(wifi_fetch_result_t *result);

/* http_get.c: blocks, but never much longer than timeout_ms (DNS has its own
 * limit). ca_pem NULL is plain http. */
void http_get(const char *host, int port, const char *path, const char *headers,
              const char *ca_pem, int timeout_ms, wifi_fetch_result_t *result);

#endif /* WIFI_FETCH_H_ */
