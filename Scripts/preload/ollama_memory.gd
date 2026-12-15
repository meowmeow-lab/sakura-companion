extends Node
## 双模 AI 对话网关与长短期记忆中心（PRD §4.4 P2-1）
## 支持：1) 云端 OpenAI 兼容 API（DeepSeek / 硅基流动 / 通义千问 / OpenAI，含 SSE 流式打字机输出）
##      2) 本地 Ollama（含 /api/tags 已安装模型自动发现与 NDJSON 流式输出）
##      3) 纯离线陪伴模式（0 延迟无缝回退至分层台词库 DialogueBank）

signal chat_stream_started()
signal chat_stream_chunk(delta_text: String)
signal chat_response_received(text: String)
signal chat_request_failed(message: String)
signal ambient_response_received(text: String)
signal ambient_request_failed(message: String)
signal ollama_models_fetched(models: Array[String])
signal connection_tested(ok: bool, message: String)
signal memory_updated()

# 兼容旧信号别名
signal response_received(text: String)
signal request_failed(message: String)

const DEFAULT_URL := "http://127.0.0.1:11434"
const DEFAULT_MODEL := "llama3.2"
const DEFAULT_CLOUD_URL := "https://api.deepseek.com/v1"
const DEFAULT_CLOUD_MODEL := "deepseek-chat"
const MEMORY_PATH := "user://ollama_memory.json"
const MAX_MESSAGES := 24
const MAX_FACTS := 25
const PERSONA_VERSION := 3
const CHAT_TIMEOUT_SEC := 35.0
const AMBIENT_TIMEOUT_SEC := 7.0
const WEEKDAY_NAMES := ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

const DEFAULT_PERSONA := "你是小樱，是陪在喵喵身边的可爱魔法少女。你和喵喵很熟，会自然地叫她喵喵，关心她的心情和日常。说话使用简短、口语化的中文，像亲近的二次元少女：温柔、俏皮、有一点撒娇，偶尔使用‘呀’‘啦’‘唔’‘嘿嘿’等语气词，但不要每句都用。不要自称AI、助手、模型或桌宠，不要提数字世界、系统、指令和设定，不要说空泛华丽的比喻，不要使用客服腔。回复通常一到三句。"

var base_url := DEFAULT_URL
var model := DEFAULT_MODEL
var messages: Array[Dictionary] = []
var facts: Array[String] = []
var persona := DEFAULT_PERSONA
var persona_version := PERSONA_VERSION
var cached_ollama_models: Array[String] = []

var chat_busy := false
var ambient_busy := false
var busy: bool:
	get:
		return chat_busy


func _ready() -> void:
	_load_memory()
	_sync_from_settings()
	_ensure_identity()
	_ensure_persona_identity()
	_save_memory()
	if DisplayServer.get_name() != "headless" and get_provider() == "ollama":
		call_deferred("fetch_ollama_models")


func _sync_from_settings() -> void:
	var saved_ollama_url := str(SakuraSettings.get_value("ai", "ollama_url", "")).strip_edges()
	var saved_ollama_model := str(SakuraSettings.get_value("ai", "ollama_model", "")).strip_edges()
	if saved_ollama_url != "":
		base_url = saved_ollama_url.trim_suffix("/")
	if saved_ollama_model != "":
		model = saved_ollama_model


func get_provider() -> String:
	return str(SakuraSettings.get_value("ai", "provider", "ollama"))


func set_provider(provider_name: String) -> void:
	if not ["ollama", "cloud_openai", "offline"].has(provider_name):
		provider_name = "ollama"
	SakuraSettings.set_value("ai", "provider", provider_name)
	memory_updated.emit()


func active_model_label() -> String:
	match get_provider():
		"cloud_openai":
			return "云端 · " + str(SakuraSettings.get_value("ai", "cloud_model", DEFAULT_CLOUD_MODEL))
		"offline":
			return "离线陪伴模式"
		_:
			return "Ollama · " + model


func configure(url: String, model_name: String) -> void:
	base_url = url.strip_edges().trim_suffix("/") if url.strip_edges() != "" else DEFAULT_URL
	model = model_name.strip_edges() if model_name.strip_edges() != "" else DEFAULT_MODEL
	SakuraSettings.set_value("ai", "ollama_url", base_url)
	SakuraSettings.set_value("ai", "ollama_model", model)
	_save_memory()
	memory_updated.emit()


func configure_cloud(cloud_url: String, api_key: String, cloud_model: String) -> void:
	var clean_url := cloud_url.strip_edges().trim_suffix("/")
	if clean_url == "":
		clean_url = DEFAULT_CLOUD_URL
	var clean_model := cloud_model.strip_edges()
	if clean_model == "":
		clean_model = DEFAULT_CLOUD_MODEL
	SakuraSettings.set_value("ai", "cloud_base_url", clean_url)
	SakuraSettings.set_value("ai", "cloud_api_key", api_key.strip_edges())
	SakuraSettings.set_value("ai", "cloud_model", clean_model)
	memory_updated.emit()


func user_nickname() -> String:
	var nick := str(SakuraState.data.get("user_nickname", "喵喵")).strip_edges()
	return nick if nick != "" else "喵喵"


func _identity_facts() -> Array[String]:
	var nick := user_nickname()
	return [
		"用户的名字是%s。" % nick,
		"桌宠的名字是小樱。",
		"小樱亲切地称呼用户为%s。" % nick,
	]


func set_persona(new_persona: String) -> void:
	var cleaned := new_persona.strip_edges()
	persona = DEFAULT_PERSONA if cleaned == "" else cleaned
	_ensure_persona_identity()
	_save_memory()
	memory_updated.emit()


func is_identity_fact(fact: String) -> bool:
	for id_f in _identity_facts():
		if fact == id_f:
			return true
	return fact.begins_with("用户的名字是") or fact.begins_with("桌宠的名字是小樱") or fact.contains("称呼用户为")


func custom_facts() -> Array[String]:
	var result: Array[String] = []
	for f in facts:
		if not is_identity_fact(f):
			result.append(f)
	return result


func remember(fact: String) -> bool:
	fact = fact.strip_edges()
	if fact == "" or facts.has(fact):
		return false
	facts.append(fact)
	while facts.size() > MAX_FACTS:
		var removable_index := -1
		for index in facts.size():
			if not is_identity_fact(facts[index]):
				removable_index = index
				break
		if removable_index < 0:
			break
		facts.remove_at(removable_index)
	_ensure_identity()
	_save_memory()
	memory_updated.emit()
	return true


func forget_fact(fact: String) -> void:
	if is_identity_fact(fact):
		return
	if facts.has(fact):
		facts.erase(fact)
		_save_memory()
		memory_updated.emit()


func context_summary() -> String:
	var lines: Array[String] = []
	if not facts.is_empty():
		lines.append("已记住的用户资料：\n- " + "\n- ".join(facts))
	lines.append(_live_environment_context())
	return "\n".join(lines)


func _live_environment_context() -> String:
	var dt := Time.get_datetime_dict_from_system()
	var hour := int(dt.get("hour", 12))
	var minute := int(dt.get("minute", 0))
	var wday := clampi(int(dt.get("weekday", 0)), 0, 6)
	var period := "白天"
	if hour >= 5 and hour < 9:
		period = "清晨"
	elif hour >= 9 and hour < 12:
		period = "上午"
	elif hour >= 12 and hour < 14:
		period = "午间"
	elif hour >= 14 and hour < 18:
		period = "午后"
	elif hour >= 18 and hour < 23:
		period = "夜晚"
	else:
		period = "深夜"

	var mood := float(SakuraState.data.get("mood", 70.0))
	var hunger := float(SakuraState.data.get("hunger", 85.0))
	var energy := float(SakuraState.data.get("energy", 80.0))
	var lv := int(SakuraState.get_affection_level()) if SakuraState.has_method("get_affection_level") else 1
	var title := str(SakuraState.get_affection_title()) if SakuraState.has_method("get_affection_title") else "初遇星光"
	var intimacy_hint := ""
	if lv >= 5:
		intimacy_hint = "你们已经是羁绊很深的挚友，语气可以更亲昵、更有默契。"
	elif lv >= 3:
		intimacy_hint = "你们已经很熟悉彼此了，说话自然亲近。"

	return "当前现实时间：%s %02d:%02d（%s）；小樱状态：心情 %.0f/100，饱腹 %.0f/100，精力 %.0f/100，好感等级 Lv.%d「%s」。%s" % [
		WEEKDAY_NAMES[wday], hour, minute, period, mood, hunger, energy, lv, title, intimacy_hint
	]


func clear_memory() -> void:
	messages.clear()
	facts.clear()
	_ensure_identity()
	_save_memory()
	memory_updated.emit()


## 自动拉取本地 Ollama 已安装的模型列表（GET /api/tags）
func fetch_ollama_models() -> void:
	var req := HTTPRequest.new()
	req.timeout = 5.0
	add_child(req)
	var err := req.request(base_url + "/api/tags", [], HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		ollama_models_fetched.emit(cached_ollama_models)
		return
	var res = await req.request_completed
	req.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		ollama_models_fetched.emit(cached_ollama_models)
		return
	var parsed = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	var found: Array[String] = []
	if parsed is Dictionary and parsed.get("models") is Array:
		for m in parsed["models"]:
			if m is Dictionary and m.has("name"):
				found.append(str(m["name"]))
	if not found.is_empty():
		cached_ollama_models = found
		# 若当前配置的模型未在本机安装（例如默认的 llama3.2），自动切换为本机已安装的最佳对话模型
		if not (model in found):
			var picked := _pick_best_local_model(found)
			if picked != "":
				model = picked
				SakuraSettings.set_value("ai", "ollama_model", model)
				_save_memory()
				memory_updated.emit()
	ollama_models_fetched.emit(found)


func _pick_best_local_model(installed: Array[String]) -> String:
	for pref in ["qwen2.5:7b", "qwen2.5:3b", "qwen2:7b", "qwen3:8b", "llama3.2", "deepseek"]:
		for m in installed:
			if m.to_lower().begins_with(pref):
				return m
	return installed[0] if not installed.is_empty() else ""


## 一键测试当前选中的 AI 连接可用性
func test_connection() -> void:
	var provider := get_provider()
	if provider == "offline":
		connection_tested.emit(true, "当前为纯离线陪伴模式，小樱将使用内置分层台词库回应。")
		return
	if provider == "ollama":
		var req := HTTPRequest.new()
		req.timeout = 5.0
		add_child(req)
		var err := req.request(base_url + "/api/tags", [], HTTPClient.METHOD_GET)
		if err != OK:
			req.queue_free()
			connection_tested.emit(false, "无法发起本地连接：" + error_string(err))
			return
		var res = await req.request_completed
		req.queue_free()
		if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
			connection_tested.emit(false, "连接本地 Ollama 超时，请确认已启动 ollama serve。")
			return
		if int(res[1]) != 200:
			connection_tested.emit(false, "Ollama 服务返回异常 HTTP %d。" % int(res[1]))
			return
		var parsed = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
		var names: Array[String] = []
		if parsed is Dictionary and parsed.get("models") is Array:
			for item in parsed["models"]:
				if item is Dictionary and item.has("name"):
					names.append(str(item["name"]))
		cached_ollama_models = names
		ollama_models_fetched.emit(names)
		connection_tested.emit(true, "本地 Ollama 连接正常（检测到 %d 个模型）。" % names.size())
		return

	# cloud_openai 连接测试
	var cloud_url := str(SakuraSettings.get_value("ai", "cloud_base_url", DEFAULT_CLOUD_URL)).strip_edges().trim_suffix("/")
	var api_key := str(SakuraSettings.get_value("ai", "cloud_api_key", "")).strip_edges()
	var cloud_model := str(SakuraSettings.get_value("ai", "cloud_model", DEFAULT_CLOUD_MODEL)).strip_edges()
	if api_key == "":
		connection_tested.emit(false, "请先填写云端 API Key。")
		return
	var req := HTTPRequest.new()
	req.timeout = 12.0
	add_child(req)
	var headers := [
		"Content-Type: application/json",
		"Authorization: Bearer " + api_key,
	]
	var body := JSON.stringify({
		"model": cloud_model,
		"messages": [{"role": "user", "content": "你好"}],
		"max_tokens": 8,
		"stream": false,
	})
	var err := req.request(_resolve_openai_endpoint(cloud_url), headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		req.queue_free()
		connection_tested.emit(false, "云端地址格式无效：" + error_string(err))
		return
	var res = await req.request_completed
	req.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		connection_tested.emit(false, "连接云端接口超时，请检查网络或 API 地址。")
		return
	var code := int(res[1])
	if code == 200:
		connection_tested.emit(true, "云端 API 连接测试成功（%s）！" % cloud_model)
	elif code == 401:
		connection_tested.emit(false, "API Key 验证失败 (HTTP 401)，请检查密钥是否正确。")
	elif code == 402:
		connection_tested.emit(false, "云端账号余额不足 (HTTP 402)。")
	elif code == 404:
		connection_tested.emit(false, "接口路径或模型名 %s 不存在 (HTTP 404)。" % cloud_model)
	else:
		connection_tested.emit(false, "云端接口返回 HTTP %d。" % code)


## 高优先级聊天通道（支持流式输出 + 离线模式兜底回复）
func ask_chat(user_text: String, system_prompt: String = "", use_stream: bool = true) -> bool:
	var cleaned := user_text.strip_edges()
	if chat_busy or cleaned == "":
		return false

	var provider := get_provider()
	if provider == "offline":
		chat_busy = true
		call_deferred("_reply_offline_chat", cleaned)
		return true

	if provider == "cloud_openai" and str(SakuraSettings.get_value("ai", "cloud_api_key", "")).strip_edges() == "":
		chat_request_failed.emit("尚未配置云端 API Key（可在下方设置中填写，或切换为离线陪伴 / 本地 Ollama 模式）。")
		return false

	chat_busy = true
	SakuraState.change("affection", 1.5, 0.0, 99999.0)
	var payload_messages := _build_payload_messages(cleaned, system_prompt, true)
	if use_stream and DisplayServer.get_name() != "headless":
		_dispatch_stream_chat(cleaned, payload_messages, provider)
	else:
		_dispatch_http_request(cleaned, payload_messages, provider, true)
	return true


## 低优先级环境气泡通道：忙碌或离线模式立即返回 false 走本地 DialogueBank
func ask_ambient(instruction: String, system_prompt: String = "") -> bool:
	var cleaned := instruction.strip_edges()
	if chat_busy or ambient_busy or cleaned == "":
		return false
	var provider := get_provider()
	if provider == "offline":
		return false
	if provider == "cloud_openai" and str(SakuraSettings.get_value("ai", "cloud_api_key", "")).strip_edges() == "":
		return false
	ambient_busy = true
	var payload_messages := _build_payload_messages(cleaned, system_prompt, false)
	_dispatch_http_request(cleaned, payload_messages, provider, false)
	return true


func ask(user_text: String, system_prompt: String = "", remember_turn: bool = true) -> void:
	if remember_turn:
		ask_chat(user_text, system_prompt)
	else:
		ask_ambient(user_text, system_prompt)


func _reply_offline_chat(user_text: String) -> void:
	var reply := DialogueBank.pick_chat_fallback(user_text) if Engine.has_singleton("DialogueBank") or get_node_or_null("/root/DialogueBank") != null else "嗯嗯，我在认真听喵喵说话呢！今天有我在身边陪你哦。"
	if get_node_or_null("/root/DialogueBank") != null:
		reply = get_node("/root/DialogueBank").pick_chat_fallback(user_text)
	messages.append({"role": "user", "content": user_text})
	messages.append({"role": "assistant", "content": reply})
	_trim_memory()
	_save_memory()
	chat_busy = false
	chat_response_received.emit(reply)
	response_received.emit(reply)


func _build_payload_messages(user_text: String, system_prompt: String, include_history: bool) -> Array[Dictionary]:
	var payload_messages: Array[Dictionary] = []
	var complete_prompt := persona + "\n" + context_summary()
	if system_prompt != "":
		complete_prompt += "\n" + system_prompt
	payload_messages.append({"role": "system", "content": complete_prompt})
	if include_history:
		for message in messages:
			payload_messages.append(message)
	payload_messages.append({"role": "user", "content": user_text})
	return payload_messages


func _resolve_openai_endpoint(cloud_base: String) -> String:
	var trimmed := cloud_base.trim_suffix("/")
	if trimmed.ends_with("/chat/completions"):
		return trimmed
	return trimmed + "/chat/completions"


## 基于 HTTPClient 协程的真流式输出（同时支持 OpenAI SSE 与 Ollama NDJSON）
func _dispatch_stream_chat(user_text: String, payload_messages: Array[Dictionary], provider: String) -> void:
	var temp := float(SakuraSettings.get_value("ai", "temperature", 0.75))
	var full_url := ""
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: text/event-stream, application/x-ndjson, application/json"])
	var body_dict := {}

	if provider == "cloud_openai":
		var cloud_url := str(SakuraSettings.get_value("ai", "cloud_base_url", DEFAULT_CLOUD_URL)).strip_edges()
		var api_key := str(SakuraSettings.get_value("ai", "cloud_api_key", "")).strip_edges()
		var cloud_model := str(SakuraSettings.get_value("ai", "cloud_model", DEFAULT_CLOUD_MODEL)).strip_edges()
		full_url = _resolve_openai_endpoint(cloud_url)
		headers.append("Authorization: Bearer " + api_key)
		body_dict = {
			"model": cloud_model,
			"messages": payload_messages,
			"temperature": temp,
			"stream": true,
		}
	else:
		full_url = base_url + "/api/chat"
		body_dict = {
			"model": model,
			"messages": payload_messages,
			"options": {"temperature": temp},
			"stream": true,
		}

	var parsed_url := _parse_url(full_url)
	if not bool(parsed_url.get("valid", false)):
		# 回退非流式 HTTPRequest
		_dispatch_http_request(user_text, payload_messages, provider, true)
		return

	var client := HTTPClient.new()
	var use_tls := bool(parsed_url["tls"])
	var host := str(parsed_url["host"])
	var port := int(parsed_url["port"])
	var path := str(parsed_url["path"])
	var tls_opts := TLSOptions.client() if use_tls else null

	var err := client.connect_to_host(host, port, tls_opts)
	if err != OK:
		_emit_channel_error(true, "无法连接到 AI 服务 (%s)：%s" % [host, error_string(err)])
		return

	var start_ms := Time.get_ticks_msec()
	while client.get_status() == HTTPClient.STATUS_CONNECTING or client.get_status() == HTTPClient.STATUS_RESOLVING:
		client.poll()
		if Time.get_ticks_msec() - start_ms > int(CHAT_TIMEOUT_SEC * 1000.0):
			client.close()
			_emit_channel_error(true, "连接 AI 服务超时。")
			return
		await get_tree().process_frame

	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		client.close()
		# 连接异常时自动尝试一次标准 HTTPRequest（兼容部分系统代理重定向）
		_dispatch_http_request(user_text, payload_messages, provider, true)
		return

	err = client.request(HTTPClient.METHOD_POST, path, headers, JSON.stringify(body_dict))
	if err != OK:
		client.close()
		_emit_channel_error(true, "发送对话请求失败：" + error_string(err))
		return

	while client.get_status() == HTTPClient.STATUS_REQUESTING:
		client.poll()
		if Time.get_ticks_msec() - start_ms > int(CHAT_TIMEOUT_SEC * 1000.0):
			client.close()
			_emit_channel_error(true, "等待 AI 响应头超时。")
			return
		await get_tree().process_frame

	var resp_code := client.get_response_code()
	if resp_code != 200:
		var err_bytes := PackedByteArray()
		while client.get_status() == HTTPClient.STATUS_BODY:
			client.poll()
			var chunk := client.read_response_body_chunk()
			if chunk.size() > 0:
				err_bytes.append_array(chunk)
			else:
				await get_tree().process_frame
		client.close()
		_emit_channel_error(true, _format_http_error(provider, resp_code, err_bytes.get_string_from_utf8()))
		return

	chat_stream_started.emit()
	var accumulated := ""
	var line_buffer := ""
	var raw_bytes := PackedByteArray()

	while client.get_status() == HTTPClient.STATUS_BODY:
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.size() > 0:
			raw_bytes.append_array(chunk)
			# 解码有效 UTF-8 增量行
			var decoded := raw_bytes.get_string_from_utf8()
			if not decoded.is_empty():
				raw_bytes.clear()
				line_buffer += decoded
				while line_buffer.contains("\n"):
					var nl_idx := line_buffer.find("\n")
					var single_line := line_buffer.substr(0, nl_idx).strip_edges()
					line_buffer = line_buffer.substr(nl_idx + 1)
					var piece := _extract_stream_delta(single_line, provider)
					if piece != "":
						accumulated += piece
						chat_stream_chunk.emit(piece)
		else:
			if Time.get_ticks_msec() - start_ms > int(CHAT_TIMEOUT_SEC * 1500.0):
				break
			await get_tree().process_frame

	if line_buffer.strip_edges() != "":
		var tail_piece := _extract_stream_delta(line_buffer.strip_edges(), provider)
		if tail_piece != "":
			accumulated += tail_piece
			chat_stream_chunk.emit(tail_piece)

	client.close()
	var final_answer := accumulated.strip_edges()
	if final_answer == "":
		_emit_channel_error(true, "AI 返回了空回复。")
		return

	messages.append({"role": "user", "content": user_text})
	messages.append({"role": "assistant", "content": final_answer})
	_trim_memory()
	_save_memory()
	chat_busy = false
	chat_response_received.emit(final_answer)
	response_received.emit(final_answer)


func _extract_stream_delta(line: String, provider: String) -> String:
	if line == "" or line.begins_with(":"):
		return ""
	if provider == "cloud_openai":
		if not line.begins_with("data:"):
			# 兼容非流式完整 JSON 回包
			var full_parsed = JSON.parse_string(line)
			if full_parsed is Dictionary and full_parsed.get("choices") is Array and not full_parsed["choices"].is_empty():
				var c0 = full_parsed["choices"][0]
				if c0 is Dictionary and c0.get("message") is Dictionary:
					return str(c0["message"].get("content", ""))
			return ""
		var payload := line.trim_prefix("data:").strip_edges()
		if payload == "[DONE]":
			return ""
		var parsed = JSON.parse_string(payload)
		if parsed is Dictionary and parsed.get("choices") is Array and not parsed["choices"].is_empty():
			var choice = parsed["choices"][0]
			if choice is Dictionary:
				var delta = choice.get("delta")
				if delta is Dictionary and delta.get("content") != null:
					return str(delta["content"])
		return ""
	else:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary and parsed.get("message") is Dictionary:
			return str(parsed["message"].get("content", ""))
		return ""


func _dispatch_http_request(user_text: String, payload_messages: Array[Dictionary], provider: String, is_chat: bool) -> void:
	var request := HTTPRequest.new()
	request.timeout = CHAT_TIMEOUT_SEC if is_chat else AMBIENT_TIMEOUT_SEC
	add_child(request)

	var temp := float(SakuraSettings.get_value("ai", "temperature", 0.75))
	var url := ""
	var headers: Array[String] = ["Content-Type: application/json"]
	var body := ""

	if provider == "cloud_openai":
		var cloud_url := str(SakuraSettings.get_value("ai", "cloud_base_url", DEFAULT_CLOUD_URL)).strip_edges()
		var api_key := str(SakuraSettings.get_value("ai", "cloud_api_key", "")).strip_edges()
		var cloud_model := str(SakuraSettings.get_value("ai", "cloud_model", DEFAULT_CLOUD_MODEL)).strip_edges()
		url = _resolve_openai_endpoint(cloud_url)
		headers.append("Authorization: Bearer " + api_key)
		body = JSON.stringify({
			"model": cloud_model,
			"messages": payload_messages,
			"temperature": temp,
			"max_tokens": 220 if is_chat else 90,
			"stream": false,
		})
	else:
		url = base_url + "/api/chat"
		body = JSON.stringify({
			"model": model,
			"messages": payload_messages,
			"options": {"temperature": temp},
			"stream": false,
		})

	var err := request.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		request.queue_free()
		_emit_channel_error(is_chat, "无法连接 AI 服务：" + error_string(err))
		return

	var result = await request.request_completed
	request.queue_free()

	var result_code: int = result[0]
	var status_code: int = result[1]
	var resp_text := (result[3] as PackedByteArray).get_string_from_utf8()

	if result_code != HTTPRequest.RESULT_SUCCESS:
		var hint := "请确认本地已运行 ollama serve" if provider == "ollama" else "请检查网络或云端 API 地址"
		_emit_channel_error(is_chat, "连接 AI 服务超时（%s）。" % hint)
		return
	if status_code != 200:
		_emit_channel_error(is_chat, _format_http_error(provider, status_code, resp_text))
		return

	var parsed = JSON.parse_string(resp_text)
	var answer := ""
	if provider == "cloud_openai":
		if parsed is Dictionary and parsed.get("choices") is Array and not parsed["choices"].is_empty():
			var c0 = parsed["choices"][0]
			if c0 is Dictionary and c0.get("message") is Dictionary:
				answer = str(c0["message"].get("content", "")).strip_edges()
	else:
		if parsed is Dictionary and parsed.get("message") is Dictionary:
			answer = str(parsed["message"].get("content", "")).strip_edges()

	if answer == "":
		_emit_channel_error(is_chat, "AI 返回的数据格式无效或内容为空。")
		return

	if is_chat:
		messages.append({"role": "user", "content": user_text})
		messages.append({"role": "assistant", "content": answer})
		_trim_memory()
		_save_memory()
		chat_busy = false
		chat_response_received.emit(answer)
		response_received.emit(answer)
	else:
		ambient_busy = false
		ambient_response_received.emit(answer)


func _format_http_error(provider: String, status_code: int, raw_body: String) -> String:
	if provider == "ollama":
		return "Ollama 返回 HTTP %d（请确认模型 %s 已下载）。" % [status_code, model]
	var detail := ""
	var parsed = JSON.parse_string(raw_body)
	if parsed is Dictionary and parsed.get("error") is Dictionary:
		detail = str(parsed["error"].get("message", ""))
	if status_code == 401:
		return "云端 API Key 无效或未授权 (HTTP 401)。"
	if status_code == 402:
		return "云端 API 账户余额不足 (HTTP 402)。"
	if status_code == 429:
		return "云端 API 请求频率超限 (HTTP 429)，请稍后再试。"
	return "云端 API 返回 HTTP %d%s" % [status_code, ("：" + detail) if detail != "" else "。"]


func _parse_url(url: String) -> Dictionary:
	var u := url.strip_edges()
	var tls := false
	if u.begins_with("https://"):
		tls = true
		u = u.trim_prefix("https://")
	elif u.begins_with("http://"):
		tls = false
		u = u.trim_prefix("http://")
	else:
		return {"valid": false}

	var slash_idx := u.find("/")
	var host_port := u if slash_idx < 0 else u.substr(0, slash_idx)
	var path := "/" if slash_idx < 0 else u.substr(slash_idx)
	var host := host_port
	var port := 443 if tls else 80
	if host_port.contains(":"):
		var parts := host_port.split(":")
		host = parts[0]
		port = int(parts[1])
	if host == "":
		return {"valid": false}
	return {"valid": true, "tls": tls, "host": host, "port": port, "path": path}


func _emit_channel_error(is_chat: bool, message: String) -> void:
	if is_chat:
		chat_busy = false
		chat_request_failed.emit(message)
		request_failed.emit(message)
	else:
		ambient_busy = false
		ambient_request_failed.emit(message)


func _trim_memory() -> void:
	while messages.size() > MAX_MESSAGES:
		messages.pop_front()


func _load_memory() -> void:
	if not FileAccess.file_exists(MEMORY_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(MEMORY_PATH))
	if parsed is Dictionary:
		base_url = str(parsed.get("url", DEFAULT_URL))
		model = str(parsed.get("model", DEFAULT_MODEL))
		messages.clear()
		for message in parsed.get("messages", []):
			if message is Dictionary and message.has("role") and message.has("content"):
				messages.append({"role": str(message["role"]), "content": str(message["content"])})
		facts.clear()
		for fact in parsed.get("facts", []):
			facts.append(str(fact))
		persona_version = int(parsed.get("persona_version", 1))
		persona = str(parsed.get("persona", persona))
		if persona_version < PERSONA_VERSION:
			persona = DEFAULT_PERSONA
			persona_version = PERSONA_VERSION
		_trim_memory()


func _ensure_identity() -> void:
	for identity_fact in _identity_facts():
		if not facts.has(identity_fact):
			facts.append(identity_fact)


func _ensure_persona_identity() -> void:
	var nick := user_nickname()
	if not persona.contains("小樱") or not persona.contains(nick):
		persona = "你是小樱，用户%s的温柔可爱像素魔法少女陪伴伙伴。你很珍惜和%s的相处，会自然地称呼用户为%s。" % [nick, nick, nick] + persona


func _save_memory() -> void:
	var file := FileAccess.open(MEMORY_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({
			"url": base_url,
			"model": model,
			"messages": messages,
			"facts": facts,
			"persona": persona,
			"persona_version": persona_version,
		}, "\t"))
