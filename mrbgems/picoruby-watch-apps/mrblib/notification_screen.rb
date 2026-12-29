require "machine"
require "uri"
require "net/http"
require "json"

# Notifications pulled from a server over Wi-Fi every interval_minutes.
#
# The watch sleeps in between: alarm_at wakes it at the next poll, it joins
# Wi-Fi, GETs the URL, disconnects again, and only turns the screen on (and
# vibrates) when something new arrived.
#
# Server contract (home/config.yml: notify_url):
#
#   GET <notify_url>?since=<id of the newest notification the watch has>
#   Authorization: Bearer <notify_token>      (when notify_token is set)
#   200 [{"id": 12, "title": "Backup", "body": "finished"}, ...]
#
# ids must increase; return [] when there is nothing new. The text font is
# ASCII only (Terminus), so any other character is shown as "?".
#
# An https URL needs ca_file, a PEM file on the watch with the root
# certificates to trust: the server's certificate is always verified.
class NotificationScreen < WatchScreen
  MAX_KEPT = 20
  ITEMS_PER_PAGE = 3
  ITEM_H = 64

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
    # The boot has just used Wi-Fi for NTP; check a minute later
    @next_poll = Machine.board_millis + 60_000
  end

  def name
    "notify"
  end

  def alarm_at
    @next_poll
  end

  def alarm(ms)
    @next_poll = ms + @interval_ms
    count = 0
    begin
      count = fetch
      @last_error = nil
    rescue => e
      @last_error = e.message
      puts "notify: #{e.message}"
    end
    record_check_time
    return false if count == 0
    @scroll = 0
    2.times do
      @watch.vibrate(150)
      sleep_ms 120
    end
    true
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

  # Returns how many new notifications arrived
  def fetch
    sep = @url.include?("?") ? "&" : "?"
    uri = URI.parse("#{@url}#{sep}since=#{@last_id}")
    headers = {}
    headers["Authorization"] = "Bearer #{@token}" if @token
    @watch.wifi_connect
    response = nil
    begin
      http = Net::HTTP.new(uri.host, uri.port)
      if uri.scheme == "https"
        http.use_ssl = true
        http.ca_file = @ca_file
      end
      http.open_timeout = 10
      http.read_timeout = 10
      http.start do |h|
        response = h.get(uri.request_uri, headers)
      end
    ensure
      @watch.wifi_disconnect
    end
    raise "No response" unless response
    raise "HTTP #{response.code}" unless response.code.to_s == "200"
    list = JSON.parse(response.body.to_s)
    raise "Not a JSON array" unless list.is_a?(Array)

    count = 0
    list.each do |n|
      next unless n.is_a?(Hash)
      id = n["id"].to_i
      next if id <= @last_id
      @items.unshift([id, printable(n["title"].to_s), printable(n["body"].to_s)])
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
    text =
      if @last_error
        "err " + @last_error
      elsif @checked_at
        "at " + @checked_at
      else
        "not yet"
      end
    text = clip(printable(text), 16)
    display.fill_rect(104, 8, 136, 16, ST7789::BLACK)
    display.text(240 - text.length * 8 - 4, 8, text, font: "terminus_8x16", color: @last_error ? ST7789::RED : GRAY)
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
      display.text(4, y, clip(item[1], 19), font: "terminus_12x24", color: YELLOW)
      body = item[2]
      display.text(4, y + 26, clip(body, 29), font: "terminus_8x16")
      display.text(4, y + 42, clip(body[29, 29].to_s, 29), font: "terminus_8x16") if 29 < body.length
      display.fill_rect(4, y + ITEM_H - 3, 232, 1, ST7789.color(60, 60, 60))
      i += 1
    end
  end

  # The font can't draw anything but printable ASCII (drawing it raises), so
  # one "?" stands in for each other character. Goes by bytes: 0x80..0xBF
  # continue a UTF-8 character that has already got its "?".
  def printable(str)
    result = ""
    i = 0
    while i < str.bytesize
      b = str.getbyte(i)
      if 0x20 <= b && b <= 0x7E
        result << b.chr
      elsif b < 0x80
        result << " "
      elsif 0xC0 <= b
        result << "?"
      end
      i += 1
    end
    result
  end

  def clip(str, n)
    n < str.length ? str[0, n] : str
  end
end
