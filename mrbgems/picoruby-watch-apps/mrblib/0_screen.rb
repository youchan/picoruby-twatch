require "twatch"

# A screen of the watch. home/watch_face.rb switches between screens with
# left/right swipes and calls, while the screen is shown:
#
#   enter       draw everything (the display was cleared) and set up buttons
#   update(ms)  every tick (~200ms); ms is Machine.board_millis
#   handle(ev)  a TouchScreen::Event other than a left/right swipe
#   keep_awake? true while the screen must not turn off (e.g. a running timer)
#   alarm_at    when to wake the watch for this screen (e.g. a pomodoro phase ends)
#   alarm(ms)   called at that time; true = turn the screen on and show this screen
#   busy?       true while something started by alarm goes on in the background
#   background(ms) every tick while busy, screen on or off; true = like alarm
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

  # Machine.board_millis at which this screen wants the watch woken up from
  # sleep (nil = never). WatchApp then calls alarm(ms), whether the screen is
  # on or off, and turns the screen on and shows this screen if it returns true
  # (a screen that must stay awake, like a running timer, is not replaced).
  def alarm_at
    nil
  end

  def alarm(ms)
    false
  end

  # While true (e.g. a fetch over Wi-Fi), WatchApp keeps out of light sleep and
  # calls background(ms) at every tick, whichever screen is shown. Returning
  # true shows this screen, turning the display on if it is off.
  def busy?
    false
  end

  def background(ms)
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

  BIG_Y = 60
  BIG_H = 64

  # Big "mm:ss" (terminus 16x32 at scale 2) centered at BIG_Y. Remembers what
  # is shown and redraws only the characters that changed: drawing at scale 2
  # is slow enough to make touches feel ignored if done every second.
  # Call forget_big_time when the area was cleared.
  def draw_big_time(text, color)
    return if text == @shown && color == @shown_color
    width = text.length * 32
    x = (display.width - width) / 2
    if @shown && width == @shown_width && color == @shown_color
      # Only redraw the characters that changed (usually just the last digit):
      # drawing at scale 2 is slow enough to make touches feel ignored
      i = 0
      while i < text.length
        if text[i] != @shown[i]
          display.text(x + i * 32, BIG_Y, text[i], font: "terminus_16x32", scale: 2, color: color)
        end
        i += 1
      end
    else
      # The text gets one character longer in overtime; clear what it leaves
      if width != @shown_width
        clear_w = @shown_width < width ? width : @shown_width
        display.fill_rect((display.width - clear_w) / 2, BIG_Y, clear_w, BIG_H, ST7789::BLACK)
      end
      display.text(x, BIG_Y, text, font: "terminus_16x32", scale: 2, color: color)
    end
    @shown = text
    @shown_width = width
    @shown_color = color
  end

  def forget_big_time
    @shown = nil
    @shown_width = 0
    @shown_color = nil
  end
end
