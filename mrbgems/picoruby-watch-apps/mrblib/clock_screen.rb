# Time, date and battery
class ClockScreen < WatchScreen
  WDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

  def name
    "clock"
  end

  def enter
    touch.clear_buttons
    @last_min = -1
    @last_sec = -1
    @rtc_was_valid = nil
    @next_battery_ms = 0
    @next_current_ms = 0
  end

  def update(ms)
    rtc = @watch.rtc
    if rtc.valid?
      v = rtc.read_values # [year, mon, mday, hour, min, sec, wday]
      if @rtc_was_valid != true
        display.fill_rect(0, 180, 240, 24, ST7789::BLACK)
        @rtc_was_valid = true
        @last_min = -1
      end
      if v[4] != @last_min
        display.text(40, 64, sprintf("%02d:%02d", v[3], v[4]), font: "terminus_16x32", scale: 2)
        date = sprintf("%04d-%02d-%02d ", v[0], v[1], v[2]) + WDAYS[PCF8563.wday(v[0], v[1], v[2])]
        display.text(64, 150, date, font: "terminus_8x16", color: GRAY)
        @last_min = v[4]
      end
      if v[5] != @last_sec
        display.text(200, 104, sprintf(":%02d", v[5]), font: "terminus_12x24", color: GRAY)
        @last_sec = v[5]
      end
    elsif @rtc_was_valid != false
      display.text(40, 64, "--:--", font: "terminus_16x32", scale: 2, color: GRAY)
      display.text(56, 186, "Set the clock", font: "terminus_8x16", color: YELLOW)
      @rtc_was_valid = false
    end

    power = @watch.power
    if @next_battery_ms <= ms
      percent = power.battery_percentage
      if percent
        color = percent < 20 ? ST7789::RED : (percent < 50 ? YELLOW : ST7789::GREEN)
        mark = power.charging? ? "+" : " "
        display.text(180, 4, mark + sprintf("%3d", percent) + "%", font: "terminus_12x24", color: color)
      else
        display.text(180, 4, " ---%", font: "terminus_12x24", color: GRAY)
      end
      @next_battery_ms = ms + 10_000
    end

    # Battery current / voltage, to see how much power the watch draws
    if @next_current_ms <= ms
      if power.charging?
        line = sprintf("+%4dmA", power.battery_charge_current)
        line_color = ST7789::GREEN
      else
        line = sprintf("-%4dmA", power.battery_discharge_current)
        line_color = YELLOW
      end
      line = line + sprintf(" %4dmV", power.battery_voltage)
      display.text(64, 216, line, font: "terminus_8x16", color: line_color)
      @next_current_ms = ms + 2_000
    end
  end
end
