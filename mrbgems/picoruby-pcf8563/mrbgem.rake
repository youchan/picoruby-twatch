MRuby::Gem::Specification.new('picoruby-pcf8563') do |spec|
  spec.license = 'MIT'
  spec.author  = 'youchan'
  spec.summary = 'NXP PCF8563 real-time clock driver (T-Watch 2020)'

  spec.add_dependency 'picoruby-i2c'
  spec.add_dependency 'picoruby-time'
end
