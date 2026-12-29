require "fileutils"

# Converts the Shinonome BDF files to a C header:
#
#   ascii  0x20..0x7E, 16 bytes each (8x16)
#   jis    JIS X 0208 rows 1-8 (kana, symbols, ...) and 16-47 (level 1 kanji),
#          only the characters that exist, 32 bytes each (16x16), in the order
#          of their Unicode code points
#   unicode  those code points, for a binary search
#
# Level 2 kanji (rows 48-84, rare) are left out: with them it is ~250KB and
# doesn't fit next to the rest of the firmware.
module ShinonomeGo16Table
  ROWS = [*0x21..0x28, *0x30..0x4F]

  def self.make(kanji:, ascii:, jis0208:, output:)
    sources = [kanji, ascii, jis0208, __FILE__]
    return if File.exist?(output) && sources.all? { |f| File.mtime(f) <= File.mtime(output) }

    puts "Building #{output}"
    glyphs = read_bdf(kanji)
    chars = []
    File.foreach(jis0208) do |line|
      next unless line.start_with?("0x")
      _, jis, unicode = line.split.first(3).map { |s| s.to_i(16) }
      # ASCII characters have their own half-width glyphs
      next if unicode < 0x80 || !ROWS.include?(jis >> 8) || !glyphs[jis]
      chars << [unicode, glyphs[jis]]
    end
    chars = chars.sort_by(&:first)
    half = read_bdf(ascii)

    FileUtils.mkdir_p(File.dirname(output))
    File.write(output, <<~C)
      #include <stdint.h>
      #define GO16_COUNT #{chars.size}
      static const uint8_t go16_ascii[#{0x7F - 0x20}][16] = {
      #{(0x20..0x7E).map { |c| "  {#{half.fetch(c).join(",")}}," }.join("\n")}
      };
      static const uint16_t go16_unicode[GO16_COUNT] = {
      #{chars.map(&:first).each_slice(12).map { |s| "  #{s.join(",")}," }.join("\n")}
      };
      static const uint8_t go16_glyph[GO16_COUNT][32] = {
      #{chars.map { |_, rows| "  {#{rows.flat_map { |r| [r >> 8, r & 0xFF] }.join(",")}}," }.join("\n")}
      };
    C
  end

  # { code => [row bits x 16] }
  def self.read_bdf(path)
    glyphs = {}
    code = rows = nil
    File.foreach(path, encoding: "BINARY") do |line|
      case line
      when /\AENCODING (\d+)/ then code = $1.to_i
      when /\ABITMAP/ then rows = []
      when /\AENDCHAR/
        raise "#{path}: #{code} is not 16 rows high" unless rows.size == 16
        glyphs[code] = rows
        rows = nil
      else
        rows << line.strip.to_i(16) if rows
      end
    end
    glyphs
  end
end
