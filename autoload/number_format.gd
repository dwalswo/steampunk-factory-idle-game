extends Node

const SUFFIXES := ["", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp"]


func format(n: float) -> String:
	if n < 1000.0:
		if n == floor(n):
			return str(int(n))
		return "%.1f" % n
	var magnitude := 0
	var value := n
	while abs(value) >= 1000.0 and magnitude < SUFFIXES.size() - 1:
		value /= 1000.0
		magnitude += 1
	return "%.2f%s" % [value, SUFFIXES[magnitude]]
