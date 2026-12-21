# Start the watch face (home/watch_face.rb) in a background task.
#
# R2P2 loads /home/app.rb before starting the shell, so an endless loop here
# would keep the shell (and irb / file upload) from ever starting.
# FemtoRuby (mruby/c) has no Task.new { }, but Task.create takes compiled
# bytecode, and PicoRIDE compiles home/*.rb to .mrb at build time.
if File.exist?("/home/watch_face.mrb")
  file = File.open("/home/watch_face.mrb", "r")
  bytecode = file.read
  file.close
  $watch_face_task = Task.create(bytecode)
  $watch_face_task.name = "watch_face"
  $watch_face_task.run
else
  # No compiled bytecode (e.g. uploaded as .rb): run it in the foreground.
  load "/home/watch_face.rb"
end
