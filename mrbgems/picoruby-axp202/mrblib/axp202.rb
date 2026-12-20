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

  # Battery voltage in millivolts (1.1mV / LSB)
  def battery_voltage
    write_register(REG_ADC_ENABLE1, read_register(REG_ADC_ENABLE1) | 0x80)
    data = @i2c.read(@address, 2, REG_BATT_VOLTAGE)
    raw = (data.getbyte(0) << 4) | (data.getbyte(1) & 0x0F)
    raw * 11 / 10
  end
end
