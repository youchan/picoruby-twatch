require "time"
require "i2c"

# NXP PCF8563 real-time clock. The time is kept as local time in BCD
# (same interface as picoruby-adafruit_pcf8523: #current_time / #current_time=).
class PCF8563
  ADDRESS = 0x51

  REG_CONTROL1 = 0x00 # bit5 STOP
  REG_SECONDS  = 0x02 # bit7 VL: clock integrity is not guaranteed

  def initialize(i2c:, address: ADDRESS)
    @i2c = i2c
    @address = address
  end

  attr_reader :i2c

  # false after the backup power was lost (the time has to be set again)
  def valid?
    (@i2c.read(@address, 1, REG_SECONDS).getbyte(0) & 0x80) == 0
  end

  # [year, month, mday, hour, min, sec, wday]
  def read_values
    raw = @i2c.read(@address, 7, REG_SECONDS)
    [
      bcd(raw.getbyte(6)) + ((raw.getbyte(5) & 0x80) == 0 ? 2000 : 2100),
      bcd(raw.getbyte(5) & 0x1F),
      bcd(raw.getbyte(3) & 0x3F),
      bcd(raw.getbyte(2) & 0x3F),
      bcd(raw.getbyte(1) & 0x7F),
      bcd(raw.getbyte(0) & 0x7F),
      raw.getbyte(4) & 0x07
    ]
  end

  def current_time
    v = read_values
    Time.local(v[0], v[1], v[2], v[3], v[4], v[5])
  end

  def current_time=(time)
    set(time.year, time.mon, time.mday, time.hour, time.min, time.sec, time.wday)
    time
  end

  # Writing the seconds register also clears the VL flag.
  def set(year, month, mday, hour, min, sec, wday = nil)
    wday = PCF8563.wday(year, month, mday) unless wday
    if year < 2000 || 2199 < year
      raise ArgumentError.new("out of range :year. (expected 2000..2199)")
    end
    century = 2100 <= year ? 0x80 : 0x00
    @i2c.write(@address, REG_CONTROL1, 0x00) # make sure the clock runs
    @i2c.write(@address, REG_SECONDS,
      [to_bcd(sec), to_bcd(min), to_bcd(hour), to_bcd(mday), wday & 0x07,
       to_bcd(month) | century, to_bcd(year % 100)])
    nil
  end

  # 0 = Sunday (Sakamoto's algorithm)
  def self.wday(year, month, mday)
    t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
    year -= 1 if month < 3
    (year + year / 4 - year / 100 + year / 400 + t[month - 1] + mday) % 7
  end

  def bcd(value)
    (value >> 4) * 10 + (value & 0x0F)
  end

  def to_bcd(value)
    ((value / 10) << 4) | (value % 10)
  end
end
