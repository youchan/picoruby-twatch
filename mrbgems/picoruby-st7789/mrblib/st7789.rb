require "gpio"
require "spi"
require "bdffont"

# Sitronix ST7789 TFT driver (RGB565).
#
# There is no frame buffer: every drawing call opens a window (CASET/RASET)
# for the rectangle it touches and streams the pixels straight over SPI.
# 240x240x16bit would take 115KB of RAM, and picoruby-vram only supports
# monochrome for now.
#
# Text drawing comes from BDFFont::Drawable (picoruby-bdffont), which only
# needs #draw_bitmap. With picoruby-terminus in the build:
#
#   display.draw_text("terminus_8x16", 0, 0, "Hello")
#   display.text(0, 20, "Hello", color: ST7789.color(255, 0, 0))
class ST7789
  BDFFont.setup(self)

  SWRESET = 0x01
  SLPIN   = 0x10
  SLPOUT  = 0x11
  DISPOFF = 0x28
  NORON   = 0x13
  INVON   = 0x21
  DISPON  = 0x29
  CASET   = 0x2A
  RASET   = 0x2B
  RAMWR   = 0x2C
  MADCTL  = 0x36
  COLMOD  = 0x3A

  # [MADCTL, x offset, y offset] for each rotation, for a 240x240 panel on
  # the controller's 240x320 memory.
  ROTATIONS = [
    [0x00, 0, 0],
    [0x60, 0, 0],
    [0xC0, 0, 80],
    [0xA0, 80, 0]
  ]

  # ESP32's SPI master (with DMA) sends at most 4092 bytes per transaction.
  MAX_CHUNK = 4000

  BLACK = 0x0000
  WHITE = 0xFFFF
  RED   = 0xF800
  GREEN = 0x07E0
  BLUE  = 0x001F

  def self.color(r, g, b)
    ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)
  end

  attr_reader :width, :height, :rotation
  attr_accessor :foreground, :background

  def initialize(spi:, dc_pin:, rst_pin: -1, w: 240, h: 240, rotation: 0)
    @spi = spi
    @dc = GPIO.new(dc_pin, GPIO::OUT)
    @rst = 0 <= rst_pin ? GPIO.new(rst_pin, GPIO::OUT) : nil
    @width = w
    @height = h
    @foreground = WHITE
    @background = BLACK
    init_display(rotation)
  end

  # params: Array of bytes, or nil
  def command(cmd, params = nil)
    @dc.write(0)
    @spi.write(cmd)
    if params && 0 < params.size
      @dc.write(1)
      @spi.write(params)
    end
    nil
  end

  def rotation=(rotation)
    @rotation = rotation % 4
    r = ROTATIONS[@rotation]
    @x_offset = r[1]
    @y_offset = r[2]
    command(MADCTL, [r[0]])
  end

  # Sleep mode: the panel stops driving the display but keeps its frame memory.
  def sleep
    command(DISPOFF)
    command(SLPIN)
    sleep_ms 5
    nil
  end

  def wake
    command(SLPOUT)
    sleep_ms 120
    command(DISPON)
    nil
  end

  def fill_screen(color = @background)
    fill_rect(0, 0, @width, @height, color)
  end

  def clear(color = @background)
    fill_rect(0, 0, @width, @height, color)
  end

  def fill_rect(x, y, w, h, color)
    c = clip(x, y, w, h)
    return nil unless c
    x0 = c[0]
    y0 = c[1]
    x1 = c[2]
    y1 = c[3]
    w = x1 - x0
    h = y1 - y0
    hi = color >> 8
    lo = color & 0xFF
    rows_per_chunk = MAX_CHUNK / (w * 2)
    rows_per_chunk = 1 if rows_per_chunk < 1
    rows_per_chunk = h if h < rows_per_chunk
    chunk = []
    i = 0
    n = w * rows_per_chunk
    while i < n
      chunk << hi
      chunk << lo
      i += 1
    end
    set_window(x0, y0, w, h)
    @dc.write(1)
    rest = h
    while rows_per_chunk <= rest
      @spi.write(chunk)
      rest -= rows_per_chunk
    end
    if 0 < rest
      @spi.write(chunk[0, w * rest * 2])
    end
    nil
  end

  # Called by BDFFont::Drawable. Each element of data is one row of w bits;
  # the most significant bit is the leftmost pixel.
  #
  # Building the RGB565 bytes pixel by pixel in Ruby is slow (a 32x64 glyph,
  # i.e. the timer's digits at scale 2, took long enough to make touches
  # missed), so a glyph row is turned into its bytes once and cached by its
  # bits; the same rows repeat a lot within and across glyphs.
  ROW_CACHE_LIMIT = 256

  def draw_bitmap(x:, y:, w:, h:, data:)
    c = clip(x, y, w, h)
    return nil unless c
    return draw_bitmap_slow(x, y, w, data, c) unless c[0] == x && c[2] == x + w

    if @row_cache.nil? || @row_cache_w != w || @row_cache_fg != @foreground || @row_cache_bg != @background
      @row_cache = {}
      @row_cache_w = w
      @row_cache_fg = @foreground
      @row_cache_bg = @background
      @fg_bytes = (@foreground >> 8).chr + (@foreground & 0xFF).chr
      @bg_bytes = (@background >> 8).chr + (@background & 0xFF).chr
    end
    cache = @row_cache
    set_window(x, c[1], w, c[3] - c[1])
    @dc.write(1)
    buf = ""
    row = c[1]
    while row < c[3]
      bits = data[row - y]
      line = cache[bits]
      unless line
        line = ""
        mask = 1 << (w - 1)
        while 0 < mask
          line << ((bits & mask) == 0 ? @bg_bytes : @fg_bytes)
          mask = mask >> 1
        end
        @row_cache = cache = {} if ROW_CACHE_LIMIT <= cache.size
        cache[bits] = line
      end
      buf << line
      if MAX_CHUNK <= buf.size
        @spi.write(buf)
        buf = ""
      end
      row += 1
    end
    @spi.write(buf) if 0 < buf.size
    nil
  end

  # Pixel-by-pixel version for glyphs cut by the screen's left/right edge
  def draw_bitmap_slow(x, y, w, data, c)
    x0 = c[0]
    y0 = c[1]
    x1 = c[2]
    y1 = c[3]
    fg_hi = @foreground >> 8
    fg_lo = @foreground & 0xFF
    bg_hi = @background >> 8
    bg_lo = @background & 0xFF
    set_window(x0, y0, x1 - x0, y1 - y0)
    @dc.write(1)
    buf = []
    row = y0
    while row < y1
      bits = data[row - y]
      col = x0
      while col < x1
        if (bits >> (w - 1 - (col - x))) & 1 == 1
          buf << fg_hi
          buf << fg_lo
        else
          buf << bg_hi
          buf << bg_lo
        end
        col += 1
      end
      if MAX_CHUNK <= buf.size
        @spi.write(buf)
        buf = []
      end
      row += 1
    end
    @spi.write(buf) if 0 < buf.size
    nil
  end

  # draw_text with colors. font is "<font>_<size>", e.g. "terminus_8x16".
  def text(x, y, str, font: "terminus_8x16", scale: 1, color: nil, background: nil)
    fg = @foreground
    bg = @background
    @foreground = color if color
    @background = background if background
    draw_text(font, x, y, str, scale)
    @foreground = fg
    @background = bg
    nil
  end

  def init_display(rotation)
    if @rst
      @rst.write(1)
      sleep_ms 5
      @rst.write(0)
      sleep_ms 20
      @rst.write(1)
      sleep_ms 150
    else
      command(SWRESET)
      sleep_ms 150
    end
    command(SLPOUT)
    sleep_ms 120
    command(COLMOD, [0x55]) # 16bit/pixel
    self.rotation = rotation
    command(INVON)        # IPS panels need inversion for correct colors
    command(NORON)
    sleep_ms 10
    command(DISPON)
    sleep_ms 120
  end

  def set_window(x, y, w, h)
    xs = x + @x_offset
    xe = xs + w - 1
    ys = y + @y_offset
    ye = ys + h - 1
    command(CASET, [xs >> 8, xs & 0xFF, xe >> 8, xe & 0xFF])
    command(RASET, [ys >> 8, ys & 0xFF, ye >> 8, ye & 0xFF])
    command(RAMWR)
  end

  # Returns [x0, y0, x1, y1] (x1/y1 exclusive) clipped to the screen, or nil.
  def clip(x, y, w, h)
    x0 = x < 0 ? 0 : x
    y0 = y < 0 ? 0 : y
    x1 = x + w
    y1 = y + h
    x1 = @width if @width < x1
    y1 = @height if @height < y1
    return nil if x1 <= x0 || y1 <= y0
    [x0, y0, x1, y1]
  end
end
