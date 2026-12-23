extends TriominoOnlineServer

## Starts the online server:
##   godot --headless --path . res://scenes/server.tscn -- --port=28746 --bind=127.0.0.1
##
## --address-header=NAME         behind a hosting service: the header in which the
##                               service gives a player's real address
## --connections-per-address=N   more than normal, for measuring with load_online_server.gd

var _doorman := Thread.new()
var _arrivals: Array[StreamPeerTCP] = []
var _arrivals_lock := Mutex.new()
var _is_closing := false


func _ready() -> void:
	# How often it looks at every connection. Nobody notices a tenth of a second in a
	# turn-based game, and small rented servers get only a sixteenth of a processor.
	Engine.max_fps = 10
	var port := DEFAULT_PORT
	var address := "*"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--port="):
			port = int(argument.trim_prefix("--port="))
		elif argument.begins_with("--bind="):
			address = argument.trim_prefix("--bind=")
		elif argument.begins_with("--address-header="):
			address_header = argument.trim_prefix("--address-header=")
		elif argument.begins_with("--connections-per-address="):
			connections_per_address = int(argument.trim_prefix("--connections-per-address="))
			rooms_per_address = connections_per_address
	var error := listen(port, address)
	if error != OK:
		printerr("Could not listen on port %d: %s" % [port, error_string(error)])
		get_tree().quit(1)
		return
	_doorman.start(_answer_door)
	print("Online server listening on %s:%d" % [address, port])


func _exit_tree() -> void:
	_is_closing = true
	if _doorman.is_started():
		_doorman.wait_to_finish()


## Godot lets only a few new connections wait, and after a restart everybody comes
## back in the same second. So a thread picks them up, and does nothing else.
func _answer_door() -> void:
	while not _is_closing:
		while _listener.is_connection_available():
			var stream := _listener.take_connection()
			_arrivals_lock.lock()
			_arrivals.append(stream)
			_arrivals_lock.unlock()
		OS.delay_msec(10)


func accept_waiting() -> void:
	_arrivals_lock.lock()
	var arrivals := _arrivals.duplicate()
	_arrivals.clear()
	_arrivals_lock.unlock()
	for stream in arrivals:
		_accept(stream, Time.get_ticks_msec() / 1000.0)
