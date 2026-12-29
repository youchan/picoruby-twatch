require "bdffont"

# A small stand-in for PicoRuby's picoruby-shinonome, which has five fonts
# (~700KB) and doesn't fit in the app partition: only go16, with 8x16 ASCII
# and 16x16 kana, symbols and JIS level 1 kanji. A character that is not in
# the font is drawn as a geta mark (〓), never an error.
#
# Displays that call BDFFont.setup (ST7789) get it the usual way:
#
#   display.text(0, 0, "おちゃ", font: "shinonome_go16")
module Shinonome
  module Drawable
    include BDFFont::Drawable

    def draw_shinonome(name, x, y, text, scale = 1)
      raise "Unsupported shinonome font: #{name}" unless name == "go16"
      bdffont_draw_result(Shinonome.go16(text, scale), x, y)
    end
  end

  # Splits UTF-8 text at a width in half-width (8px) cells: [head, rest].
  # A full-width character that would cross the edge goes to rest.
  # Works on bytes, as String#[] does in FemtoRuby on the ESP32.
  def self.split(text, cells)
    size = text.bytesize
    i = 0
    width = 0
    while i < size
      width += text.getbyte(i) < 0x80 ? 1 : 2
      break if cells < width
      i += 1
      # the rest of the character: 0x80..0xBF
      while i < size && (text.getbyte(i) & 0xC0) == 0x80
        i += 1
      end
    end
    return [text, ""] if size <= i
    [text.byteslice(0, i).to_s, text.byteslice(i, size - i).to_s]
  end
end
