#include <stdlib.h>
#include <string.h>

#include "../include/wifi_fetch.h"

#if defined(PICORB_VM_MRUBYC)

#include "mrubyc/wifi_fetch.c"

#else
#error "picoruby-wifi-fetch supports FemtoRuby (mruby/c) only"
#endif
