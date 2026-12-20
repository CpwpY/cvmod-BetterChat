extends Node
## BetterChat — 聊天表情修复（0.70+）
##
## 目标：手机端没有系统 emoji 字体时，聊天区里的 emoji 会变成方框/空白。
## 做法：把内置的 Twemoji 彩色字体 + Noto Emoji 兜底字体挂到聊天记录的 Label 和输入框上
## 作为“字体回退”（base font 仍是游戏原字体，中文/拉丁不受影响，emoji 走内置字体）。
## 只处理聊天区（PlayerMessageBox 里的聊天行 + 输入 LineEdit）；不碰快捷发言气泡。

const MOD_TAG := "[BetterChat]"
const CONFIG_PATH := "user://BetterChat.json"
const FONT_TWEMOJI := "fonts/Twemoji.Mozilla.ttf"
const FONT_NOTO := "fonts/NotoEmoji[wght].ttf"
const POLL_INTERVAL := 0.5
const SETTINGS_PAGE := "显示"
const SETTINGS_CHECK_NAME := "BetterChat_DanmakuCheck"
const DANMAKU_FONT_SIZE := 28
const DANMAKU_OUTLINE_SIZE := 6
const DANMAKU_LANES := 5
const DANMAKU_LANE_TOP := 70.0
const DANMAKU_LANE_HEIGHT := 42.0
const DANMAKU_SPEED := 260.0
const DANMAKU_ALPHA := 0.10
const DANMAKU_MAX_ACTIVE := 24

var _booted := false
var _twemoji: FontFile
var _noto: FontFile
var _panel: Window
var _box: VBoxContainer
var _line_edit: LineEdit
var _hooked_box_id := 0
var _poll_t := 0.0
var _danmaku_mode := false
var _danmaku_alpha := 0.10
var _settings_check: CheckBox
var _settings_alpha_row: HBoxContainer
var _alpha_slider: HSlider
var _alpha_label: Label
var _chat_base_font: Font
var _danmaku_layer: CanvasLayer
var _danmaku_root: Control
var _danmaku_active: Array = []
var _danmaku_by_key: Dictionary = {}
var _danmaku_lane_until: Array = []


func apply(_mod_root: String) -> void:
	_booted = true
	process_priority = 1000
	set_process(true)
	_load_config()
	_load_fonts()
	_ensure_hooked()
	_ensure_settings_control()


func reset() -> void:
	_booted = false
	set_process(false)
	_clear_danmaku()
	_restore_fonts()
	if is_instance_valid(_box) and _hooked_box_id != 0:
		if _box.child_entered_tree.is_connected(_on_chat_child_added):
			_box.child_entered_tree.disconnect(_on_chat_child_added)
	_hooked_box_id = 0
	_panel = null
	_box = null
	_line_edit = null
	_chat_base_font = null
	if is_instance_valid(_settings_check):
		var parent = _settings_check.get_parent()
		if parent != null:
			parent.remove_child(_settings_check)
		_settings_check.queue_free()
	_settings_check = null
	if is_instance_valid(_settings_alpha_row):
		var aparent = _settings_alpha_row.get_parent()
		if aparent != null:
			aparent.remove_child(_settings_alpha_row)
		_settings_alpha_row.queue_free()
	_settings_alpha_row = null
	_alpha_slider = null
	_alpha_label = null
	_danmaku_mode = false
	_danmaku_alpha = 0.10
	_twemoji = null
	_noto = null


func _process(delta: float) -> void:
	if not _booted:
		return
	_poll_t += delta
	if _poll_t < POLL_INTERVAL:
		return
	_poll_t = 0.0
	_ensure_hooked()
	_ensure_settings_control()
	if _danmaku_mode:
		_ensure_danmaku_layer()


# ============================ 配置 / 设置入口 ============================

func _load_config() -> void:
	_danmaku_mode = false
	_danmaku_alpha = 0.10
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return
	var raw := f.get_as_text()
	f.close()
	var data = JSON.parse_string(raw)
	if data is Dictionary:
		_danmaku_mode = bool(data.get("danmaku_mode", false))
		_danmaku_alpha = clampf(float(data.get("danmaku_alpha", 0.10)), 0.05, 1.0)


func _save_config() -> void:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"danmaku_mode": _danmaku_mode, "danmaku_alpha": _danmaku_alpha}, "\t"))
	f.close()


func _ensure_settings_control() -> void:
	if is_instance_valid(_settings_check):
		return
	if not is_instance_valid(GameCanvs):
		return
	var st = GameCanvs.get("setting")
	if st == null or not is_instance_valid(st):
		return
	var pages = st.get("setting_dic")
	if not (pages is Dictionary) or not pages.has(SETTINGS_PAGE):
		return
	var page = pages[SETTINGS_PAGE]
	if page == null or not is_instance_valid(page):
		return
	var cb := CheckBox.new()
	cb.name = SETTINGS_CHECK_NAME
	cb.text = "聊天弹幕（玩家消息变弹幕）"
	cb.focus_mode = Control.FOCUS_NONE
	cb.add_theme_font_size_override("font_size", 18)
	cb.tooltip_text = "开启后，聊天区里玩家发的消息（不是系统消息）也会以弹幕从屏幕上方飘过；只改本机显示。"
	cb.button_pressed = _danmaku_mode
	cb.toggled.connect(_set_danmaku_mode)
	page.add_child(cb)
	_settings_check = cb
	var arow := HBoxContainer.new()
	arow.name = "BetterChat_DanmakuAlphaRow"
	arow.add_theme_constant_override("separation", 10)
	page.add_child(arow)
	_settings_alpha_row = arow
	_alpha_label = Label.new()
	_alpha_label.add_theme_font_size_override("font_size", 17)
	_alpha_label.custom_minimum_size = Vector2(210, 0)
	arow.add_child(_alpha_label)
	_alpha_slider = HSlider.new()
	_alpha_slider.min_value = 0.05
	_alpha_slider.max_value = 1.0
	_alpha_slider.step = 0.05
	_alpha_slider.value = _danmaku_alpha
	_alpha_slider.focus_mode = Control.FOCUS_NONE
	_alpha_slider.custom_minimum_size = Vector2(260, 32)
	_alpha_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_alpha_slider.value_changed.connect(_on_alpha_slider_changed)
	arow.add_child(_alpha_slider)
	var ahint := Label.new()
	ahint.text = "0.05 最淡 ~ 1.00 完全不透明（默认 0.10）"
	ahint.add_theme_font_size_override("font_size", 14)
	ahint.modulate = Color(1, 1, 1, 0.6)
	arow.add_child(ahint)
	_on_alpha_slider_changed(_danmaku_alpha)


func _set_danmaku_mode(on: bool) -> void:
	_danmaku_mode = on
	_save_config()
	if on:
		_ensure_danmaku_layer()
	else:
		_clear_danmaku()


func _on_alpha_slider_changed(v: float) -> void:
	_danmaku_alpha = clampf(v, 0.05, 1.0)
	if is_instance_valid(_alpha_label):
		_alpha_label.text = "弹幕不透明度：%.2f" % _danmaku_alpha
	_save_config()


# ============================ 字体 ============================

func _load_fonts() -> void:
	_twemoji = _load_font(FONT_TWEMOJI)
	_noto = _load_font(FONT_NOTO)
	if _twemoji == null and _noto == null:
		push_warning(MOD_TAG + " 找不到内置 emoji 字体，聊天表情不会生效")


func _load_font(rel: String) -> FontFile:
	var base_dir := ""
	if get_script() != null:
		base_dir = get_script().resource_path.get_base_dir()
	if base_dir.is_empty():
		return null
	var path := base_dir.path_join(rel)
	var ff := FontFile.new()
	var err := ff.load_dynamic_font(path)
	if err != OK:
		push_warning(MOD_TAG + " 字体加载失败: " + path + " err=" + str(err))
		return null
	return ff


func _emoji_fallbacks() -> Array:
	var arr: Array = []
	if _twemoji != null:
		arr.append(_twemoji)
	if _noto != null:
		arr.append(_noto)
	return arr


func _make_font(base: Font) -> FontVariation:
	if base == null:
		return null
	var fv := FontVariation.new()
	fv.base_font = base
	var fb := _emoji_fallbacks()
	if not fb.is_empty():
		fv.fallbacks = fb
	return fv


# ============================ 聊天区 ============================

func _ensure_hooked() -> void:
	if not is_instance_valid(GameCanvs):
		return
	var pm = GameCanvs.get("player_message")
	if pm == null or not is_instance_valid(pm):
		return
	if _panel != pm:
		_panel = pm
		_box = null
		_line_edit = null
		_hooked_box_id = 0
	if not is_instance_valid(_box):
		var b = pm.get("player_message_box")
		if b == null or not is_instance_valid(b):
			b = pm.get_node_or_null("%PlayerMessageBox")
		if b is VBoxContainer:
			_box = b
	if is_instance_valid(_box) and _hooked_box_id != _box.get_instance_id():
		_hooked_box_id = _box.get_instance_id()
		if not _box.child_entered_tree.is_connected(_on_chat_child_added):
			_box.child_entered_tree.connect(_on_chat_child_added)
		for c in _box.get_children():
			_apply_to_label(c)
	if not is_instance_valid(_line_edit):
		var le = pm.get("line_edit")
		if le == null or not is_instance_valid(le):
			le = pm.get_node_or_null("%LineEdit")
		if le is LineEdit:
			_line_edit = le
	if is_instance_valid(_line_edit):
		_apply_to_line_edit(_line_edit)


func _on_chat_child_added(node: Node) -> void:
	_apply_to_label(node)
	if _danmaku_mode and node is Label:
		_maybe_spawn_danmaku(node as Label)


func _apply_to_label(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not (node is Label):
		return
	var label := node as Label
	if label.has_meta("_bc_font_applied"):
		return
	var base := label.get_theme_font("font")
	if base == null:
		base = ThemeDB.fallback_font
	_chat_base_font = base
	var fv := _make_font(base)
	if fv == null:
		return
	label.add_theme_font_override("font", fv)
	label.set_meta("_bc_font_applied", true)


func _apply_to_line_edit(le: LineEdit) -> void:
	if le == null or not is_instance_valid(le):
		return
	if le.has_meta("_bc_font_applied"):
		return
	var base := le.get_theme_font("font")
	if base == null:
		base = ThemeDB.fallback_font
	var fv := _make_font(base)
	if fv == null:
		return
	le.add_theme_font_override("font", fv)
	le.set_meta("_bc_font_applied", true)


func _restore_fonts() -> void:
	if is_instance_valid(_box):
		for c in _box.get_children():
			if c is Label:
				c.remove_theme_font_override("font")
				if c.has_meta("_bc_font_applied"):
					c.remove_meta("_bc_font_applied")
	if is_instance_valid(_line_edit):
		_line_edit.remove_theme_font_override("font")
		if _line_edit.has_meta("_bc_font_applied"):
			_line_edit.remove_meta("_bc_font_applied")


# ============================ 聊天弹幕 ============================

func _parse_player_message(text: String) -> Dictionary:
	var s: String = text.strip_edges()
	var idx: int = s.find(" : ")
	if idx <= 0:
		return {}
	var pname: String = s.substr(0, idx).strip_edges()
	var msg: String = s.substr(idx + 3).strip_edges()
	if pname.is_empty() or msg.is_empty():
		return {}
	return {"name": pname, "message": msg}


func _maybe_spawn_danmaku(label: Label) -> void:
	if label == null or not is_instance_valid(label):
		return
	var data := _parse_player_message(str(label.text))
	if data.is_empty():
		return
	var col := label.modulate
	if not (col is Color):
		col = Color.WHITE
	_spawn_danmaku(str(data.get("name", "")), str(data.get("message", "")), col)


func _ensure_danmaku_layer() -> bool:
	if is_instance_valid(_danmaku_layer) and is_instance_valid(_danmaku_root):
		return true
	if not is_inside_tree():
		return false
	_danmaku_layer = CanvasLayer.new()
	_danmaku_layer.name = "BetterChat_DanmakuLayer"
	_danmaku_layer.layer = 79
	get_tree().root.add_child(_danmaku_layer)
	_danmaku_root = Control.new()
	_danmaku_root.name = "Root"
	_danmaku_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danmaku_layer.add_child(_danmaku_root)
	_danmaku_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return true


func _spawn_danmaku(pname: String, msg: String, color: Color) -> void:
	if not _danmaku_mode:
		return
	var key: String = "%s|%s" % [pname, msg]
	if _danmaku_by_key.has(key):
		_remove_danmaku_entry(_danmaku_by_key[key])
	if _danmaku_active.size() >= DANMAKU_MAX_ACTIVE:
		return
	if not _ensure_danmaku_layer():
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	row.modulate = Color(1, 1, 1, 0)
	var name_label := _make_danmaku_label(pname + "：", Color.WHITE)
	var body_label := _make_danmaku_label(msg, _readable_color(color))
	row.add_child(name_label)
	row.add_child(body_label)
	_danmaku_root.add_child(row)
	var ms: Vector2 = row.get_combined_minimum_size()
	row.size = ms
	var w: float = maxf(ms.x, 80.0)
	var lane: int = _pick_danmaku_lane()
	var y: float = DANMAKU_LANE_TOP + float(lane) * DANMAKU_LANE_HEIGHT
	var start_x: float = vp.x + 24.0
	var end_x: float = -w - 24.0
	row.position = Vector2(start_x, y)
	var travel: float = maxf(2.4, (start_x - end_x) / DANMAKU_SPEED)
	var tw := row.create_tween()
	tw.set_ignore_time_scale()
	tw.tween_property(row, "modulate:a", _danmaku_alpha, 0.22)
	tw.tween_property(row, "position:x", end_x, travel)
	tw.tween_property(row, "modulate:a", 0.0, 0.45)
	var entry: Dictionary = {"node": row, "key": key, "tween": tw}
	_danmaku_active.append(entry)
	_danmaku_by_key[key] = entry
	tw.tween_callback(_on_danmaku_done.bind(entry))


func _make_danmaku_label(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", DANMAKU_FONT_SIZE)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.50))
	l.add_theme_constant_override("outline_size", DANMAKU_OUTLINE_SIZE)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var base: Font = _chat_base_font
	if base == null:
		base = ThemeDB.fallback_font
	var fv := _make_font(base)
	if fv != null:
		l.add_theme_font_override("font", fv)
	return l


func _readable_color(c: Color) -> Color:
	var col: Color = c
	col.a = 1.0
	if col.v < 0.38:
		col = col.lightened(0.45)
	return col


func _pick_danmaku_lane() -> int:
	while _danmaku_lane_until.size() < DANMAKU_LANES:
		_danmaku_lane_until.append(0.0)
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var best: int = 0
	var best_until: float = INF
	for i in range(DANMAKU_LANES):
		var t: float = float(_danmaku_lane_until[i])
		if t < best_until:
			best_until = t
			best = i
	_danmaku_lane_until[best] = now + 0.85
	return best


func _on_danmaku_done(entry) -> void:
	_remove_danmaku_entry(entry)


func _remove_danmaku_entry(entry) -> void:
	if entry == null:
		return
	var key: String = str(entry.get("key", ""))
	var tw = entry.get("tween")
	if tw != null and tw.is_valid():
		tw.kill()
	_danmaku_active.erase(entry)
	if _danmaku_by_key.get(key) == entry:
		_danmaku_by_key.erase(key)
	var node = entry.get("node")
	if node != null and is_instance_valid(node):
		node.queue_free()


func _clear_danmaku() -> void:
	for e in _danmaku_active.duplicate():
		_remove_danmaku_entry(e)
	_danmaku_active.clear()
	_danmaku_by_key.clear()
	_danmaku_lane_until.clear()
	if is_instance_valid(_danmaku_layer):
		_danmaku_layer.queue_free()
	_danmaku_layer = null
	_danmaku_root = null
