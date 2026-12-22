MRuby::Gem::Specification.new('picoruby-twatch') do |spec|
  spec.license = 'MIT'
  spec.author  = 'youchan'
  spec.summary = 'LILYGO T-Watch 2020 V1 board support'

  spec.add_dependency 'picoruby-gpio'
  spec.add_dependency 'picoruby-i2c'
  spec.add_dependency 'picoruby-spi'
  spec.add_dependency 'picoruby-pwm'
  spec.add_dependency 'picoruby-axp202'
  spec.add_dependency 'picoruby-pcf8563'
  spec.add_dependency 'picoruby-st7789'
  spec.add_dependency 'picoruby-touchscreen'
  spec.add_dependency 'picoruby-yaml'
  spec.add_dependency 'picoruby-network'
  spec.add_dependency 'picoruby-socket'
  spec.add_dependency 'picoruby-net-ntp'
end
