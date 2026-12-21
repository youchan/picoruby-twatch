require "gpio"
require "i2c"
require "spi"
require "pwm"
require "axp202"
require "pcf8563"
require "st7789"

# LILYGO T-Watch 2020 V1
#
#   watch = TWatch.new
#   watch.display.text(0, 0, "Hello")
class TWatch
  # Internal I2C bus (AXP202, BMA423, PCF8563)
  I2C_SDA = 21
  I2C_SCL = 22

  # ST7789 240x240
  TFT_SCK  = 18
  TFT_MOSI = 19
  TFT_CS   = 5
  TFT_DC   = 27
  TFT_BL   = 12

  attr_reader :i2c, :power, :rtc

  def initialize
    @i2c = I2C.new(unit: :ESP32_I2C0, frequency: 400_000, sda_pin: I2C_SDA, scl_pin: I2C_SCL)
    @power = AXP202.new(i2c: @i2c)
    @rtc = PCF8563.new(i2c: @i2c)
    @display = nil
    @backlight = nil
    @brightness = 100
  end

  # rotation 2 is upright when worn on the wrist (crown on the right)
  def display(rotation: 2)
    return @display if @display
    # The display and its backlight are powered from AXP202 LDO2.
    @power.ldo2_voltage = 3300
    @power.enable_ldo2
    # T-Watch's TFT pins (MOSI=19) are not VSPI's IO_MUX pins (MOSI=23), so the
    # signals go through the GPIO matrix, which limits SPI to < 26.67MHz.
    spi = SPI.new(unit: :ESP32_VSPI_HOST, frequency: 26_000_000,
                  sck_pin: TFT_SCK, copi_pin: TFT_MOSI, cs_pin: TFT_CS, mode: 0)
    @display = ST7789.new(spi: spi, dc_pin: TFT_DC, rotation: rotation)
    backlight(true)
    @display
  end

  attr_reader :brightness

  # Backlight brightness in percent (0 = off). PWM on TFT_BL.
  # The ESP32 PWM port uses a 14-bit LEDC timer, so it cannot go above ~4.8kHz.
  def brightness=(percent)
    percent = 0 if percent < 0
    percent = 100 if 100 < percent
    @brightness = percent
    @backlight = PWM.new(TFT_BL, frequency: 1000, duty: percent) unless @backlight
    @backlight.duty(percent)
  end

  # Turns the backlight off / on, keeping the brightness level for the next on.
  def backlight(on)
    level = @brightness
    level = 100 if level == 0
    self.brightness = on ? level : 0
    @brightness = level
  end
end
