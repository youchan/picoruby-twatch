# Watch face: screens switched with left/right swipes.
#
#   ClockScreen        time, date, battery (picoruby-watch-apps)
#   PresentationTimer  count-down timer for talks
#   PomodoroTimer      25 min focus / 5 min break; the watch sleeps in between
#   NotificationScreen notices pulled from a server every 15 min (if notify_url is set)
#
# home/app.rb runs this in its own task, so the R2P2 shell still starts
# and you can use $watch from irb, e.g. to set the clock:
#
#   $watch.rtc.set(2026, 12, 21, 9, 30, 0)
#
# Power saving: the screen turns off after $screen_timeout_ms without a
# touch or a press of the side button (not while the timer runs), and the
# ESP32 then light-sleeps (the whole VM stops, the shell too) until the
# button is pressed again. While USB is connected the screen stays on and it
# does not light-sleep, so the terminal keeps working. A press while the
# screen is on turns it off right away, on USB too.
#
#   $screen_timeout_ms = 30_000  # keep the screen on longer
#   $screen_timeout_ms = 0       # never turn it off (on battery too)
#   $watch.brightness = 50
#
# Settings in home/config.yml (see home/config.yml.example): Wi-Fi/NTP (the
# clock is set at startup; to sync again: $watch.sync_time) and the timer.
require "machine"
require "twatch"
require "watch_apps"

$watch = TWatch.new unless $watch
$screen_timeout_ms = 10_000 unless $screen_timeout_ms
watch = $watch
display = watch.display
display.clear(ST7789::BLACK)

# Set the clock from NTP at startup when home/config.yml exists
# (see TWatch#sync_time). Wi-Fi is turned off again right after.
if watch.wifi_configured?
  display.text(40, 100, "Syncing time...", font: "terminus_12x24", color: WatchScreen::GRAY)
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
end

config = watch.config
screens = [
  ClockScreen.new(watch),
  PresentationTimer.new(watch,
    minutes: (config["presentation_minutes"] || 5).to_i,
    warn_seconds: (config["presentation_warn_seconds"] || 60).to_i),
  PomodoroTimer.new(watch,
    focus_minutes: (config["pomodoro_focus_minutes"] || 25).to_i,
    break_minutes: (config["pomodoro_break_minutes"] || 5).to_i)
]
if config["notify_url"]
  token = config["notify_token"].to_s
  screens << NotificationScreen.new(watch,
    url: config["notify_url"].to_s,
    interval_minutes: (config["notify_interval_minutes"] || 15).to_i,
    token: token.empty? ? nil : token,
    ca_file: (config["notify_ca_file"] || "/home/ca.pem").to_s)
end
$watch_app = WatchApp.new(watch, screens)
$watch_app.run
