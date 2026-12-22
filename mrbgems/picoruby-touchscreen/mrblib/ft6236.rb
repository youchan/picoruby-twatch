require "i2c"

# FocalTech FT6236 / FT6206 capacitive touch controller (T-Watch 2020: I2C 0x38).
# Reports the first touch point in the panel's own coordinates.
class FT6236
  ADDRESS = 0x38

  REG_TD_STATUS = 0x02 # [3:0] number of touch points, then P1_XH, P1_XL, P1_YH, P1_YL

  def initialize(i2c:, address: ADDRESS)
    @i2c = i2c
    @address = address
  end

  # [x, y] of the first touch point, or nil when nothing touches the panel
  def point
    data = @i2c.read(@address, 5, REG_TD_STATUS)
    count = data.getbyte(0) & 0x0F
    return nil if count == 0 || 2 < count
    x = ((data.getbyte(1) & 0x0F) << 8) | data.getbyte(2)
    y = ((data.getbyte(3) & 0x0F) << 8) | data.getbyte(4)
    [x, y]
  end
end
