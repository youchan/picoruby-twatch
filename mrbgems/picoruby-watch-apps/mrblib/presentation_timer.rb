require "machine"

# Count-down timer for talks.
#
# - Set the length with up/down swipes (+1 / -1 minute) or the - / + buttons
#   beside the time (only while stopped)
# - START / PAUSE and RESET buttons at the bottom
# - Turns yellow and vibrates once when warn_seconds are left, turns red and
#   vibrates three times at zero, then keeps counting the overtime (+mm:ss)
# - The screen stays on while it runs
class PresentationTimer < WatchScreen
  MIN_MINUTES = 1
  MAX_MINUTES = 99

  BUTTON_Y = 172
  BUTTON_H = 56
  TIME_Y   = 60
  TIME_H   = 64

  attr_reader :minutes, :state

  def initialize(watch, minutes: 5, warn_seconds: 60)
    super(watch)
    @minutes = minutes
    @warn_ms = warn_seconds * 1000
    @state = :idle # :idle, :running, :paused
    @remaining_ms = @minutes * 60_000
    @end_ms = 0
    @warned = false
    @finished = false
  end

  def name
    "timer"
  end

  def keep_awake?
    @state == :running
  end

  def enter
    display.text(8, 4, "TIMER", font: "terminus_12x24", color: GRAY)
    @shown = nil
    @shown_width = 0
    redraw_controls
  end

  def handle(event)
    if event.swipe?
      case event.direction
      when :up   then change_minutes(1)
      when :down then change_minutes(-1)
      end
      return
    end
    case event.button
    when :start_pause then @state == :running ? pause : start
    when :reset       then reset
    when :plus        then change_minutes(1)
    when :minus       then change_minutes(-1)
    end
  end

  def update(ms)
    remaining = remaining_ms(ms)
    if @state == :running
      if !@warned && remaining <= @warn_ms && 0 < remaining
        @warned = true
        @shown = nil
        @watch.vibrate(300)
      end
      if !@finished && remaining <= 0
        @finished = true
        @shown = nil
        3.times do
          @watch.vibrate(250)
          sleep_ms 150
        end
      end
    end
    draw_time(remaining)
  end

  def start
    now = Machine.board_millis
    if @state == :idle
      @warned = @remaining_ms <= @warn_ms
      @finished = false
    end
    @end_ms = now + @remaining_ms
    @state = :running
    redraw_controls
  end

  def pause
    @remaining_ms = @end_ms - Machine.board_millis
    @state = :paused
    redraw_controls
  end

  def reset
    @state = :idle
    @remaining_ms = @minutes * 60_000
    @warned = false
    @finished = false
    @shown = nil
    redraw_controls
  end

  def change_minutes(delta)
    return unless @state == :idle
    m = @minutes + delta
    m = MIN_MINUTES if m < MIN_MINUTES
    m = MAX_MINUTES if MAX_MINUTES < m
    @minutes = m
    @remaining_ms = m * 60_000
    @shown = nil
  end

  def remaining_ms(ms)
    @state == :running ? @end_ms - ms : @remaining_ms
  end

  def draw_time(remaining)
    if 0 < remaining
      secs = (remaining + 999) / 1000
      text = sprintf("%02d:%02d", secs / 60, secs % 60)
      color = remaining <= @warn_ms ? YELLOW : ST7789::WHITE
    else
      secs = (-remaining) / 1000
      text = sprintf("+%02d:%02d", secs / 60, secs % 60)
      color = ST7789::RED
    end
    return if text == @shown && color == @shown_color
    width = text.length * 32
    x = (display.width - width) / 2
    if @shown && width == @shown_width && color == @shown_color
      # Only redraw the characters that changed (usually just the last digit):
      # drawing at scale 2 is slow enough to make touches feel ignored
      i = 0
      while i < text.length
        if text[i] != @shown[i]
          display.text(x + i * 32, TIME_Y, text[i], font: "terminus_16x32", scale: 2, color: color)
        end
        i += 1
      end
    else
      # The text gets one character longer in overtime; clear what it leaves
      if width != @shown_width
        clear_w = @shown_width < width ? width : @shown_width
        display.fill_rect((display.width - clear_w) / 2, TIME_Y, clear_w, TIME_H, ST7789::BLACK)
      end
      display.text(x, TIME_Y, text, font: "terminus_16x32", scale: 2, color: color)
    end
    @shown = text
    @shown_width = width
    @shown_color = color
  end

  def redraw_controls
    t = touch
    t.clear_buttons
    # - / + beside the time, only while it can be set
    display.fill_rect(0, TIME_Y, 40, TIME_H, ST7789::BLACK)
    display.fill_rect(200, TIME_Y, 40, TIME_H, ST7789::BLACK)
    if @state == :idle
      display.text(14, TIME_Y + 20, "-", font: "terminus_12x24", color: GRAY)
      display.text(214, TIME_Y + 20, "+", font: "terminus_12x24", color: GRAY)
      t.add_button(:minus, 0, TIME_Y, 40, TIME_H)
      t.add_button(:plus, 200, TIME_Y, 40, TIME_H)
    end
    @shown = nil
    @shown_width = 0

    status =
      case @state
      when :idle    then "swipe up/down: time"
      when :running then "      running      "
      else               "      paused       "
      end
    center_text(136, status, 8, color: GRAY)

    label = @state == :running ? "PAUSE" : "START"
    draw_button(8, BUTTON_Y, 108, BUTTON_H, label, @state == :running ? YELLOW : ST7789::GREEN)
    t.add_button(:start_pause, 8, BUTTON_Y, 108, BUTTON_H)
    draw_button(124, BUTTON_Y, 108, BUTTON_H, "RESET", GRAY)
    t.add_button(:reset, 124, BUTTON_Y, 108, BUTTON_H)
  end
end
