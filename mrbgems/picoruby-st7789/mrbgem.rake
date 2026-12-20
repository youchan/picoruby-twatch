MRuby::Gem::Specification.new('picoruby-st7789') do |spec|
  spec.license = 'MIT'
  spec.author  = 'youchan'
  spec.summary = 'ST7789 TFT display driver (RGB565, direct write without frame buffer)'

  spec.add_dependency 'picoruby-gpio'
  spec.add_dependency 'picoruby-spi'
  spec.add_dependency 'picoruby-bdffont'
end
