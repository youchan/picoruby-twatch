MRuby::Gem::Specification.new('picoruby-watch-apps') do |spec|
  spec.license = 'MIT'
  spec.author  = 'youchan'
  spec.summary = 'Screens for the T-Watch: clock and presentation timer'

  spec.require_name = 'watch_apps'
  spec.add_dependency 'picoruby-twatch'
  spec.add_dependency 'picoruby-machine'
  spec.add_dependency 'picoruby-shinonome-go16'
end
