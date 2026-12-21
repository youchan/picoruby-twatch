# Watch face: time (PCF8563) and battery level (AXP202).
#
# home/app.rb runs this in its own task, so the R2P2 shell still starts
# and you can use $watch from irb, e.g. to set the clock:
#
#   $watch.rtc.set(2026, 12, 21, 9, 30, 0)
#
# Power saving: the screen turns off after $screen_timeout_ms without a
# press of the side button, and the ESP32 then light-sleeps (the whole VM
# stops, the shell too) until the button is pressed again. While USB is
# connected it does not light-sleep, so the terminal keeps working. A press while
# the screen is on turns it off right away.
#
#   $screen_timeout_ms = 30_000  # keep the screen on longer
#   $screen_timeout_ms = 0       # never turn it off (e.g. while using irb)
#   $watch.brightness = 50
#
# NTP: put the Wi-Fi settings in home/config.yml (see home/config.yml.example)
# and the clock is set at startup. To sync again: $watch.sync_time
require "machine"
require "twatch"

$watch = TWatch.new unless $watch
$screen_timeout_ms = 10_000 unless $screen_timeout_ms
watch = $watch
display = watch.display
display.clear(ST7789::BLACK)

wdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
gray = ST7789.color(160, 160, 160)
yellow = ST7789.color(255, 200, 0)

# Set the clock from NTP at startup when home/config.yml exists
# (see TWatch#sync_time). Wi-Fi is turned off again right after.
if File.file?(TWatch::CONFIG_PATH)
  display.text(40, 100, "Syncing time...", font: "terminus_12x24", color: gray)
  begin
    message = watch.sync_time
    message_color = ST7789::GREEN
  rescue => e
    message = e.message
    message_color = ST7789::RED
    puts "sync_time: #{e.message}"
  end
  display.clear(ST7789::BLACK)
  display.text(8, 100, message, font: "terminus_8x16", color: message_color)
  sleep_ms 1500
  display.clear(ST7789::BLACK)
end

tick_ms = 200
sleep_poll_ms = 500 # how often the button is checked while asleep

last_min = -1
last_sec = -1
rtc_was_valid = nil
battery_wait = 0
current_wait = 0
awake_ms = 0

while true
  if !watch.screen_on?
    # Asleep: light-sleep between checks of the button. Light sleep stops the
    # UART too, so stay awake while USB is connected (the terminal keeps
    # working, and the battery is charging anyway).
    if watch.power.vbus_present?
      sleep_ms sleep_poll_ms
    else
      Machine.sleep(deep: false, source: :timer, ms: sleep_poll_ms)
    end
    if watch.button_pressed?
      watch.screen_on
      awake_ms = 0
      last_min = -1 # redraw everything: the screen still shows the old time
      last_sec = -1
      battery_wait = 0
      current_wait = 0
    end
    next
  end

  if watch.button_pressed?
    watch.screen_off
    next
  end
  if 0 < $screen_timeout_ms && $screen_timeout_ms <= awake_ms
    watch.screen_off
    next
  end

  if watch.rtc.valid?
    v = watch.rtc.read_values # [year, mon, mday, hour, min, sec, wday]
    if rtc_was_valid != true
      display.fill_rect(0, 180, 240, 24, ST7789::BLACK)
      rtc_was_valid = true
      last_min = -1
    end
    if v[4] != last_min
      display.text(40, 64, sprintf("%02d:%02d", v[3], v[4]), font: "terminus_16x32", scale: 2)
      date = sprintf("%04d-%02d-%02d ", v[0], v[1], v[2]) + wdays[PCF8563.wday(v[0], v[1], v[2])]
      display.text(64, 150, date, font: "terminus_8x16", color: gray)
      last_min = v[4]
    end
    if v[5] != last_sec
      display.text(200, 104, sprintf(":%02d", v[5]), font: "terminus_12x24", color: gray)
      last_sec = v[5]
    end
  elsif rtc_was_valid != false
    display.text(40, 64, "--:--", font: "terminus_16x32", scale: 2, color: gray)
    display.text(56, 186, "Set the clock", font: "terminus_8x16", color: yellow)
    rtc_was_valid = false
  end

  if battery_wait <= 0
    percent = watch.power.battery_percentage
    if percent
      color = percent < 20 ? ST7789::RED : (percent < 50 ? yellow : ST7789::GREEN)
      mark = watch.power.charging? ? "+" : " "
      display.text(180, 4, mark + sprintf("%3d", percent) + "%", font: "terminus_12x24", color: color)
    else
      display.text(180, 4, " ---%", font: "terminus_12x24", color: gray)
    end
    battery_wait = 50 # 50 x 200ms = 10s
  end
  battery_wait -= 1

  # Battery current / voltage, to see how much power the watch draws
  if current_wait <= 0
    power = watch.power
    if power.charging?
      line = sprintf("+%4dmA", power.battery_charge_current)
      line_color = ST7789::GREEN
    else
      line = sprintf("-%4dmA", power.battery_discharge_current)
      line_color = yellow
    end
    line = line + sprintf(" %4dmV", power.battery_voltage)
    display.text(64, 216, line, font: "terminus_8x16", color: line_color)
    current_wait = 10 # 10 x 200ms = 2s
  end
  current_wait -= 1

  sleep_ms tick_ms
  awake_ms += tick_ms
end
