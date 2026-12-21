require "i2c"

# X-Powers AXP202 power management IC.
#
# On the T-Watch 2020 V1 the display (and its backlight) is powered from LDO2,
# so LDO2 has to be turned on before anything shows up on the screen.
class AXP202
  ADDRESS = 0x35

  REG_POWER_OUTPUT  = 0x12 # bit0 EXTEN, bit1 DCDC3, bit2 LDO2, bit3 LDO4, bit4 DCDC2, bit6 LDO3
  REG_LDO24_VOLTAGE = 0x28 # [7:4] LDO2, [3:0] LDO4
  REG_ADC_ENABLE1   = 0x82 # bit7 battery voltage
  REG_BATT_VOLTAGE  = 0x78 # 0x78 [7:0] = bits 11..4, 0x79 [3:0] = bits 3..0

  LDO2_BIT = 0x04

  def initialize(i2c:, address: ADDRESS)
    @i2c = i2c
    @address = address
  end

  def read_register(reg)
    @i2c.read(@address, 1, reg).getbyte(0)
  end

  def write_register(reg, value)
    @i2c.write(@address, reg, value)
  end

  # LDO2: 1.8V - 3.3V, 100mV step
  def ldo2_voltage=(millivolts)
    millivolts = 1800 if millivolts < 1800
    millivolts = 3300 if 3300 < millivolts
    step = (millivolts - 1800) / 100
    write_register(REG_LDO24_VOLTAGE, (read_register(REG_LDO24_VOLTAGE) & 0x0F) | (step << 4))
  end

  def ldo2_enabled?
    (read_register(REG_POWER_OUTPUT) & LDO2_BIT) != 0
  end

  def enable_ldo2
    write_register(REG_POWER_OUTPUT, read_register(REG_POWER_OUTPUT) | LDO2_BIT)
  end

  def disable_ldo2
    write_register(REG_POWER_OUTPUT, read_register(REG_POWER_OUTPUT) & ~LDO2_BIT & 0xFF)
  end

  REG_POWER_STATUS  = 0x00 # bit5 VBUS present, bit2 battery is charging (current direction)
  REG_CHARGE_STATUS = 0x01 # bit6 charging, bit5 battery connected
  REG_FUEL_GAUGE    = 0xB9 # bit7 1: not available, [6:0] percentage

  def vbus_present?
    (read_register(REG_POWER_STATUS) & 0x20) != 0
  end

  def battery_connected?
    (read_register(REG_CHARGE_STATUS) & 0x20) != 0
  end

  def charging?
    (read_register(REG_CHARGE_STATUS) & 0x40) != 0
  end

  # Battery level 0..100 from the AXP202 fuel gauge.
  # Falls back to a rough estimate from the voltage (3.3V..4.2V) when the
  # gauge has no value. nil without a battery.
  def battery_percentage
    return nil unless battery_connected?
    gauge = read_register(REG_FUEL_GAUGE)
    return gauge & 0x7F if (gauge & 0x80) == 0
    mv = battery_voltage
    percent = (mv - 3300) / 9
    percent = 0 if percent < 0
    percent = 100 if 100 < percent
    percent
  end

  REG_BATT_CHARGE_CURRENT    = 0x7A # 0x7A [7:0] = bits 11..4, 0x7B [3:0] = bits 3..0
  REG_BATT_DISCHARGE_CURRENT = 0x7C # 0x7C [7:0] = bits 12..5, 0x7D [4:0] = bits 4..0

  # Battery charge / discharge current in milliamps (0.5mA / LSB)
  def battery_charge_current
    enable_battery_current_adc
    data = @i2c.read(@address, 2, REG_BATT_CHARGE_CURRENT)
    ((data.getbyte(0) << 4) | (data.getbyte(1) & 0x0F)) / 2
  end

  def battery_discharge_current
    enable_battery_current_adc
    data = @i2c.read(@address, 2, REG_BATT_DISCHARGE_CURRENT)
    ((data.getbyte(0) << 5) | (data.getbyte(1) & 0x1F)) / 2
  end

  def enable_battery_current_adc
    adc = read_register(REG_ADC_ENABLE1)
    write_register(REG_ADC_ENABLE1, adc | 0xC0) if (adc & 0xC0) != 0xC0 # bit7 voltage, bit6 current
  end

  REG_IRQ_ENABLE3 = 0x42 # bit1 PEK short press, bit0 PEK long press
  REG_IRQ_STATUS3 = 0x4A # same bits; write 1 to clear

  PEK_SHORT_PRESS = 0x02
  PEK_LONG_PRESS  = 0x01

  # The power key (PEK, the side button) is latched by the AXP202 as an IRQ
  # status bit, so a press is not missed while the CPU sleeps.
  # Only the short press is used; the long press is left to the AXP202's own
  # power-off (see enable_long_press_power_off).
  def enable_pek_irq
    write_register(REG_IRQ_ENABLE3, read_register(REG_IRQ_ENABLE3) | PEK_SHORT_PRESS)
    write_register(REG_IRQ_STATUS3, PEK_SHORT_PRESS | PEK_LONG_PRESS)
  end

  REG_PEK_SETTING = 0x36 # bit3: power off on a long press, [1:0] 4s/6s/8s/10s
  POWER_OFF_TIMES = [4, 6, 8, 10]

  # Holding the side button for this long turns the watch off (done by the
  # AXP202 itself, whatever the ESP32 is doing).
  def enable_long_press_power_off(seconds = 6)
    index = POWER_OFF_TIMES.index(seconds) || 1
    write_register(REG_PEK_SETTING, (read_register(REG_PEK_SETTING) & 0xF4) | 0x08 | index)
  end

  # true once per short press (clears the latched status)
  def pek_short_pressed?
    if (read_register(REG_IRQ_STATUS3) & PEK_SHORT_PRESS) != 0
      write_register(REG_IRQ_STATUS3, PEK_SHORT_PRESS)
      true
    else
      false
    end
  end

  # Battery voltage in millivolts (1.1mV / LSB)
  def battery_voltage
    write_register(REG_ADC_ENABLE1, read_register(REG_ADC_ENABLE1) | 0x80)
    data = @i2c.read(@address, 2, REG_BATT_VOLTAGE)
    raw = (data.getbyte(0) << 4) | (data.getbyte(1) & 0x0F)
    raw * 11 / 10
  end
end
