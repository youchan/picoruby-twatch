require "machine"

# Runs the screens: left/right swipes switch them, the side button and a
# timeout turn the screen off, and the ESP32 light-sleeps while it is off.
#
#   WatchApp.new(watch, [ClockScreen.new(watch), PresentationTimer.new(watch)]).run
#
# (mruby/c has no lambdas, so this is a class rather than closures in
# home/watch_face.rb.)
class WatchApp
  TICK_MS = 30        # touch polling interval (swipes need a fast poll)
  UPDATE_MS = 200     # screens are redrawn at this interval
  SLEEP_POLL_MS = 500 # how often the button is checked while asleep

  attr_reader :screens, :current

  def initialize(watch, screens)
    @watch = watch
    @screens = screens
    @current = 0
    @awake_ms = 0
    @next_update = 0
  end

  # $screen_timeout_ms (0 = never) is read every tick so it can be changed from irb
  def screen_timeout_ms
    $screen_timeout_ms || 10_000
  end

  def show(index)
    @current = index
    display = @watch.display
    display.clear(ST7789::BLACK)
    @screens[@current].enter
    # page dots at the bottom
    n = @screens.size
    i = 0
    while i < n
      display.fill_rect(120 - n * 6 + i * 12, 234, 6, 4, i == @current ? ST7789::WHITE : WatchScreen::GRAY)
      i += 1
    end
    @next_update = 0
  end

  def run
    show(@current)
    while true
      step
    end
  end

  def step
    watch = @watch
    touch = watch.touch
    unless watch.screen_on?
      # Asleep: light-sleep between checks of the button. Light sleep stops
      # the UART too, so stay awake while USB is connected (the terminal keeps
      # working, and the battery is charging anyway).
      if watch.power.vbus_present?
        sleep_ms SLEEP_POLL_MS
      else
        Machine.sleep(deep: false, source: :timer, ms: SLEEP_POLL_MS)
      end
      if watch.button_pressed?
        watch.screen_on
        touch.reset
        @awake_ms = 0
        show(@current) # redraw everything: the screen still shows old values
      end
      return
    end

    screen = @screens[@current]
    if watch.button_pressed?
      watch.screen_off
      return
    end
    timeout = screen_timeout_ms
    if 0 < timeout && timeout <= @awake_ms && !screen.keep_awake?
      watch.screen_off
      return
    end

    event = touch.poll
    if event
      @awake_ms = 0
      n = @screens.size
      if event.swipe? && event.direction == :left
        show((@current + 1) % n)
      elsif event.swipe? && event.direction == :right
        show((@current + n - 1) % n)
      else
        screen.handle(event)
        @next_update = 0
      end
    end

    now = Machine.board_millis
    if @next_update <= now
      @screens[@current].update(now)
      @next_update = now + UPDATE_MS
    end

    sleep_ms TICK_MS
    @awake_ms += TICK_MS
  end
end
