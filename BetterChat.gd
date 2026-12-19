extends Node
## BetterChat — 聊天表情修复（0.70+）
##
## 目标：手机端没有系统 emoji 字体时，聊天区里的 emoji 会变成方框/空白。
## 做法：把内置的 Twemoji 彩色字体 + Noto Emoji 兜底字体挂到聊天记录的 Label 和输入框上
## 作为“字体回退”（base font 仍是游戏原字体，中文/拉丁不受影响，emoji 走内置字体）。
## 只处理聊天区（PlayerMessageBox 里的聊天行 + 输入 LineEdit）；不碰快捷发言气泡。

const MOD_TAG := "[BetterChat]"
const FONT_TWEMOJI := "fonts/Twemoji.Mozilla.ttf"
const FONT_NOTO := "fonts/NotoEmoji[wght].ttf"
const POLL_INTERVAL := 0.5

var _booted := false
var _twemoji: FontFile
var _noto: FontFile
var _panel: Window
var _box: VBoxContainer
var _line_edit: LineEdit
var _hooked_box_id := 0
var _poll_t := 0.0


func apply(_mod_root: String) -> void:
	_booted = true
	process_priority = 1000
	set_process(true)
	_load_fonts()
	_ensure_hooked()


func reset() -> void:
	_booted = false
	set_process(false)
	_restore_fonts()
	if is_instance_valid(_box) and _hooked_box_id != 0:
		if _box.child_entered_tree.is_connected(_on_chat_child_added):
			_box.child_entered_tree.disconnect(_on_chat_child_added)
	_hooked_box_id = 0
	_panel = null
	_box = null
	_line_edit = null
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
