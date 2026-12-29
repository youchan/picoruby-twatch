/*
 * Joins Wi-Fi, does one GET and leaves Wi-Fi again, all in a FreeRTOS task of
 * its own, so that the VM (screen, touch, button) keeps running meanwhile.
 */
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_wifi.h"

#include "../../include/wifi_fetch.h"

#if defined(USE_WIFI)

/* picoruby-esp32 */
int ESP32_WIFI_connect_timeout(const char *ssid, const char *password, int auth, int timeout_ms);
int ESP32_WIFI_disconnect();

/* The TLS handshake needs a deep stack */
#define STACK_SIZE (10 * 1024)
/* A join often fails right after the driver has started, though the network
 * is there */
#define JOIN_ROUNDS 3

enum { IDLE, RUNNING, DONE };

typedef struct {
  char *networks;
  char *host;
  char *path;
  char *headers;
  char *ca_pem;
  int wifi_timeout_ms;
  int port;
  int timeout_ms;
} job_t;

static atomic_int state = IDLE;
static wifi_fetch_result_t done_result; /* the task's while RUNNING, the VM's when DONE */

static void
free_job(job_t *job)
{
  free(job->networks);
  free(job->host);
  free(job->path);
  free(job->headers);
  free(job->ca_pem);
  free(job);
}

/* Cuts off the line at *p and moves *p to the next one */
static char *
next_line(char **p)
{
  char *line = *p;
  char *end = strchr(line, '\n');
  if (end) {
    *end = '\0';
    *p = end + 1;
  } else {
    *p = line + strlen(line);
  }
  return line;
}

static bool
join(const job_t *job)
{
  for (int round = 0; round < JOIN_ROUNDS; round++) {
    char *networks = strdup(job->networks);
    if (!networks) return false;
    char *p = networks;
    bool joined = false;
    while (*p && !joined) {
      const char *ssid = next_line(&p);
      const char *password = next_line(&p);
      wifi_auth_mode_t auth = *password ? WIFI_AUTH_WPA_WPA2_PSK : WIFI_AUTH_OPEN;
      joined = ESP32_WIFI_connect_timeout(ssid, password, auth, job->wifi_timeout_ms) == 0;
      if (!joined) ESP32_WIFI_disconnect();
    }
    free(networks);
    if (joined) return true;
    vTaskDelay(pdMS_TO_TICKS(500));
  }
  return false;
}

static void
fetch_task(void *arg)
{
  job_t *job = arg;
  if (join(job)) {
    /* The radio is on for a few seconds only: don't let it nap in between */
    esp_wifi_set_ps(WIFI_PS_NONE);
    http_get(job->host, job->port, job->path, job->headers, job->ca_pem, job->timeout_ms, &done_result);
    esp_wifi_set_ps(WIFI_PS_MIN_MODEM);
    ESP32_WIFI_disconnect();
  } else {
    done_result.status = 0;
    done_result.body = strdup("No Wi-Fi");
    done_result.length = done_result.body ? strlen(done_result.body) : 0;
  }
  free_job(job);
  atomic_store(&state, DONE);
  vTaskDelete(NULL);
}

bool
WiFiFetch_start(const wifi_fetch_request_t *request)
{
  if (atomic_load(&state) != IDLE) return false;
  job_t *job = calloc(1, sizeof(job_t));
  if (!job) return false;
  job->networks = strdup(request->networks);
  job->host = strdup(request->host);
  job->path = strdup(request->path);
  job->headers = strdup(request->headers);
  job->ca_pem = request->ca_pem ? strdup(request->ca_pem) : NULL;
  job->wifi_timeout_ms = request->wifi_timeout_ms;
  job->port = request->port;
  job->timeout_ms = request->timeout_ms;
  if (!job->networks || !job->host || !job->path || !job->headers || (request->ca_pem && !job->ca_pem)) {
    free_job(job);
    return false;
  }
  memset(&done_result, 0, sizeof(done_result));
  atomic_store(&state, RUNNING);
  /* The VM runs on core 0 */
  if (xTaskCreatePinnedToCore(fetch_task, "wifi_fetch", STACK_SIZE, job, 1, NULL, 1) != pdPASS) {
    atomic_store(&state, IDLE);
    free_job(job);
    return false;
  }
  return true;
}

bool
WiFiFetch_busy(void)
{
  return atomic_load(&state) != IDLE;
}

bool
WiFiFetch_take(wifi_fetch_result_t *result)
{
  if (atomic_load(&state) != DONE) return false;
  *result = done_result;
  memset(&done_result, 0, sizeof(done_result));
  atomic_store(&state, IDLE);
  return true;
}

#else

bool WiFiFetch_start(const wifi_fetch_request_t *request) { (void)request; return false; }
bool WiFiFetch_busy(void) { return false; }
bool WiFiFetch_take(wifi_fetch_result_t *result) { (void)result; return false; }

#endif
