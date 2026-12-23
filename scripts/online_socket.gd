class_name TriominoOnlineSocket
extends RefCounted

## The server's end of one WebSocket connection (RFC 6455). Only what the game
## needs: small text messages in, binary messages out, pings and closing.
##
## Godot 4.7 has its own, but as a server it aborts the whole program when a
## request's first line is missing a word, so anybody could stop every match.

const MAX_REQUEST_BYTES := 4096
const MAX_MESSAGE_BYTES := 1024
# Somebody who reads this slowly is better off reconnecting.
const MAX_WAITING_BYTES := 1 << 18
const PING_SECONDS := 8.0
const SILENCE_SECONDS := 20.0
# Time for the other side to read why it was closed.
const CLOSING_SECONDS := 1.0
const PROTOCOL_KEY := "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

enum Op { TEXT = 1, BINARY = 2, CLOSE = 8, PING = 9, PONG = 10 }

var is_open := false
var is_closed := false
## Received and not handled yet.
var messages: Array[PackedByteArray] = []
## Who is calling. Behind a hosting service every connection comes from the
## service itself, which gives the real address in the header named here. Only
## name one that the service sets: anybody could send any other.
var address := ""
var address_header := ""

var _stream: StreamPeerTCP
var _incoming := PackedByteArray()
var _outgoing := PackedByteArray()
var _now := 0.0
var _heard_at := 0.0
var _pinged_at := 0.0
var _closes_at := INF


func _init(stream: StreamPeerTCP, now: float) -> void:
	_stream = stream
	_stream.set_no_delay(true)
	address = _stream.get_connected_host()
	_now = now
	_heard_at = now
	_pinged_at = now


func poll(now: float) -> void:
	_now = now
	if is_closed:
		return
	_stream.poll()
	if _stream.get_status() != StreamPeerTCP.STATUS_CONNECTED or now > _closes_at:
		drop()
		return
	_read()
	if is_open and _closes_at == INF:
		if now - _heard_at > SILENCE_SECONDS:
			drop()
			return
		if now - _pinged_at > PING_SECONDS:
			_pinged_at = now
			_queue_frame(Op.PING, PackedByteArray())
	_write()


func send(data: PackedByteArray) -> void:
	if is_open and _closes_at == INF:
		_queue_frame(Op.BINARY, data)
		_write()


func close(code: int = 1000) -> void:
	if is_closed or _closes_at < INF:
		return
	if is_open:
		_queue_frame(Op.CLOSE, PackedByteArray([code >> 8, code & 0xff]))
	_closes_at = _now + CLOSING_SECONDS
	_write()


## Ends the connection at once.
func drop() -> void:
	is_closed = true
	is_open = false
	_stream.disconnect_from_host()


func _read() -> void:
	var available := mini(_stream.get_available_bytes(), MAX_REQUEST_BYTES)
	if available <= 0:
		return
	var received: Array = _stream.get_partial_data(available)
	if received[0] != OK:
		drop()
		return
	if _closes_at < INF:
		return
	_heard_at = _now
	_incoming.append_array(received[1])
	if not is_open:
		_read_request()
	while is_open and _closes_at == INF and _read_frame():
		pass


# --- Opening ------------------------------------------------------------------


func _read_request() -> void:
	var end := _end_of_request()
	if end < 0:
		if _incoming.size() > MAX_REQUEST_BYTES:
			_answer_request("431 Request Header Fields Too Large")
		return
	var request := _incoming.slice(0, end)
	_incoming = _incoming.slice(end + 4)
	for byte in request:
		if byte >= 127 or (byte < 32 and byte != 13 and byte != 10 and byte != 9):
			_answer_request("400 Bad Request")
			return
	var lines := request.get_string_from_ascii().split("\r\n")
	var first := lines[0].split(" ")
	if first.size() != 3 or first[0] != "GET" or first[2] != "HTTP/1.1":
		_answer_request("400 Bad Request")
		return
	if first[1] == "/health":
		# For hosting services that check whether the server is alive.
		_answer_request("200 OK")
		return
	var headers: Dictionary = {}
	for index in range(1, lines.size()):
		var colon := lines[index].find(":")
		if colon > 0:
			headers[lines[index].left(colon).to_lower()] = lines[index].substr(colon + 1).strip_edges()
	if not address_header.is_empty():
		address = headers.get(address_header, address)
	var key: String = headers.get("sec-websocket-key", "")
	if (
		headers.get("upgrade", "").to_lower() != "websocket"
		or not headers.get("connection", "").to_lower().contains("upgrade")
		or headers.get("sec-websocket-version", "") != "13"
		or key.length() != 24
	):
		_answer_request("400 Bad Request")
		return
	_outgoing.append_array((
		"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
		+ "Sec-WebSocket-Accept: %s\r\n\r\n" % Marshalls.raw_to_base64((key + PROTOCOL_KEY).sha1_buffer())
	).to_ascii_buffer())
	is_open = true


func _end_of_request() -> int:
	var at := _incoming.find(13)
	while at >= 0 and at + 3 < _incoming.size():
		if _incoming[at + 1] == 10 and _incoming[at + 2] == 13 and _incoming[at + 3] == 10:
			return at
		at = _incoming.find(13, at + 1)
	return -1


func _answer_request(status: String) -> void:
	_outgoing.append_array(
		("HTTP/1.1 %s\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" % status).to_ascii_buffer()
	)
	close()


# --- Messages -----------------------------------------------------------------


## Handles one complete frame. Returns false when there is none.
func _read_frame() -> bool:
	if _incoming.size() < 2:
		return false
	var op := _incoming[0] & 0x0f
	var length := _incoming[1] & 0x7f
	var is_whole := (_incoming[0] & 0xf0) == 0x80
	var is_masked := (_incoming[1] & 0x80) != 0
	if not is_whole or not is_masked:
		close(1002)
		return false
	var start := 2
	if length == 126:
		if _incoming.size() < 4:
			return false
		length = (_incoming[2] << 8) | _incoming[3]
		start = 4
	if length > MAX_MESSAGE_BYTES or (_incoming[1] & 0x7f) == 127:
		close(1009)
		return false
	if op >= Op.CLOSE and length > 125:
		close(1002)
		return false
	if _incoming.size() < start + 4 + length:
		return false
	var data := _incoming.slice(start + 4, start + 4 + length)
	for index in length:
		data[index] ^= _incoming[start + index % 4]
	_incoming = _incoming.slice(start + 4 + length)
	match op:
		Op.TEXT:
			messages.append(data)
		Op.PING:
			_queue_frame(Op.PONG, data)
		Op.PONG:
			pass
		Op.CLOSE:
			close()
		_:
			close(1003)
	return true


func _queue_frame(op: Op, data: PackedByteArray) -> void:
	var header := PackedByteArray([0x80 | op])
	if data.size() < 126:
		header.append(data.size())
	elif data.size() < 65536:
		header.append_array([126, data.size() >> 8, data.size() & 0xff])
	else:
		header.append(127)
		for shift in range(56, -1, -8):
			header.append((data.size() >> shift) & 0xff)
	_outgoing.append_array(header)
	_outgoing.append_array(data)


## Sends what fits now and keeps the rest, so nobody has to wait for a slow phone.
func _write() -> void:
	if _outgoing.is_empty() or is_closed:
		return
	var sent: Array = _stream.put_partial_data(_outgoing)
	if sent[0] != OK:
		drop()
		return
	_outgoing = _outgoing.slice(sent[1])
	if _outgoing.size() > MAX_WAITING_BYTES:
		drop()
