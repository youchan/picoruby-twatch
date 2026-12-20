require "twatch"

watch = TWatch.new
display = watch.display
display.clear(ST7789::BLACK)

display.text(8, 8, "Hello, T-Watch!")
display.text(8, 32, "PicoRuby", font: "terminus_16x32", color: ST7789.color(255, 64, 64))
display.text(8, 80, "terminus_12x24", font: "terminus_12x24", color: ST7789::GREEN)
display.text(8, 120, "scale 2", scale: 2, color: ST7789::BLUE, background: ST7789::WHITE)

display.text(8, 200, "Battery: #{watch.power.battery_voltage} mV", font: "terminus_6x12")
