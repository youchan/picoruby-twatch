#include "bdffont_mrubyc.h"

static void
c_s_go16(mrbc_vm *vm, mrbc_value *v, int argc)
{
  const char *text = (const char *)GET_STRING_ARG(1);
  mrbc_int_t scale = (argc > 1) ? GET_INT_ARG(2) : 1;
  mrbc_value result = bdffont_render(vm, text, scale, 16, go16_glyph_fn);
  SET_RETURN(result);
}

void
mrbc_shinonome_go16_init(mrbc_vm *vm)
{
  mrbc_class *module_Shinonome = mrbc_define_module(vm, "Shinonome");
  mrbc_define_method(vm, module_Shinonome, "go16", c_s_go16);
}
