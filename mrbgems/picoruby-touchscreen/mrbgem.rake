MRuby::Gem::Specification.new('picoruby-touchscreen') do |spec|
  spec.license = 'MIT'
  spec.author  = 'youchan'
  spec.summary = 'FT6236 touch panel driver with swipe and touch-button detection'

  spec.add_dependency 'picoruby-i2c'
  spec.add_dependency 'picoruby-machine'
end
