class_name Brain
extends Node
## Runs the network trained in Python (brain/weights.json). When brain/server.py is running on a
## computer in the same Wi-Fi, decisions and phrases come from there instead.

const PORT := 47777
const SIZES := [20, 16, 12, 9]

var layers := {}
var udp := PacketPeerUDP.new()
var server_ip := ""
var search := false
var last_reply := -100.0
var clock := 0.0
var _hello_t := 1.0
var _remote := {}     # npc id -> {out, t}
var _queue: Array = []


func _ready() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://brain/weights.json"))
	for id in data.brains:
		var theta: Array = data.brains[id]
		var k := 0
		var net: Array = []
		for i in 3:
			var a: int = SIZES[i]
			var b: int = SIZES[i + 1]
			var w := PackedFloat32Array(theta.slice(k, k + a * b))
			k += a * b
			var bias := PackedFloat32Array(theta.slice(k, k + b))
			k += b
			net.append([w, bias, a, b])
		layers[id] = net
	udp.bind(0)


func think(id: String, obs: PackedFloat32Array) -> PackedFloat32Array:
	var x := obs
	for layer in layers.get(id, layers["brave"]):
		var w: PackedFloat32Array = layer[0]
		var bias: PackedFloat32Array = layer[1]
		var n: int = layer[2]
		var m: int = layer[3]
		var y := PackedFloat32Array()
		y.resize(m)
		for j in m:
			var s := bias[j]
			for i in n:
				s += x[i] * w[i * m + j]
			y[j] = tanh(s)
		x = y
	return x


func connected() -> bool:
	return server_ip != "" and clock - last_reply < 3.0


func act(npc: Npc, id: String, obs: PackedFloat32Array) -> PackedFloat32Array:
	if connected():
		var key := str(npc.get_instance_id())
		_queue.append([key, id, Array(obs)])
		if _remote.has(key) and clock - _remote[key].t < 0.6:
			return _remote[key].out
	return think(id, obs)


func _process(dt: float) -> void:
	clock += dt
	while udp.get_available_packet_count() > 0:
		var text := udp.get_packet().get_string_from_utf8()
		if text == "MYASO_HERE":
			server_ip = udp.get_packet_ip()
			last_reply = clock
			continue
		var msg = JSON.parse_string(text)
		if msg is Dictionary and msg.has("act"):
			last_reply = clock
			for entry in msg.act:
				_remote[entry[0]] = {"out": PackedFloat32Array(entry[1]), "t": clock}
				if entry[2] != "":
					for n in G.npcs:
						if str(n.get_instance_id()) == entry[0]:
							n.shout(entry[2])
	if connected():
		if not _queue.is_empty():
			udp.set_dest_address(server_ip, PORT)
			udp.put_packet(JSON.stringify({"obs": _queue}).to_utf8_buffer())
			_queue.clear()
	elif search:
		_queue.clear()
		_hello_t -= dt
		if _hello_t <= 0.0:
			_hello_t = 5.0
			udp.set_broadcast_enabled(true)
			udp.set_dest_address(server_ip if server_ip != "" else "255.255.255.255", PORT)
			udp.put_packet("MYASO_DISCOVER".to_utf8_buffer())
