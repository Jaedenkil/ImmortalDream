# gdlint: disable=max-public-methods
extends "res://core/deduce/deduce_engine.gd"

const SIM = preload("res://core/deduce/deduce_simlab.gd")

var _sim = null

func engine_id() -> String:
	return "simlab"

func _deduce_impl(request: Dictionary) -> Dictionary:
	if _sim == null:
		_sim = SIM.new()
	if _sim == null or not _sim.has_method("run"):
		return _fail("internal")

	var participants = request.get("participants", request.get("sel", []))
	if typeof(participants) != TYPE_ARRAY:
		return _fail("internal")
	var method := str(request.get("method", ""))
	var environment := str(request.get("environment", request.get("env", "")))
	var position := int(request.get("position", request.get("pos", 0)))
	var phase := int(request.get("phase", 0))

	var options = request.get("options", {})
	if typeof(options) != TYPE_DICTIONARY:
		options = {}
	var random_stream = options.get("random_stream", request.get("random_stream", []))
	if typeof(random_stream) != TYPE_ARRAY:
		random_stream = []

	var opts := {
		"pos": position,
		"phase": phase,
		"random_stream": random_stream,
	}
	var raw = _sim.run(participants, method, environment, opts)
	if typeof(raw) != TYPE_DICTIONARY:
		return _fail("internal")
	var run: Dictionary = raw
	if run.is_empty():
		return _fail("internal")

	var result := _make_result_template()
	result["ok"] = true
	result["error"] = ""
	result["engine"] = engine_id()
	result["outcome"] = str(run.get("outcome", ""))
	result["score"] = float(run.get("score", 0.0))
	result["signature"] = str(run.get("signature", ""))
	result["slots"] = run.get("slots", _make_zero_slots())
	result["layers"] = _build_layers(run)
	result["steps"] = run.get("steps", [])
	result["affixes"] = run.get("affixes", [])
	result["suxing"] = run.get("suxing", [])
	result["p_exact"] = float(run.get("pExact", 0.0))
	return result

func _build_layers(run: Dictionary) -> Dictionary:
	return {
		"tier": int(run.get("tier", 0)),
		"tierName": str(run.get("tierName", "")),
		"name": str(run.get("name", "")),
		"yuan": float(run.get("yuan", 0.0)),
		"conflict": float(run.get("conflict", 0.0)),
		"entropy": float(run.get("entropy", 0.0)),
		"purity": float(run.get("purity", 0.0)),
		"wuxing": run.get("wuxing", []),
		"qizhi": run.get("qizhi", []),
		"cai": run.get("cai", []),
		"liuqi": run.get("liuqi", []),
		"qiqing": run.get("qiqing", []),
		"dom": str(run.get("dom", "")),
		"domQizhi": str(run.get("domQizhi", "")),
		"state": str(run.get("state", "")),
		"four": run.get("four", {}),
		"baguaMain": str(run.get("baguaMain", "")),
		"gan": str(run.get("gan", "")),
		"gong": str(run.get("gong", "")),
		"sheng": float(run.get("sheng", 0.0)),
		"deviation": run.get("deviation", null),
		"parts": run.get("parts", {}),
	}
