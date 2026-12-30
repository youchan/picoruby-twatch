#include <mrubyc.h>

/* _start(networks, wifi_timeout_ms, host, port, path, headers, ca_pem or nil, timeout_ms) */
static void
c_start(mrbc_vm *vm, mrbc_value *v, int argc)
{
  if (argc != 8 || v[1].tt != MRBC_TT_STRING || v[2].tt != MRBC_TT_INTEGER ||
      v[3].tt != MRBC_TT_STRING || v[4].tt != MRBC_TT_INTEGER ||
      v[5].tt != MRBC_TT_STRING || v[6].tt != MRBC_TT_STRING ||
      (v[7].tt != MRBC_TT_STRING && v[7].tt != MRBC_TT_NIL) || v[8].tt != MRBC_TT_INTEGER) {
    mrbc_raise(vm, MRBC_CLASS(ArgumentError), "WiFiFetch._start: wrong arguments");
    return;
  }
  wifi_fetch_request_t request = {
    .networks = mrbc_string_cstr(&v[1]),
    .wifi_timeout_ms = mrbc_integer(v[2]),
    .host = mrbc_string_cstr(&v[3]),
    .port = mrbc_integer(v[4]),
    .path = mrbc_string_cstr(&v[5]),
    .headers = mrbc_string_cstr(&v[6]),
    .ca_pem = v[7].tt == MRBC_TT_STRING ? mrbc_string_cstr(&v[7]) : NULL,
    .timeout_ms = mrbc_integer(v[8]),
  };
  SET_BOOL_RETURN(WiFiFetch_start(&request));
}

static void
c_busy(mrbc_vm *vm, mrbc_value *v, int argc)
{
  SET_BOOL_RETURN(WiFiFetch_busy());
}

/* nil while it runs, then [status, body] once */
static void
c_take(mrbc_vm *vm, mrbc_value *v, int argc)
{
  wifi_fetch_result_t result;
  if (!WiFiFetch_take(&result)) {
    SET_NIL_RETURN();
    return;
  }
  mrbc_value ary = mrbc_array_new(vm, 2);
  mrbc_value status = mrbc_integer_value(result.status);
  mrbc_value body = mrbc_string_new(vm, result.body ? result.body : "No memory", result.body ? result.length : 9);
  mrbc_array_push(&ary, &status);
  mrbc_array_push(&ary, &body);
  free(result.body);
  SET_RETURN(ary);
}

void
mrbc_wifi_fetch_init(mrbc_vm *vm)
{
  mrbc_class *class_WiFiFetch = mrbc_define_class(vm, "WiFiFetch", mrbc_class_object);
  mrbc_define_method(vm, class_WiFiFetch, "_start", c_start);
  mrbc_define_method(vm, class_WiFiFetch, "busy?", c_busy);
  mrbc_define_method(vm, class_WiFiFetch, "take", c_take);
}
