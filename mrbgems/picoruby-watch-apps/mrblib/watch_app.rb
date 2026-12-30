require "machine"

# Runs the screens: left/right swipes switch them, the side button and a
# timeout turn the screen off, and the ESP32 light-sleeps while it is off
# until the button is pressed or a screen's alarm_at comes (WatchScreen).
#
# While USB power is connected there is no timeout: connecting it turns the
# screen on, and it stays on until the button is pressed. The timeout starts
# when USB is disconnected.
#
#   WatchApp.new(watch, [ClockScreen.new(watch), PresentationTimer.new(watch)]).run
#
# (mruby/c has no lambdas, so this is a class rather than closures in
# home/watch_face.rb.)
class WatchApp
  TICK_MS = 30        # touch polling interval (swipes need a fast poll)
  UPDATE_MS = 200     # screens are redrawn at this interval
  SLEEP_POLL_MS = 500 # how often the button is checked while asleep
  BUSY_POLL_MS = 100  # the same while a screen is busy in the background
  USB_POLL_MS = 200   # how often USB power is checked

  attr_reader :screens, :current

  def initialize(watch, screens)
    @watch = watch
    @screens = screens
    @current = 0
    @awake_ms = 0
    @next_update = 0
    @usb = false
    @next_usb_check = 0
  end

  # $screen_timeout_ms (0 = never) is read every tick so it can be changed from irb
  def screen_timeout_ms
    $screen_timeout_ms || 10_000
  end

  def show(index)
    @current = index
    display = @watch.display
    display.clear(ST7789::BLACK)
    begin
      @screens[@current].enter
    rescue => e
      report(e)
    end
    # page dots at the bottom
    n = @screens.size
    i = 0
    while i < n
      display.fill_rect(120 - n * 6 + i * 12, 234, 6, 4, i == @current ? ST7789::WHITE : WatchScreen::GRAY)
      i += 1
    end
    @next_update = 0
  end

  # Index of the screen whose alarm comes first, or nil
  def next_alarm_index
    found = nil
    i = 0
    while i < @screens.size
      at = @screens[i].alarm_at
      found = i if at && (found.nil? || at < @screens[found].alarm_at)
      i += 1
    end
    found
  end

  def wake_up(index)
    @watch.screen_on
    @watch.touch.reset
    @awake_ms = 0
    show(index) # redraw everything: the screen still shows old values
  end

  def run
    show(@current)
    while true
      begin
        step
      rescue => e
        report(e)
        # Let the screen time out even if it fails on every tick
        sleep_ms UPDATE_MS
        @awake_ms += UPDATE_MS
      end
    end
  end

  # An error in a screen must not end the loop: the watch would freeze with
  # the button and touch dead until it is powered off.
  def report(error)
    puts "watch_app: #{@screens[@current].name}: #{error.message}"
  end

  # Index of a screen that is busy in the background, or nil
  def busy_index
    i = 0
    while i < @screens.size
      return i if @screens[i].busy?
      i += 1
    end
    nil
  end

  # Turns the screen on when USB power has just been connected
  def check_usb
    now = Machine.board_millis
    return if now < @next_usb_check
    @next_usb_check = now + USB_POLL_MS
    was = @usb
    @usb = @watch.power.vbus_present?
    wake_up(@current) if @usb && !was && !@watch.screen_on?
  end

  def step
    watch = @watch
    touch = watch.touch
    check_usb
    busy = busy_index
    if busy && @screens[busy].background(Machine.board_millis)
      if !watch.screen_on?
        wake_up(busy)
      elsif busy == @current || !@screens[@current].keep_awake?
        @awake_ms = 0
        show(busy)
      end
    end
    unless watch.screen_on?
      # Asleep: light-sleep between checks of the button. Light sleep stops
      # the UART too, so stay awake while USB is connected (the terminal keeps
      # working, and the battery is charging anyway).
      # A screen's alarm (e.g. a pomodoro phase ending) cuts the sleep short.
      # Light sleep would also stop what a busy screen does in the background.
      alarm_index = next_alarm_index
      wait = SLEEP_POLL_MS
      if alarm_index
        until_alarm = @screens[alarm_index].alarm_at - Machine.board_millis
        wait = until_alarm if until_alarm < wait
      end
      wait = BUSY_POLL_MS if busy && BUSY_POLL_MS < wait
      if 0 < wait
        if busy || @usb
          sleep_ms wait
        else
          Machine.sleep(deep: false, source: :timer, ms: wait)
        end
      end
      if alarm_index && @screens[alarm_index].alarm_at && @screens[alarm_index].alarm_at <= Machine.board_millis
        # The screen decides whether this is worth turning the screen on for
        # (a notification poll that found nothing goes back to sleep)
        wake_up(alarm_index) if @screens[alarm_index].alarm(Machine.board_millis)
      elsif watch.button_pressed?
        wake_up(@current)
      end
      return
    end

    screen = @screens[@current]
    if watch.button_pressed?
      watch.screen_off
      return
    end
    # Alarms come while the screen is on too: on USB it may never turn off
    alarm_index = next_alarm_index
    if alarm_index && @screens[alarm_index].alarm_at <= Machine.board_millis
      if @screens[alarm_index].alarm(Machine.board_millis)
        @awake_ms = 0
        # A running timer keeps its place, but the alarm may have drawn over it
        show(screen.keep_awake? ? @current : alarm_index)
      end
      return
    end

    @awake_ms = 0 if @usb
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
