# HTTP(S) GET over Wi-Fi in the background (a FreeRTOS task): joins Wi-Fi,
# sends the request and leaves Wi-Fi again, while Ruby keeps running.
#
#   WiFiFetch.start([["ssid", "password"]], "example.com", 443, "/path",
#                   headers: { "Authorization" => "Bearer x" },
#                   ca_pem: "-----BEGIN ...")     # nil: plain http
#   WiFiFetch.busy?   # => true until the result is taken
#   WiFiFetch.take    # => nil while it runs, then once [200, "body"],
#                     #    or [0, "error message"]
#
# One at a time. Don't use Network::WiFi while it is busy, and keep out of
# light sleep, which would stop it. Network::WiFi.init must have been called.
class WiFiFetch
  def self.start(networks, host, port, path, headers: {}, ca_pem: nil, wifi_timeout_ms: 10_000, timeout_ms: 30_000)
    list = ""
    networks.each { |n| list << n[0] + "\n" + n[1] + "\n" }
    lines = ""
    headers.each { |name, value| lines << "#{name}: #{value}\r\n" }
    raise "Can't start" unless _start(list, wifi_timeout_ms, host, port, path, lines, ca_pem, timeout_ms)
    true
  end
end
