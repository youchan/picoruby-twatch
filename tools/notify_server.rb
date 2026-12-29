#!/usr/bin/env ruby
# Minimal notification server for NotificationScreen (CRuby, no gems).
#
#   ruby tools/notify_server.rb [port]          # default 8080
#
#   # on this PC: add a notification (from cron, scripts, ...)
#   curl -X POST -d '{"title":"Backup","body":"finished"}' http://localhost:8080/notifications
#
#   # on this PC: see what the watch would get
#   curl 'http://localhost:8080/notifications?since=0'
#
# The watch can't reach "localhost" (that is the watch itself). In its
# home/config.yml, write this PC's address on the LAN (hostname -I):
#
#   notify_url: http://192.168.1.10:8080/notifications
#
# For trying things out on the LAN only: no https, and notify_token is not
# checked.
#
# Notifications are kept in memory (the last 100) with increasing ids.
require "socket"
require "json"

port = (ARGV[0] || 8080).to_i
notifications = []
next_id = 1
server = TCPServer.new("0.0.0.0", port)
puts "listening on #{port}"

def reply(client, status, body)
  client.write("HTTP/1.1 #{status}\r\nContent-Type: application/json\r\n" \
               "Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
end

loop do
  client = server.accept
  begin
    request_line = client.gets.to_s
    method, target = request_line.split(" ")
    headers = {}
    while (line = client.gets) && line != "\r\n"
      key, value = line.split(":", 2)
      headers[key.downcase] = value.to_s.strip
    end
    path, query = target.to_s.split("?", 2)
    params = (query || "").split("&").to_h { |kv| kv.split("=", 2) }

    if path == "/notifications" && method == "GET"
      since = params["since"].to_i
      reply(client, "200 OK", JSON.generate(notifications.select { |n| since < n["id"] }))
    elsif path == "/notifications" && method == "POST"
      body = client.read(headers["content-length"].to_i)
      data = JSON.parse(body)
      notifications << { "id" => next_id, "title" => data["title"].to_s, "body" => data["body"].to_s }
      next_id += 1
      notifications.shift while 100 < notifications.size
      reply(client, "201 Created", JSON.generate(notifications.last))
    else
      reply(client, "404 Not Found", "{}")
    end
  rescue => e
    reply(client, "400 Bad Request", JSON.generate({ "error" => e.message })) rescue nil
  ensure
    client.close
  end
end
