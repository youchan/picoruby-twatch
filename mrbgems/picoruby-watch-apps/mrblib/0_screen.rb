require "twatch"

# A screen of the watch. home/watch_face.rb switches between screens with
# left/right swipes and calls, while the screen is shown:
#
#   enter       draw everything (the display was cleared) and set up buttons
#   update(ms)  every tick (~200ms); ms is Machine.board_millis
#   handle(ev)  a TouchScreen::Event other than a left/right swipe
#   keep_awake? true while the screen must not turn off (e.g. a running timer)
class WatchScreen
  GRAY   = ST7789.color(160, 160, 160)
  YELLOW = ST7789.color(255, 200, 0)

  def initialize(watch)
    @watch = watch
  end

  def display
    @watch.display
  end

  def touch
    @watch.touch
  end

  def name
    ""
  end

  def enter
  end

  def update(ms)
  end

  def handle(event)
  end

  def keep_awake?
    false
  end

  # Draws str centered horizontally; char_width is the font cell width x scale
  def center_text(y, str, char_width, font: "terminus_8x16", scale: 1, color: nil, background: nil)
    x = (display.width - str.length * char_width) / 2
    x = 0 if x < 0
    display.text(x, y, str, font: font, scale: scale, color: color, background: background)
  end

  # A touch button: filled rectangle with a centered label (12x24 font)
  def draw_button(x, y, w, h, label, color = GRAY)
    display.fill_rect(x, y, w, h, color)
    display.text(x + (w - label.length * 12) / 2, y + (h - 24) / 2, label,
                 font: "terminus_12x24", color: ST7789::BLACK, background: color)
  end
end
