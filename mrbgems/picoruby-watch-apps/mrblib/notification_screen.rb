require "machine"
require "json"
require "shinonome"
require "wifi_fetch"

# Notifications pulled from a server over Wi-Fi every interval_minutes.
#
# The watch sleeps in between: alarm_at wakes it at the next poll, which goes
# on in the background (TWatch#fetch_start): joining Wi-Fi and a TLS
# connection take seconds, or half a minute when the network is bad, and the
# watch must stay usable meanwhile. The screen only turns on (and the watch
# vibrates) when something new arrived.
#
# Server contract (home/config.yml: notify_url):
#
#   GET <notify_url>?since=<id of the newest notification the watch has>
#   Authorization: Bearer <notify_token>      (when notify_token is set)
#   200 [{"id": 12, "title": "Backup", "body": "finished"}, ...]
#
# ids must increase; return [] when there is nothing new. Titles and bodies
# may be in Japanese (Shinonome); what the font lacks is drawn as a geta mark.
#
# An https URL needs ca_file, a PEM file on the watch with the root
# certificates to trust: the server's certificate is always verified.
class NotificationScreen < WatchScreen
  MAX_KEPT = 20
  ITEMS_PER_PAGE = 3
  ITEM_H = 64
  LINE_CELLS = 29   # half-width (8px) characters in a line

  attr_reader :items, :last_error

  def initialize(watch, url:, interval_minutes: 15, token: nil, ca_file: "/home/ca.pem")
    super(watch)
    @url = url
    @token = token
    @ca_file = ca_file
    @interval_ms = interval_minutes * 60_000
    @items = []       # newest first: [id, title, body]
    @last_id = 0
    @scroll = 0
    @last_error = nil
    @checked_at = nil # "hh:mm"
    @fetching = false
    @status_changed = false
    # The boot has just used Wi-Fi for NTP; check a minute later
    @next_poll = Machine.board_millis + 60_000
  end

  def name
    "notify"
  end

  def alarm_at
    @next_poll
  end

  # Starts the poll; background picks up the result
  def alarm(ms)
    @next_poll = ms + @interval_ms
    begin
      sep = @url.include?("?") ? "&" : "?"
      headers = {}
      headers["Authorization"] = "Bearer #{@token}" if @token
      @watch.fetch_start("#{@url}#{sep}since=#{@last_id}", headers: headers, ca_file: @ca_file)
      @fetching = true
    rescue => e
      finish(e.message)
    end
    false
  end

  def busy?
    @fetching
  end

  def background(ms)
    response = WiFiFetch.take
    return false unless response
    @fetching = false
    count = 0
    begin
      count = receive(response[0], response[1])
      finish(nil)
    rescue => e
      finish(e.message)
    end
    return false if count == 0
    @scroll = 0
    2.times do
      @watch.vibrate(150)
      sleep_ms 120
    end
    true
  end

  def finish(error)
    @last_error = error
    puts "notify: #{error}" if error
    record_check_time
    @status_changed = true
  end

  # Polls now (also from irb: $watch_app.screens.last.poll_now)
  def poll_now
    @next_poll = Machine.board_millis
  end

  def enter
    display.text(8, 4, "NOTICES", font: "terminus_12x24", color: GRAY)
    draw_status
    draw_items
  end

  def update(ms)
    draw_status if @status_changed
  end

  def handle(event)
    return unless event.swipe?
    if event.direction == :up && @scroll + ITEMS_PER_PAGE < @items.size
      @scroll += 1
      draw_items
    elsif event.direction == :down && 0 < @scroll
      @scroll -= 1
      draw_items
    end
  end

  # Takes the response; returns how many new notifications arrived
  def receive(status, body)
    raise body if status == 0 # no response: the reason
    raise "HTTP #{status}" unless status == 200
    list = JSON.parse(body)
    raise "Not a JSON array" unless list.is_a?(Array)

    count = 0
    list.each do |n|
      next unless n.is_a?(Hash)
      id = n["id"].to_i
      next if id <= @last_id
      @items.unshift([id, n["title"].to_s, n["body"].to_s])
      @last_id = id
      count += 1
    end
    @items = @items[0, MAX_KEPT] if MAX_KEPT < @items.size
    count
  end

  def record_check_time
    rtc = @watch.rtc
    if rtc.valid?
      v = rtc.read_values
      @checked_at = sprintf("%02d:%02d", v[3], v[4])
    end
  end

  def draw_status
    @status_changed = false
    text =
      if @last_error
        "err " + @last_error
      elsif @checked_at
        "at " + @checked_at
      else
        "not yet"
      end
    text = Shinonome.split(text, 16)[0]
    display.fill_rect(104, 8, 136, 16, ST7789::BLACK)
    ascii = ascii?(text)
    x = ascii ? 240 - text.length * 8 - 4 : 108
    display.text(x, 8, text, font: ascii ? "terminus_8x16" : "shinonome_go16", color: @last_error ? ST7789::RED : GRAY)
  end

  def draw_items
    display.fill_rect(0, 34, 240, ITEM_H * ITEMS_PER_PAGE, ST7789::BLACK)
    if @items.empty?
      center_text(110, "No notifications", 8, color: GRAY)
      return
    end
    i = 0
    while i < ITEMS_PER_PAGE && @scroll + i < @items.size
      item = @items[@scroll + i]
      y = 34 + i * ITEM_H
      draw_title(y, item[1])
      line = Shinonome.split(item[2], LINE_CELLS)
      draw_line(y + 26, line[0])
      draw_line(y + 42, Shinonome.split(line[1], LINE_CELLS)[0])
      display.fill_rect(4, y + ITEM_H - 3, 232, 1, ST7789.color(60, 60, 60))
      i += 1
    end
  end

  # Titles are 24px high in ASCII and 16px, in the middle of that, otherwise
  def draw_title(y, title)
    if ascii?(title)
      display.text(4, y, clip(title, 19), font: "terminus_12x24", color: YELLOW)
    else
      display.text(4, y + 4, Shinonome.split(title, LINE_CELLS)[0], font: "shinonome_go16", color: YELLOW)
    end
  end

  def draw_line(y, text)
    display.text(4, y, text, font: ascii?(text) ? "terminus_8x16" : "shinonome_go16")
  end

  # Whether Terminus can draw it: it raises for anything but printable ASCII
  def ascii?(str)
    i = 0
    size = str.bytesize
    while i < size
      b = str.getbyte(i)
      return false if b < 0x20 || 0x7E < b
      i += 1
    end
    true
  end

  def clip(str, n)
    n < str.length ? str[0, n] : str
  end
end
