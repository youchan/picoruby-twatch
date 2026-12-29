require_relative 'utils/make_table'

MRuby::Gem::Specification.new('picoruby-shinonome-go16') do |spec|
  spec.license = 'MIT' # the font itself is in the public domain
  spec.author  = 'youchan'
  spec.summary = 'Shinonome Gothic 16px, small enough for the 2MB app partition'

  spec.require_name = 'shinonome' # what BDFFont.setup looks for
  spec.add_dependency 'picoruby-bdffont'
  cc.include_paths << "#{MRUBY_ROOT}/mrbgems/picoruby-bdffont/include"

  # The font data comes from PicoRuby's own picoruby-shinonome
  include_dir = "#{build_dir}/include"
  cc.include_paths << include_dir
  source_dir = "#{MRUBY_ROOT}/mrbgems/picoruby-shinonome/lib"
  ShinonomeGo16Table.make(
    kanji: "#{source_dir}/shinonome-0.9.11/bdf/shnmk16.bdf",
    ascii: "#{source_dir}/shinonome-0.9.11/bdf/shnm8x16a.bdf",
    jis0208: "#{source_dir}/JIS0208.TXT",
    output: "#{include_dir}/shinonome_go16_table.h"
  )
end
