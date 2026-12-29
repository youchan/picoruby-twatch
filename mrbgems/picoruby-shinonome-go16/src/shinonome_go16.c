#include <stdbool.h>
#include <stdint.h>

#include "bdffont.h"
#include "shinonome_go16_table.h"

#define GETA 0x3013 /* the "missing character" mark */

/* Reads one character and moves *p past it. Never moves past the terminating
 * NUL, also when the string ends in the middle of a character. Broken bytes
 * give U+FFFD. */
static uint32_t
next_codepoint(const char **p)
{
  const uint8_t *s = (const uint8_t *)*p;
  uint32_t c = s[0];
  int rest = 0;

  if (c < 0x80) {
    rest = 0;
  } else if ((c & 0xE0) == 0xC0) {
    c &= 0x1F;
    rest = 1;
  } else if ((c & 0xF0) == 0xE0) {
    c &= 0x0F;
    rest = 2;
  } else if ((c & 0xF8) == 0xF0) {
    c &= 0x07;
    rest = 3;
  } else {
    c = 0xFFFD;
  }
  int i = 1;
  while (i <= rest) {
    if ((s[i] & 0xC0) != 0x80) {
      c = 0xFFFD;
      break;
    }
    c = (c << 6) | (s[i] & 0x3F);
    i++;
  }
  *p += i;
  return c;
}

/* JIS X 0208 has these under another code point than most systems type */
static uint32_t
normalize(uint32_t c)
{
  switch (c) {
  case 0xFF5E: return 0x301C; /* wave dash */
  case 0xFF0D: return 0x2212; /* minus */
  case 0x2225: return 0x2016; /* parallel */
  case 0x2014: return 0x2015; /* dash */
  case 0xFFE0: return 0x00A2; /* cent */
  case 0xFFE1: return 0x00A3; /* pound */
  case 0xFFE2: return 0x00AC; /* not */
  case 0x00A5: return 0xFFE5; /* yen */
  default:     return c;
  }
}

static const uint8_t *
find_glyph(uint32_t c)
{
  int left = 0;
  int right = GO16_COUNT - 1;
  while (left <= right) {
    int mid = (left + right) / 2;
    if (go16_unicode[mid] == c) return go16_glyph[mid];
    if (go16_unicode[mid] < c) {
      left = mid + 1;
    } else {
      right = mid - 1;
    }
  }
  return 0;
}

/* Always gives a glyph: control characters are blank, and a character that
 * is not in the font is a geta mark. */
static bool
go16_glyph_fn(const char **p, uint64_t *lines)
{
  uint32_t c = next_codepoint(p);
  int i = 0;
  if (c < 0x80) {
    const uint8_t *data = go16_ascii[(c < 0x20 || c == 0x7F) ? 0 : c - 0x20];
    lines[0] = 8;
    while (i < 16) {
      lines[i + 1] = data[i];
      i++;
    }
    return true;
  }
  const uint8_t *data = find_glyph(normalize(c));
  if (!data) data = find_glyph(GETA);
  lines[0] = 16;
  while (i < 16) {
    lines[i + 1] = (data[i * 2] << 8) | data[i * 2 + 1];
    i++;
  }
  return true;
}

#if defined(PICORB_VM_MRUBYC)

#include "mrubyc/shinonome_go16.c"

#else
#error "picoruby-shinonome-go16 supports FemtoRuby (mruby/c) only"
#endif
