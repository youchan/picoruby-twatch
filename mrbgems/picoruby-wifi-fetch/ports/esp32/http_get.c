/*
 * HTTP(S) GET with a time limit.
 *
 * picoruby-net-http has no working timeouts on the ESP32: a connection that
 * goes silent blocks until the server gives up. Here the socket never blocks,
 * and every wait ends at the deadline.
 *
 * Only POSIX sockets and mbedTLS, so it also builds on a PC.
 */
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include "mbedtls/ctr_drbg.h"
#include "mbedtls/entropy.h"
#include "mbedtls/ssl.h"
#include "mbedtls/x509_crt.h"

#include "../../include/wifi_fetch.h"

#define MAX_RESPONSE (32 * 1024)

typedef struct {
  int fd;
  int64_t deadline;
  mbedtls_ssl_context *ssl; /* NULL: plain http */
} conn_t;

static int64_t
now_ms(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void
fail(wifi_fetch_result_t *result, const char *format, ...)
{
  char message[80];
  va_list ap;
  va_start(ap, format);
  vsnprintf(message, sizeof(message), format, ap);
  va_end(ap);
  free(result->body);
  result->status = 0;
  result->body = strdup(message);
  result->length = result->body ? strlen(result->body) : 0;
}

/* false: the deadline has passed */
static bool
wait_fd(const conn_t *conn, bool write)
{
  int64_t left = conn->deadline - now_ms();
  if (left <= 0) return false;
  fd_set fds;
  FD_ZERO(&fds);
  FD_SET(conn->fd, &fds);
  struct timeval tv = { .tv_sec = left / 1000, .tv_usec = (left % 1000) * 1000 };
  return 0 < select(conn->fd + 1, write ? NULL : &fds, write ? &fds : NULL, NULL, &tv);
}

static bool
would_block(void)
{
  return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
}

static int
bio_send(void *ctx, const unsigned char *buf, size_t len)
{
  int n = send(((conn_t *)ctx)->fd, buf, len, 0);
  if (0 <= n) return n;
  return would_block() ? MBEDTLS_ERR_SSL_WANT_WRITE : -1;
}

static int
bio_recv(void *ctx, unsigned char *buf, size_t len)
{
  int n = recv(((conn_t *)ctx)->fd, buf, len, 0);
  if (0 <= n) return n;
  return would_block() ? MBEDTLS_ERR_SSL_WANT_READ : -1;
}

/* Like the bio functions, for either kind of connection */
static int
conn_write(conn_t *conn, const char *buf, size_t len)
{
  if (conn->ssl) return mbedtls_ssl_write(conn->ssl, (const unsigned char *)buf, len);
  return bio_send(conn, (const unsigned char *)buf, len);
}

static int
conn_read(conn_t *conn, char *buf, size_t len)
{
  if (!conn->ssl) return bio_recv(conn, (unsigned char *)buf, len);
  int n = mbedtls_ssl_read(conn->ssl, (unsigned char *)buf, len);
  return n == MBEDTLS_ERR_SSL_PEER_CLOSE_NOTIFY ? 0 : n;
}

/* true: try again. false: give up (*timeout tells why) */
static bool
retry(const conn_t *conn, int ret, bool *timeout)
{
  if (ret != MBEDTLS_ERR_SSL_WANT_READ && ret != MBEDTLS_ERR_SSL_WANT_WRITE) return false;
  if (wait_fd(conn, ret == MBEDTLS_ERR_SSL_WANT_WRITE)) return true;
  *timeout = true;
  return false;
}

static bool
tcp_connect(conn_t *conn, const char *host, int port, wifi_fetch_result_t *result)
{
  char service[8];
  snprintf(service, sizeof(service), "%d", port);
  struct addrinfo hints = { .ai_family = AF_INET, .ai_socktype = SOCK_STREAM };
  struct addrinfo *address = NULL;
  if (getaddrinfo(host, service, &hints, &address) != 0 || !address) {
    fail(result, "DNS failed");
    return false;
  }
  conn->fd = socket(address->ai_family, address->ai_socktype, address->ai_protocol);
  bool connected = false;
  if (0 <= conn->fd) {
    fcntl(conn->fd, F_SETFL, fcntl(conn->fd, F_GETFL, 0) | O_NONBLOCK);
    if (connect(conn->fd, address->ai_addr, address->ai_addrlen) == 0) {
      connected = true;
    } else if (errno == EINPROGRESS) {
      int error = 0;
      socklen_t size = sizeof(error);
      if (!wait_fd(conn, true)) {
        fail(result, "Connect timeout");
        freeaddrinfo(address);
        return false;
      }
      connected = getsockopt(conn->fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 && error == 0;
    }
  }
  freeaddrinfo(address);
  if (!connected) fail(result, "Can't connect");
  return connected;
}

/* Reads until the server closes or Content-Length is reached */
static void
exchange(conn_t *conn, const char *host, const char *path, const char *headers,
         wifi_fetch_result_t *result)
{
  /* HTTP/1.0, so that the response is not chunked */
  const char *format = "GET %s HTTP/1.0\r\nHost: %s\r\nUser-Agent: PicoRuby-WiFiFetch/1.0\r\n%s\r\n";
  int size = snprintf(NULL, 0, format, path, host, headers) + 1;
  char *request = malloc(size);
  char *response = NULL;
  if (!request) {
    fail(result, "No memory");
    return;
  }
  snprintf(request, size, format, path, host, headers);

  bool timeout = false;
  size_t sent = 0;
  size_t length = size - 1;
  while (sent < length) {
    int n = conn_write(conn, request + sent, length - sent);
    if (0 < n) {
      sent += n;
    } else if (!retry(conn, n, &timeout)) {
      fail(result, timeout ? "Send timeout" : "Send failed");
      goto done;
    }
  }

  size_t capacity = 2048;
  size_t received = 0;
  size_t head = 0;          /* length of the status line and headers */
  size_t end = MAX_RESPONSE; /* where the body ends, once known */
  response = malloc(capacity + 1);
  if (!response) {
    fail(result, "No memory");
    goto done;
  }
  while (received < end) {
    if (received == capacity) {
      char *bigger = capacity < MAX_RESPONSE ? realloc(response, capacity * 2 + 1) : NULL;
      if (!bigger) {
        fail(result, "Response too big");
        goto done;
      }
      response = bigger;
      capacity *= 2;
    }
    int n = conn_read(conn, response + received, capacity - received);
    if (n == 0) break;
    if (n < 0) {
      if (retry(conn, n, &timeout)) continue;
      fail(result, timeout ? "Read timeout" : "Read failed");
      goto done;
    }
    received += n;
    response[received] = '\0';
    if (head == 0) {
      char *blank = strstr(response, "\r\n\r\n");
      if (blank) {
        head = blank + 4 - response;
        for (char *line = strstr(response, "\r\n"); line < blank; line = strstr(line + 2, "\r\n")) {
          if (strncasecmp(line + 2, "Content-Length:", 15) == 0) {
            long body = strtol(line + 17, NULL, 10);
            if (0 <= body && body <= (long)(MAX_RESPONSE - head)) end = head + body;
          }
        }
      }
    }
  }
  int status = 0;
  if (head == 0 || sscanf(response, "HTTP/%*d.%*d %d", &status) != 1 || status == 0) {
    fail(result, "Bad response");
    goto done;
  }
  if (end == MAX_RESPONSE && received == MAX_RESPONSE) {
    fail(result, "Response too big");
    goto done;
  }
  if (received < end && end != MAX_RESPONSE) {
    fail(result, "Response cut off");
    goto done;
  }
  if (end < received) received = end;
  memmove(response, response + head, received - head);
  result->length = received - head;
  response[result->length] = '\0';
  result->status = status;
  result->body = response;
  response = NULL;

done:
  free(request);
  free(response);
}

static void
tls_exchange(conn_t *conn, const char *host, const char *path, const char *headers,
             const char *ca_pem, wifi_fetch_result_t *result)
{
  mbedtls_ssl_context ssl;
  mbedtls_ssl_config config;
  mbedtls_x509_crt ca;
  mbedtls_entropy_context entropy;
  mbedtls_ctr_drbg_context random;
  mbedtls_ssl_init(&ssl);
  mbedtls_ssl_config_init(&config);
  mbedtls_x509_crt_init(&ca);
  mbedtls_entropy_init(&entropy);
  mbedtls_ctr_drbg_init(&random);

  bool timeout = false;
  int ret = mbedtls_x509_crt_parse(&ca, (const unsigned char *)ca_pem, strlen(ca_pem) + 1);
  if (ret != 0) {
    fail(result, "Bad CA file");
    goto done;
  }
  if ((ret = mbedtls_ctr_drbg_seed(&random, mbedtls_entropy_func, &entropy, NULL, 0)) != 0 ||
      (ret = mbedtls_ssl_config_defaults(&config, MBEDTLS_SSL_IS_CLIENT, MBEDTLS_SSL_TRANSPORT_STREAM,
                                         MBEDTLS_SSL_PRESET_DEFAULT)) != 0) {
    fail(result, "TLS -0x%x", -ret);
    goto done;
  }
  mbedtls_ssl_conf_rng(&config, mbedtls_ctr_drbg_random, &random);
  mbedtls_ssl_conf_authmode(&config, MBEDTLS_SSL_VERIFY_REQUIRED);
  mbedtls_ssl_conf_ca_chain(&config, &ca, NULL);
  if ((ret = mbedtls_ssl_setup(&ssl, &config)) != 0 ||
      (ret = mbedtls_ssl_set_hostname(&ssl, host)) != 0) {
    fail(result, "TLS -0x%x", -ret);
    goto done;
  }
  mbedtls_ssl_set_bio(&ssl, conn, bio_send, bio_recv, NULL);
  while ((ret = mbedtls_ssl_handshake(&ssl)) != 0) {
    if (retry(conn, ret, &timeout)) continue;
    if (timeout) {
      fail(result, "TLS timeout");
    } else {
      fail(result, "TLS -0x%x", -ret);
    }
    goto done;
  }
  conn->ssl = &ssl;
  exchange(conn, host, path, headers, result);
  mbedtls_ssl_close_notify(&ssl);
  conn->ssl = NULL;

done:
  mbedtls_ssl_free(&ssl);
  mbedtls_ssl_config_free(&config);
  mbedtls_x509_crt_free(&ca);
  mbedtls_ctr_drbg_free(&random);
  mbedtls_entropy_free(&entropy);
}

void
http_get(const char *host, int port, const char *path, const char *headers,
         const char *ca_pem, int timeout_ms, wifi_fetch_result_t *result)
{
  conn_t conn = { .fd = -1, .deadline = now_ms() + timeout_ms, .ssl = NULL };
  result->status = 0;
  result->body = NULL;
  result->length = 0;
  if (tcp_connect(&conn, host, port, result)) {
    if (ca_pem) {
      tls_exchange(&conn, host, path, headers, ca_pem, result);
    } else {
      exchange(&conn, host, path, headers, result);
    }
  }
  if (0 <= conn.fd) close(conn.fd);
}
