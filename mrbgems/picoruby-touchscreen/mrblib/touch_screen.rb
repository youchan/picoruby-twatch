require "machine"

# Gestures on a touch panel: swipes in four directions and taps on
# rectangular touch buttons.
#
#   touch = TouchScreen.new(FT6236.new(i2c: i2c), rotation: 2)
#   touch.add_button(:start, 60, 160, 120, 50)
#   loop do
#     event = touch.poll    # call often (every ~20ms) so swipes are tracked
#     next unless event
#     case event.type
#     when :swipe then puts event.direction   # :left :right :up :down
#     when :tap   then puts event.button      # :start, or nil outside any button
#     end
#   end
#
# Events are returned, not called back, so the caller decides what each one
# means on the current screen. Buttons can be replaced at any time with
# clear_buttons / add_button.
class TouchScreen
  class Event
    attr_reader :type, :direction, :x, :y, :button

    def initialize(type, x, y, direction = nil, button = nil)
      @type = type
      @x = x
      @y = y
      @direction = direction
      @button = button
    end

    def swipe?
      @type == :swipe
    end

    def tap?
      @type == :tap
    end
  end

  # Moving less than this (pixels) counts as a tap
  SWIPE_MIN = 40
  # A press longer than this (ms) is not a tap
  TAP_MAX_MS = 800

  attr_reader :width, :height
  attr_accessor :rotation

  # rotation: the display's rotation (ST7789 rotation 0..3), so that the
  # coordinates match what is drawn. Same mapping as LILYGO's TTGO library
  # for the T-Watch 2020 (rotation 2 = the panel's raw coordinates).
  def initialize(driver, width: 240, height: 240, rotation: 2)
    @driver = driver
    @width = width
    @height = height
    @rotation = rotation
    @buttons = []
    @start = nil
    @last = nil
    @start_ms = 0
  end

  def add_button(name, x, y, w, h)
    @buttons << [name, x, y, w, h]
    name
  end

  def clear_buttons
    @buttons = []
  end

  # name of the button containing (x, y), or nil
  def button_at(x, y)
    i = 0
    while i < @buttons.size
      b = @buttons[i]
      return b[0] if b[1] <= x && x < b[1] + b[3] && b[2] <= y && y < b[2] + b[4]
      i += 1
    end
    nil
  end

  def touching?
    !@start.nil?
  end

  # Forget a touch in progress (e.g. when the screen turns off)
  def reset
    @start = nil
    @last = nil
  end

  # Reads the panel once. Returns an Event when a touch has just ended as a
  # swipe or a tap, nil otherwise.
  def poll
    raw = @driver.point
    if raw
      p = transform(raw[0], raw[1])
      if @start.nil?
        @start = p
        @start_ms = Machine.board_millis
      end
      @last = p
      return nil
    end
    return nil if @start.nil?

    start = @start
    last = @last
    duration = Machine.board_millis - @start_ms
    reset
    gesture(start, last, duration)
  end

  def gesture(start, last, duration)
    dx = last[0] - start[0]
    dy = last[1] - start[1]
    adx = dx < 0 ? -dx : dx
    ady = dy < 0 ? -dy : dy
    if SWIPE_MIN <= adx || SWIPE_MIN <= ady
      direction =
        if ady < adx
          dx < 0 ? :left : :right
        else
          dy < 0 ? :up : :down
        end
      return Event.new(:swipe, start[0], start[1], direction)
    end
    return nil if TAP_MAX_MS < duration
    Event.new(:tap, start[0], start[1], nil, button_at(start[0], start[1]))
  end

  def transform(x, y)
    case @rotation
    when 0 then [@width - x, @height - y]
    when 1 then [@width - y, x]
    when 3 then [y, @height - x]
    else [x, y]
    end
  end
end
