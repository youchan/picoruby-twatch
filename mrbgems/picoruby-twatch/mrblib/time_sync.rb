require "yaml"
require "network"
require "net/ntp"
require "socket"
require "uri"
require "wifi_fetch"

# Setting the RTC from NTP over Wi-Fi.
#
# The settings are in the device's config file, a plain YAML file
# (default /home/config.yml, i.e. the project's home/config.yml):
#
#   ssid: my-network
#   password: secret
#   country_code: JP        # optional (JP)
#   ntp_server: ntp.nict.jp # optional (pool.ntp.org)
#   utc_offset: 9           # hours, optional (9 = JST)
#
# The RTC keeps local time, so utc_offset is added to the NTP time.
class TWatch
  # Settings for the watch (Wi-Fi, NTP, ...). Add new settings here too.
  CONFIG_PATH = "/home/config.yml"

  # The settings in CONFIG_PATH as a Hash ({} without the file). Read once.
  def config
    return @config if @config
    @config = {}
    if File.file?(CONFIG_PATH)
      loaded = File.open(CONFIG_PATH, "r") { |f| YAML.load(f.read.to_s) }
      @config = loaded if loaded.is_a?(Hash)
    end
    @config
  end

  # Wi-Fi networks to try, in priority order: [[ssid, password], ...]
  #
  #   wifi:                 # tried from the top
  #     - ssid: home
  #       password: secret
  #     - ssid: my-phone    # tethering when out
  #       password: secret2
  #
  # The older flat form (ssid: / password: at the top level) is one network.
  def wifi_networks
    networks = []
    list = config["wifi"]
    if list.is_a?(Array)
      list.each do |n|
        networks << [n["ssid"].to_s, n["password"].to_s] if n.is_a?(Hash) && n["ssid"]
      end
    end
    networks << [config["ssid"].to_s, config["password"].to_s] if config["ssid"]
    networks
  end

  def wifi_configured?
    !wifi_networks.empty?
  end

  # SSID of the network wifi_connect joined last
  attr_reader :wifi_ssid

  # Joins the first available network of wifi_networks. Raises when none
  # can be joined. Call wifi_disconnect when done: Wi-Fi draws a lot.
  #
  # ESP32::WiFi has no scan, so the networks are tried one by one. A network
  # that is not around fails quickly (the driver gives up once it finds no
  # access point), so this costs a few seconds per missing network.
  def wifi_connect
    networks = wifi_networks
    raise "No Wi-Fi in #{CONFIG_PATH}" if networks.empty?
    raise "Wi-Fi is busy" if WiFiFetch.busy?
    wifi = Network::WiFi
    wifi_init
    timeout = wifi_timeout_seconds
    # A join often fails right after the driver has started, though the
    # network is there: go through the list twice
    networks += networks
    tried = []
    i = 0
    while i < networks.size
      ssid = networks[i][0]
      password = networks[i][1]
      i += 1
      tried << ssid
      auth = password.empty? ? Network::WiFi::Auth::OPEN : Network::WiFi::Auth::WPA2_MIXED_PSK
      connected = false
      begin
        connected = wifi.connect_timeout(ssid, password.empty? ? nil : password, auth, timeout)
      rescue Network::ConnectTimeout
        connected = false
      end
      unless connected
        wifi.disconnect # stop the driver before the next try
        next
      end
      @wifi_connected = true
      @wifi_ssid = ssid
      wait = 0
      until wifi.link_connected?
        if 50 <= wait
          wifi_disconnect
          raise "No IP address on #{ssid}"
        end
        sleep_ms 100
        wait += 1
      end
      return ssid
    end
    raise "Can't join " + tried.uniq.join("/")
  end

  def wifi_init
    wifi = Network::WiFi
    unless wifi.initialized?
      raise "Wi-Fi init failed" unless wifi.init((config["country_code"] || "JP").to_s)
    end
    wifi.enable_sta_mode
  end

  def wifi_timeout_seconds
    (config["wifi_timeout_seconds"] || 10).to_i
  end

  # GETs url over Wi-Fi in the background, see WiFiFetch for the result.
  # ca_file: PEM file with the root certificates to trust, for https.
  def fetch_start(url, headers: {}, ca_file: nil)
    networks = wifi_networks
    raise "No Wi-Fi in #{CONFIG_PATH}" if networks.empty?
    uri = URI.parse(url)
    ca_pem = nil
    if uri.scheme == "https"
      raise "No CA file" unless ca_file && File.file?(ca_file)
      ca_pem = File.open(ca_file, "r") { |f| f.read.to_s }
    end
    wifi_init
    WiFiFetch.start(networks, uri.host, uri.port, uri.request_uri,
                    headers: headers, ca_pem: ca_pem, wifi_timeout_ms: wifi_timeout_seconds * 1000)
  end

  def wifi_disconnect
    Network::WiFi.disconnect if @wifi_connected
    @wifi_connected = false
  end

  # Returns a short message for the screen. Raises on failure.
  def sync_time
    host = (config["ntp_server"] || "pool.ntp.org").to_s
    utc_offset = (config["utc_offset"] || 9).to_i
    wifi_connect
    begin
      unixtime = nil
      tries = 0
      while unixtime.nil?
        begin
          unixtime = Net::NTP.get(host, 123, 10)
        rescue => e
          tries += 1
          raise "NTP: #{e.message}" if 3 <= tries
          sleep_ms 500
        end
      end
      raise "NTP failed" unless unixtime.is_a?(Integer)

      local = unixtime + utc_offset * 3600
      days = local / 86400
      secs = local % 86400
      ymd = TWatch.civil_from_days(days)
      @rtc.set(ymd[0], ymd[1], ymd[2], secs / 3600, (secs / 60) % 60, secs % 60)
      sprintf("Synced %02d:%02d", secs / 3600, (secs / 60) % 60)
    ensure
      wifi_disconnect
    end
  end

  # Days since 1970-01-01 -> [year, month, day] (Howard Hinnant's algorithm)
  def self.civil_from_days(days)
    z = days + 719468
    era = z / 146097
    doe = z - era * 146097
    yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    y = yoe + era * 400
    doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    mp = (5 * doy + 2) / 153
    d = doy - (153 * mp + 2) / 5 + 1
    m = mp < 10 ? mp + 3 : mp - 9
    y += 1 if m <= 2
    [y, m, d]
  end
end
