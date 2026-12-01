extends RefCounted

var _last_time := 0
var _last_cpu := 0

func cpu_load() -> String:
	if OS.get_name() != "Linux" and OS.get_name() != "Android":
		return "n/a"
	var stat := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if not stat:
		return "n/a"
	var line := stat.get_line()
	var end := line.rfind(") ")
	if end < 0:
		return "n/a"
	var fields := line.substr(end + 2).split(" ", false)
	if fields.size() < 13:
		return "n/a"
	var cpu := fields[11].to_int() + fields[12].to_int()
	var now := Time.get_ticks_usec()
	var result := "n/a"
	# Linux userspace process accounting exposes ticks at USER_HZ = 100 on supported targets.
	if _last_time > 0 and now > _last_time:
		result = "%.1f%%" % (1_000_000.0 * (cpu - _last_cpu) / (now - _last_time))
	_last_time = now
	_last_cpu = cpu
	return result

func ram_usage() -> String:
	if OS.get_name() == "Linux" or OS.get_name() == "Android":
		var status := FileAccess.open("/proc/self/status", FileAccess.READ)
		if status:
			while not status.eof_reached():
				var line := status.get_line()
				if line.begins_with("VmRSS:"):
					return "%.1f MiB RSS" % (line.substr(6).strip_edges().to_int() / 1024.0)
	var tracked := Performance.get_monitor(Performance.MEMORY_STATIC)
	if tracked > 0:
		return "%.1f MiB engine" % (tracked / 1048576.0)
	return "n/a"
