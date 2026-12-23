require "machine"

# Pomodoro: FOCUS (25 min) and BREAK (5 min), one after the other.
#
# - START / PAUSE, SKIP (end this phase now) and RESET buttons
# - Unlike PresentationTimer the screen may turn off while it runs: the
#   watch sleeps and alarm_at wakes it when the phase ends; it vibrates and
#   the next phase starts by itself
class PomodoroTimer < WatchScreen
  RED   = ST7789.color(255, 80, 80)
  GREEN = ST7789.color(80, 220, 120)

  BUTTON_Y = 172
  BUTTON_H = 56

  attr_reader :phase, :state, :completed

  def initialize(watch, focus_minutes: 25, break_minutes: 5)
    super(watch)
    @focus_ms = focus_minutes * 60_000
    @break_ms = break_minutes * 60_000
    @phase = :focus   # :focus, :break
    @state = :idle    # :idle, :running, :paused
    @remaining_ms = @focus_ms
    @end_ms = 0
    @completed = 0    # finished focus phases
  end

  def name
    "pomodoro"
  end

  def alarm_at
    @state == :running ? @end_ms : nil
  end

  def enter
    display.text(8, 4, "POMODORO", font: "terminus_12x24", color: GRAY)
    forget_big_time
    redraw_controls
  end

  def handle(event)
    return unless event.tap?
    case event.button
    when :start_pause then @state == :running ? pause : start
    when :skip        then next_phase(Machine.board_millis, false)
    when :reset       then reset
    end
  end

  def update(ms)
    alarm(ms) if @state == :running && @end_ms <= ms
    draw_big_time(time_text(remaining_ms(ms)), phase_color)
  end

  # The phase is over: buzz and go on to the next one
  def alarm(ms)
    return false unless @state == :running && @end_ms <= ms
    if @phase == :focus
      3.times do
        @watch.vibrate(400)
        sleep_ms 200
      end
    else
      2.times do
        @watch.vibrate(200)
        sleep_ms 150
      end
    end
    next_phase(Machine.board_millis, true)
    true
  end

  def start
    @end_ms = Machine.board_millis + @remaining_ms
    @state = :running
    redraw_controls
  end

  def pause
    @remaining_ms = @end_ms - Machine.board_millis
    @remaining_ms = 0 if @remaining_ms < 0
    @state = :paused
    redraw_controls
  end

  def reset
    @phase = :focus
    @state = :idle
    @remaining_ms = @focus_ms
    @completed = 0
    redraw_controls
  end

  # keep_running: start the next phase right away (after an alarm); a SKIP
  # keeps the timer running only if it was running
  def next_phase(now, keep_running)
    running = keep_running || @state == :running
    if @phase == :focus
      @completed += 1
      @phase = :break
      @remaining_ms = @break_ms
    else
      @phase = :focus
      @remaining_ms = @focus_ms
    end
    if running
      @end_ms = now + @remaining_ms
      @state = :running
    else
      @state = :idle
    end
    redraw_controls
  end

  def remaining_ms(ms)
    r = @state == :running ? @end_ms - ms : @remaining_ms
    r < 0 ? 0 : r
  end

  def time_text(remaining)
    secs = (remaining + 999) / 1000
    sprintf("%02d:%02d", secs / 60, secs % 60)
  end

  def phase_color
    @phase == :focus ? RED : GREEN
  end

  def redraw_controls
    forget_big_time
    phase_label = @phase == :focus ? "FOCUS" : "BREAK"
    state_label =
      case @state
      when :idle    then "ready"
      when :running then "running"
      else               "paused"
      end
    status = sprintf("%s  %-7s  done %d", phase_label, state_label, @completed)
    center_text(136, status, 8, color: phase_color)

    t = touch
    t.clear_buttons
    label = @state == :running ? "PAUSE" : "START"
    draw_button(4, BUTTON_Y, 76, BUTTON_H, label, @state == :running ? YELLOW : ST7789::GREEN)
    t.add_button(:start_pause, 4, BUTTON_Y, 76, BUTTON_H)
    draw_button(82, BUTTON_Y, 76, BUTTON_H, "SKIP", GRAY)
    t.add_button(:skip, 82, BUTTON_Y, 76, BUTTON_H)
    draw_button(160, BUTTON_Y, 76, BUTTON_H, "RESET", GRAY)
    t.add_button(:reset, 160, BUTTON_Y, 76, BUTTON_H)
  end
end
