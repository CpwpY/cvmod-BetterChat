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

# ---- 语音聊天（1.2.0） ----
const VOICE_TYPE := "BetterChatVoice"
const VOICE_PROTO := 1
const VOICE_STATE_ALL := 0      # 房间全员
const VOICE_STATE_TEAM := 1     # 仅队友
const VOICE_STATE_OFF := 2      # 关
const VOICE_STATE_COUNT := 3
const VOICE_SCOPE_ALL := 0
const VOICE_SCOPE_TEAM := 1
const VOICE_SAMPLE_RATE := 8000
const VOICE_FRAMES_PER_PACKET := 2
const VOICE_SAMPLES_PER_PACKET := 320   # 8000 * 20ms * 2
const VOICE_MAX_FIFO_SAMPLES := 4800    # 0.6s @ 8k，防延迟堆积
const VOICE_SPEAKER_TIMEOUT_US := 3000000
const VOICE_VAD_MIN_THRESHOLD := 0.010       # 抬高门限：实测空房间麦克风底噪 RMS 约 0.009–0.021，旧值 0.0035 会让开麦一直发噪声
const VOICE_VAD_NOISE_FLOOR_INIT := 0.004
const VOICE_VAD_NOISE_MULT := 2.0
const VOICE_VAD_HANGOVER_PACKETS := 5
const VOICE_ECHO_GUARD_US := 350000   # 0.35s：远端语音播放期间/结束后暂停发麦；不再按“自己刚发过”屏蔽接收
const VOICE_GAP_TIMEOUT_US := 80000   # 乱序/丢包缺口等待上限：无后续新包时也必须由播放循环按时补齐
const VOICE_CAPTURE_WARMUP_SKIP_US := 100000   # 采集测速：先跳过启动前 100ms
const VOICE_CAPTURE_WARMUP_MEASURE_US := 300000  # 再采样 300ms 真实帧率（约 0.4s 后开始发送，之后一直用测得的速率）
const VOICE_MIC_VOL_MIN := 0.0
const VOICE_MIC_VOL_MAX := 2.0
const VOICE_MIC_VOL_DEFAULT := 1.0
const VOICE_RADIO_VOL_MIN := 0.0
const VOICE_RADIO_VOL_MAX := 2.0
const VOICE_RADIO_VOL_DEFAULT := 1.0
const VOICE_BTN_WIDTH := 128.0
const VOICE_BTN_HEIGHT := 38.0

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

# ---- 语音聊天状态 ----
var _voice_codec = null
var _voice_default_channel: int = VOICE_STATE_ALL
var _voice_mic_default_on: bool = false
var _voice_listen_default_on: bool = true
var _voice_echo_filter: bool = true
var _voice_mic_volume: float = VOICE_MIC_VOL_DEFAULT
var _voice_radio_volume: float = VOICE_RADIO_VOL_DEFAULT
var _mic_state: int = VOICE_STATE_OFF
var _listen_state: int = VOICE_STATE_OFF
var _room_sig := ""
var _mic_pending := false
var _mic_request_token := 0
var _voice_capture_bus := -1
var _voice_playback_bus := -1
var _voice_input_enabled := false
var _voice_prev_enable_input := false
var _mic_player: AudioStreamPlayer
var _capture_effect: AudioEffectCapture
var _voice_seq := 0
var _pcm_accum := PackedFloat32Array()
var _vad_active := false
var _vad_hangover := 0
var _vad_noise_floor: float = VOICE_VAD_NOISE_FLOOR_INIT
var _voice_echo_guard_until_us := 0
var _voice_last_tx_us := 0
var _voice_capture_rate_est := 0.0   # 实测采集帧率（frames/s）；游戏 0.72.6 WASAPI 实测 get_mix_rate()=48000 但 AudioEffectCapture 实际约 190000 帧/s，按 48000 重采样会把声音加速约 4 倍
var _voice_capture_warm_t0_us := 0
var _voice_capture_measure_t0_us := 0
var _voice_capture_measure_frames := 0
var _voice_capture_warm_frames := PackedVector2Array()
var _speakers: Dictionary = {}
var _voice_btn_box: VBoxContainer
var _voice_mic_btn: Button
var _voice_listen_btn: Button
var _voice_btn_parent_id := 0
var _voice_settings_nodes: Array = []
var _voice_default_channel_opt: OptionButton
var _voice_mic_default_cb: CheckBox
var _voice_listen_default_cb: CheckBox
var _voice_echo_filter_cb: CheckBox
var _voice_mic_volume_slider: HSlider
var _voice_mic_volume_label: Label
var _voice_radio_volume_slider: HSlider
var _voice_radio_volume_label: Label
var _exit_hook_btn: Button = null
var _exit_btn_orig := Callable()
var _exit_in_progress := false
var _auto_accept_overridden := false
var _prev_auto_accept_quit := true


func apply(_mod_root: String) -> void:
	_booted = true
	process_priority = 1000
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_load_config()
	_load_fonts()
	_load_voice_codec()
	_voice_connect_transport()
	_ensure_hooked()
	_ensure_settings_control()
	_ensure_exit_hooks()


func reset() -> void:
	_clear_exit_hooks()
	_booted = false
	_voice_shutdown()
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
	for node in _voice_settings_nodes:
		if node != null and is_instance_valid(node):
			var vp = node.get_parent()
			if vp != null:
				vp.remove_child(node)
			node.queue_free()
	_voice_settings_nodes.clear()
	_voice_default_channel_opt = null
	_voice_mic_default_cb = null
	_voice_listen_default_cb = null
	_voice_echo_filter_cb = null
	_voice_mic_volume_slider = null
	_voice_mic_volume_label = null
	_voice_radio_volume_slider = null
	_voice_radio_volume_label = null
	_danmaku_mode = false
	_danmaku_alpha = 0.10
	_voice_default_channel = VOICE_STATE_ALL
	_voice_mic_default_on = false
	_voice_listen_default_on = true
	_voice_echo_filter = true
	_voice_mic_volume = VOICE_MIC_VOL_DEFAULT
	_voice_radio_volume = VOICE_RADIO_VOL_DEFAULT
	_voice_echo_guard_until_us = 0
	_voice_last_tx_us = 0
	_twemoji = null
	_noto = null


func _ensure_exit_hooks() -> void:
	if not is_inside_tree():
		return
	# 以本 mod 接管关闭流程：先停麦克风/播放，等引擎音频线程收回资源后再退出。
	# 直接带着活动的 AudioStreamMicrophone 让 SceneTree.quit() 退出，在 Godot 4.6 WASAPI 上实测
	# 必现 0xC0000005（无 mod、裸麦克风也一样）；停止采集后必须再经过至少 1 个完整帧再退出才安全。
	var win := get_window()
	if win != null and not win.close_requested.is_connected(_on_window_close_requested):
		win.close_requested.connect(_on_window_close_requested)
	if not _auto_accept_overridden:
		_prev_auto_accept_quit = get_tree().auto_accept_quit
		get_tree().auto_accept_quit = false
		_auto_accept_overridden = true
	# 游戏主界面(Home)的「退出」按钮直接调 get_tree().quit()，不走 close_requested。
	# 只有 Home 下的退出才真退出（暂停 Menu 下同名按钮只是回标题，不能碰）。
	if not is_instance_valid(_exit_hook_btn):
		_exit_hook_btn = null
		_exit_btn_orig = Callable()
	elif _exit_hook_btn.pressed.is_connected(_on_home_exit_pressed):
		return
	for cand in get_tree().root.find_children("退出", "Button", true, false):
		if not _is_under_home(cand):
			continue
		var btn := cand as Button
		if btn == null or btn.pressed.is_connected(_on_home_exit_pressed):
			continue
		var orig := Callable()
		for cn in btn.pressed.get_connections():
			var cb: Callable = cn.get("callable")
			if cb.get_object() != self and str(cb.get_method()) == "_on_退出_pressed":
				orig = cb
				break
		if orig.is_valid():
			# 把 Home 原来的同步 quit 回调换到我们身后：先安全停音、等两帧，再调用原回调退出。
			btn.pressed.disconnect(orig)
			btn.pressed.connect(_on_home_exit_pressed)
			_exit_hook_btn = btn
			_exit_btn_orig = orig
			break


func _is_under_home(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		var scr = p.get_script()
		if scr != null and str(scr.resource_path).ends_with("/home.gd"):
			return true
		p = p.get_parent()
	return false


func _clear_exit_hooks() -> void:
	if is_inside_tree():
		var win := get_window()
		if win != null and win.close_requested.is_connected(_on_window_close_requested):
			win.close_requested.disconnect(_on_window_close_requested)
		if _auto_accept_overridden:
			get_tree().auto_accept_quit = _prev_auto_accept_quit
			_auto_accept_overridden = false
	if is_instance_valid(_exit_hook_btn):
		if _exit_hook_btn.pressed.is_connected(_on_home_exit_pressed):
			_exit_hook_btn.pressed.disconnect(_on_home_exit_pressed)
		if _exit_btn_orig.is_valid() and not _exit_hook_btn.pressed.is_connected(_exit_btn_orig):
			_exit_hook_btn.pressed.connect(_exit_btn_orig)
	_exit_hook_btn = null
	_exit_btn_orig = Callable()
	_exit_in_progress = false


func _on_window_close_requested() -> void:
	if _exit_in_progress:
		return
	_exit_in_progress = true
	await _shutdown_audio_for_quit()
	if is_inside_tree():
		get_tree().quit()


func _on_home_exit_pressed() -> void:
	if _exit_in_progress:
		return
	_exit_in_progress = true
	await _shutdown_audio_for_quit()
	if _exit_btn_orig.is_valid():
		_exit_btn_orig.call()
	elif is_inside_tree():
		get_tree().quit()


func _shutdown_audio_for_quit() -> void:
	# 退出前仍有活动的麦克风采集（或远端播放）时，先优雅停采/停播并移除自建总线；
	# 关键是之后必须让出至少一个完整帧（实测立刻 quit 仍崩，等 1~2 帧后稳定 exit 0）。
	if _voice_input_enabled or is_instance_valid(_mic_player) or not _speakers.is_empty():
		_voice_cleanup_audio()
		_mic_state = VOICE_STATE_OFF
		_listen_state = VOICE_STATE_OFF
		_voice_last_tx_us = 0
		_voice_echo_guard_until_us = 0
		_pcm_accum = PackedFloat32Array()
		_vad_active = false
		_vad_hangover = 0
	if is_inside_tree():
		await get_tree().process_frame
		if is_inside_tree():
			await get_tree().process_frame


func _process(delta: float) -> void:
	if not _booted:
		return
	_voice_process(delta)
	_poll_t += delta
	if _poll_t < POLL_INTERVAL:
		return
	_poll_t = 0.0
	_ensure_hooked()
	_ensure_settings_control()
	_voice_ensure_buttons()
	_ensure_exit_hooks()
	if _danmaku_mode:
		_ensure_danmaku_layer()


# ============================ 配置 / 设置入口 ============================

func _load_config() -> void:
	_danmaku_mode = false
	_danmaku_alpha = 0.10
	_voice_default_channel = VOICE_STATE_ALL
	_voice_mic_default_on = false
	_voice_listen_default_on = true
	_voice_echo_filter = true
	_voice_mic_volume = VOICE_MIC_VOL_DEFAULT
	_voice_radio_volume = VOICE_RADIO_VOL_DEFAULT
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
		var vc := str(data.get("voice_default_channel", "all"))
		_voice_default_channel = VOICE_STATE_TEAM if vc == "team" else VOICE_STATE_ALL
		_voice_mic_default_on = bool(data.get("voice_mic_default_on", false))
		_voice_listen_default_on = bool(data.get("voice_listen_default_on", true))
		_voice_echo_filter = bool(data.get("voice_echo_filter", true))
		_voice_mic_volume = clampf(float(data.get("voice_mic_volume", VOICE_MIC_VOL_DEFAULT)), VOICE_MIC_VOL_MIN, VOICE_MIC_VOL_MAX)
		_voice_radio_volume = clampf(float(data.get("voice_radio_volume", VOICE_RADIO_VOL_DEFAULT)), VOICE_RADIO_VOL_MIN, VOICE_RADIO_VOL_MAX)


func _save_config() -> void:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"danmaku_mode": _danmaku_mode,
		"danmaku_alpha": _danmaku_alpha,
		"voice_default_channel": "team" if _voice_default_channel == VOICE_STATE_TEAM else "all",
		"voice_mic_default_on": _voice_mic_default_on,
		"voice_listen_default_on": _voice_listen_default_on,
		"voice_echo_filter": _voice_echo_filter,
		"voice_mic_volume": _voice_mic_volume,
		"voice_radio_volume": _voice_radio_volume,
	}, "\t"))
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
	_build_voice_settings(page)


func _build_voice_settings(page: Node) -> void:
	var title := Label.new()
	title.name = "BetterChat_VoiceTitle"
	title.text = "— 语音聊天 —"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.62, 0.86, 1.0, 1.0))
	page.add_child(title)
	_voice_settings_nodes.append(title)

	var chrow := HBoxContainer.new()
	chrow.name = "BetterChat_VoiceDefaultChannelRow"
	chrow.add_theme_constant_override("separation", 10)
	page.add_child(chrow)
	_voice_settings_nodes.append(chrow)
	var chlabel := Label.new()
	chlabel.text = "语音默认频道："
	chlabel.add_theme_font_size_override("font_size", 17)
	chrow.add_child(chlabel)
	var opt := OptionButton.new()
	opt.name = "BetterChat_VoiceDefaultChannel"
	opt.add_item("房间全员", VOICE_STATE_ALL)
	opt.add_item("仅队友", VOICE_STATE_TEAM)
	opt.selected = _voice_default_channel
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size = Vector2(150, 32)
	opt.add_theme_font_size_override("font_size", 17)
	opt.tooltip_text = "进入新房间时，开启着的麦克风/收音器使用的频道；默认是「房间全员」。"
	opt.item_selected.connect(_on_voice_default_channel_selected)
	chrow.add_child(opt)
	_voice_default_channel_opt = opt
	var chint := Label.new()
	chint.text = "（默认 房间全员；收音器为房间全员时也能听到队内频道的发言）"
	chint.add_theme_font_size_override("font_size", 14)
	chint.modulate = Color(1, 1, 1, 0.6)
	chrow.add_child(chint)

	var mic_cb := CheckBox.new()
	mic_cb.name = "BetterChat_VoiceMicDefaultOn"
	mic_cb.text = "麦克风默认为开启（进入新房间时；默认关闭）"
	mic_cb.focus_mode = Control.FOCUS_NONE
	mic_cb.add_theme_font_size_override("font_size", 17)
	mic_cb.tooltip_text = "勾选后，每次进入新房间麦克风会自动开启到「语音默认频道」；取消则默认关闭。"
	mic_cb.button_pressed = _voice_mic_default_on
	mic_cb.toggled.connect(_on_voice_mic_default_toggled)
	page.add_child(mic_cb)
	_voice_settings_nodes.append(mic_cb)
	_voice_mic_default_cb = mic_cb

	var listen_cb := CheckBox.new()
	listen_cb.name = "BetterChat_VoiceListenDefaultOn"
	listen_cb.text = "收音器默认为开启（进入新房间时；默认开启 = 房间全员）"
	listen_cb.focus_mode = Control.FOCUS_NONE
	listen_cb.add_theme_font_size_override("font_size", 17)
	listen_cb.tooltip_text = "勾选后，每次进入新房间收音器会自动开启到「语音默认频道」（默认房间全员）；取消则默认关闭。"
	listen_cb.button_pressed = _voice_listen_default_on
	listen_cb.toggled.connect(_on_voice_listen_default_toggled)
	page.add_child(listen_cb)
	_voice_settings_nodes.append(listen_cb)
	_voice_listen_default_cb = listen_cb

	# 麦克风音量（拾音增益，实时生效，只影响发给别人的语音；不影响本地监听——本机采集总线始终静音）
	var mrow := HBoxContainer.new()
	mrow.name = "BetterChat_VoiceMicVolumeRow"
	mrow.add_theme_constant_override("separation", 10)
	page.add_child(mrow)
	_voice_settings_nodes.append(mrow)
	var mlab := Label.new()
	mlab.add_theme_font_size_override("font_size", 17)
	mlab.custom_minimum_size = Vector2(200, 0)
	mrow.add_child(mlab)
	_voice_mic_volume_label = mlab
	var msl := HSlider.new()
	msl.name = "BetterChat_VoiceMicVolume"
	msl.min_value = VOICE_MIC_VOL_MIN
	msl.max_value = VOICE_MIC_VOL_MAX
	msl.step = 0.05
	msl.value = _voice_mic_volume
	msl.focus_mode = Control.FOCUS_NONE
	msl.custom_minimum_size = Vector2(260, 32)
	msl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	msl.tooltip_text = "调节你说话发给别人的音量：0% 静音 ~ 100% 原始 ~ 200% 放大（默认 100%）。实时生效并保存；对方听不清可调高，破音/底噪大就调低。"
	msl.value_changed.connect(_on_voice_mic_volume_changed)
	mrow.add_child(msl)
	_voice_mic_volume_slider = msl
	var mhint := Label.new()
	mhint.text = "0%–200%（默认 100%；发给别人的增益）"
	mhint.add_theme_font_size_override("font_size", 14)
	mhint.modulate = Color(1, 1, 1, 0.6)
	mrow.add_child(mhint)
	_on_voice_mic_volume_changed(_voice_mic_volume)

	# 收音器（收音机）音量：听别人语音的播放增益，实时生效
	var rrow := HBoxContainer.new()
	rrow.name = "BetterChat_VoiceRadioVolumeRow"
	rrow.add_theme_constant_override("separation", 10)
	page.add_child(rrow)
	_voice_settings_nodes.append(rrow)
	var rlab := Label.new()
	rlab.add_theme_font_size_override("font_size", 17)
	rlab.custom_minimum_size = Vector2(200, 0)
	rrow.add_child(rlab)
	_voice_radio_volume_label = rlab
	var rsl := HSlider.new()
	rsl.name = "BetterChat_VoiceRadioVolume"
	rsl.min_value = VOICE_RADIO_VOL_MIN
	rsl.max_value = VOICE_RADIO_VOL_MAX
	rsl.step = 0.05
	rsl.value = _voice_radio_volume
	rsl.focus_mode = Control.FOCUS_NONE
	rsl.custom_minimum_size = Vector2(260, 32)
	rsl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rsl.tooltip_text = "调节你听别人语音的音量（收音器/收音机音量）：0% 静音 ~ 100% 原始 ~ 200% 放大（默认 100%）。实时生效并保存；不影响游戏音效和你的麦克风。"
	rsl.value_changed.connect(_on_voice_radio_volume_changed)
	rrow.add_child(rsl)
	_voice_radio_volume_slider = rsl
	var rhint := Label.new()
	rhint.text = "0%–200%（默认 100%；听别人的增益）"
	rhint.add_theme_font_size_override("font_size", 14)
	rhint.modulate = Color(1, 1, 1, 0.6)
	rrow.add_child(rhint)
	_on_voice_radio_volume_changed(_voice_radio_volume)

	var echo_cb := CheckBox.new()
	echo_cb.name = "BetterChat_VoiceEchoFilter"
	echo_cb.text = "回声过滤（外放防回授，默认开启）"
	echo_cb.focus_mode = Control.FOCUS_NONE
	echo_cb.add_theme_font_size_override("font_size", 17)
	echo_cb.tooltip_text = "默认开启：正在播放别人的语音期间及结束后约 0.35 秒内，暂停发送你的麦克风，防止外放时把扬声器里的对方语音再录回去；不会再按“自己刚发过”来屏蔽你收听别人的语音。戴耳机想同时说话/开麦常开可关闭；外放建议保持开启。"
	echo_cb.button_pressed = _voice_echo_filter
	echo_cb.toggled.connect(_on_voice_echo_filter_toggled)
	page.add_child(echo_cb)
	_voice_settings_nodes.append(echo_cb)
	_voice_echo_filter_cb = echo_cb

	var hint := Label.new()
	hint.name = "BetterChat_VoiceHint"
	hint.text = "每次进入新房间，麦克风和收音器都会恢复为：默认频道 + 上面的默认开/关。\n房间内点击快捷发言旁的两个按钮可临时切换：房间全员 → 仅队友 → 关。\n麦克风默认关；收音器默认开（房间全员）。这里的默认值改动对下一个进入的房间生效。\n麦克风音量 / 收音器音量（0%–200%，默认 100%）实时生效并保存；只影响语音，不动游戏音效。\n回声过滤默认开启、实时生效：外放时听到别人说话会暂时停发你的麦克风；戴耳机想同时说话可在上面关闭。"
	hint.add_theme_font_size_override("font_size", 14)
	hint.modulate = Color(1, 1, 1, 0.62)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(520, 0)
	page.add_child(hint)
	_voice_settings_nodes.append(hint)


func _on_voice_default_channel_selected(index: int) -> void:
	_voice_default_channel = VOICE_STATE_TEAM if index == 1 else VOICE_STATE_ALL
	_save_config()


func _on_voice_mic_default_toggled(on: bool) -> void:
	_voice_mic_default_on = on
	_save_config()


func _on_voice_listen_default_toggled(on: bool) -> void:
	_voice_listen_default_on = on
	_save_config()


func _on_voice_echo_filter_toggled(on: bool) -> void:
	_voice_echo_filter = on
	if not on:
		_voice_echo_guard_until_us = 0
	_voice_refresh_buttons()
	_save_config()


func _on_voice_mic_volume_changed(value: float) -> void:
	_voice_mic_volume = clampf(value, VOICE_MIC_VOL_MIN, VOICE_MIC_VOL_MAX)
	if is_instance_valid(_voice_mic_volume_label):
		_voice_mic_volume_label.text = "麦克风音量：%d%%" % int(round(_voice_mic_volume * 100.0))
	_save_config()


func _on_voice_radio_volume_changed(value: float) -> void:
	_voice_radio_volume = clampf(value, VOICE_RADIO_VOL_MIN, VOICE_RADIO_VOL_MAX)
	if _voice_radio_volume <= 0.0001:
		# 收音器 0% 时远端帧全为静音，不应再保留回声保护而压住本机麦克风。
		_voice_echo_guard_until_us = 0
	if is_instance_valid(_voice_radio_volume_label):
		_voice_radio_volume_label.text = "收音器音量：%d%%" % int(round(_voice_radio_volume * 100.0))
	_save_config()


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


# ============================ 语音聊天（1.2.0） ============================
# 开/关麦模式（不是按住说话）；每个房间成员独立选择：
#   麦克风：房间全员 / 仅队友 / 关    收音器：房间全员 / 仅队友 / 关
# 语音包走游戏现有网络：
#   官方服务器：Net.send(Broadcast) → 房间服中继 → Client.sync_data_received
#   局域网：客机 → 房主（ServerProcessor.message_receive）→ 房主中继广播 → 各客机
#   Steam：0.72.5 的 SteamClient 没有对 Mod 暴露自定义包接收信号，暂不支持。

func _load_voice_codec() -> void:
	if _voice_codec != null:
		return
	var base_dir := ""
	if get_script() != null:
		base_dir = get_script().resource_path.get_base_dir()
	if base_dir.is_empty():
		push_warning(MOD_TAG + " 无法定位 Mod 目录，语音不可用")
		return
	var path := base_dir.path_join("voice_codec.gd")
	var scr = load(path)
	if scr == null:
		push_warning(MOD_TAG + " 语音编解码脚本加载失败: " + path)
		return
	_voice_codec = scr.new()


func _voice_connect_transport() -> void:
	if is_instance_valid(Client) and Client.has_signal("sync_data_received"):
		if not Client.sync_data_received.is_connected(_on_voice_server_sync_data):
			Client.sync_data_received.connect(_on_voice_server_sync_data)
	if is_instance_valid(ServerProcessor) and ServerProcessor.has_signal("message_receive"):
		if not ServerProcessor.message_receive.is_connected(_on_voice_lan_message):
			ServerProcessor.message_receive.connect(_on_voice_lan_message)


func _voice_disconnect_transport() -> void:
	if is_instance_valid(Client) and Client.has_signal("sync_data_received"):
		if Client.sync_data_received.is_connected(_on_voice_server_sync_data):
			Client.sync_data_received.disconnect(_on_voice_server_sync_data)
	if is_instance_valid(ServerProcessor) and ServerProcessor.has_signal("message_receive"):
		if ServerProcessor.message_receive.is_connected(_on_voice_lan_message):
			ServerProcessor.message_receive.disconnect(_on_voice_lan_message)


func _on_voice_server_sync_data(data: Dictionary) -> void:
	if not _booted or not (data is Dictionary):
		return
	if str(data.get("type", "")) != VOICE_TYPE:
		return
	if _voice_backend() != 1:
		return
	_voice_handle_packet(data)


func _on_voice_lan_message(data: Variant) -> void:
	if not _booted or not (data is Dictionary):
		return
	var packet: Dictionary = data
	if str(packet.get("type", "")) != VOICE_TYPE:
		return
	if _voice_backend() != 2:
		return
	if Local.is_hosting:
		# 房主：收到的只可能是某个客机发来的原始包。用真实发送者校正 speaker，再中继给其他人。
		var real := 0
		real = int(multiplayer.get_remote_sender_id())
		if real <= 0:
			real = int(packet.get("id", -1))
		if real <= 0 or real == int(Game.peer_id):
			return
		var forwarded: Dictionary = packet.duplicate()
		forwarded["s"] = real
		if not _voice_room_member(real):
			return
		_voice_handle_packet(forwarded)
		_voice_relay_packet(forwarded)
	else:
		_voice_handle_packet(packet)


func _voice_relay_packet(packet: Dictionary) -> void:
	if _voice_backend() != 2 or not Local.is_hosting:
		return
	if _room_sig.is_empty():
		return
	Net.send(packet.duplicate(), Net.SendMode.Broadcast, false, false)


## 0=None/离线 1=官方服务器(Client) 2=局域网(Local) 3=Steam
func _voice_backend() -> int:
	if not is_instance_valid(Net):
		return 0
	return int(Net.backend())


func _voice_backend_supported() -> bool:
	var b := _voice_backend()
	return b == 1 or b == 2


func _voice_room_signature() -> String:
	if not is_instance_valid(Game):
		return ""
	if not bool(Game.get("is_in_room")):
		return ""
	if not is_instance_valid(Net) or not Net.is_online():
		return ""
	var b := _voice_backend()
	if b == 0:
		return ""
	var rid := ""
	if b == 1:
		if is_instance_valid(Client):
			rid = str(Client.current_room_id)
	elif b == 2:
		if is_instance_valid(Local):
			rid = ""
	elif b == 3:
		if is_instance_valid(SteamClient):
			rid = str(SteamClient.current_lobby_id)
	var rname := ""
	var info = Game.get("current_room_info")
	if info is Dictionary:
		rname = str(info.get("id", info.get("room_id", ""))) + "|" + str(info.get("name", ""))
	return "%d|%s|%s" % [b, rid, rname]


func _voice_room_member(pid: int) -> bool:
	if pid == int(Game.peer_id):
		return true
	var names = Game.get("room_player_names")
	if names is Dictionary and names.has(pid):
		return true
	return false


func _voice_team_of(pid: int) -> int:
	var heroes = Game.get("room_heroes")
	if heroes is Dictionary:
		for gi in heroes:
			var slot = heroes[gi]
			if slot is Dictionary and int(slot.get("player_id", -1)) == pid:
				return int(slot.get("team", 0))
	return 0


func _voice_same_team(a: int, b: int) -> bool:
	if a == 0 or b == 0 or a == -1 or b == -1:
		return false
	var ta := _voice_team_of(a)
	var tb := _voice_team_of(b)
	return ta != 0 and ta == tb


func _voice_can_use() -> bool:
	return _booted and not _room_sig.is_empty() and _voice_backend_supported()


func _voice_process(_delta: float) -> void:
	_voice_update_room_state()
	_voice_update_buttons_layout()
	_voice_process_speakers()
	_voice_process_capture()


func _voice_update_room_state() -> void:
	var sig := _voice_room_signature()
	if sig == _room_sig:
		return
	var old_sig := _room_sig
	_room_sig = sig
	if sig.is_empty():
		if not old_sig.is_empty():
			_voice_on_leave_room()
		else:
			_mic_state = VOICE_STATE_OFF
			_listen_state = VOICE_STATE_OFF
	else:
		_voice_on_enter_room()


func _voice_on_enter_room() -> void:
	_mic_request_token += 1
	_mic_pending = false
	_voice_stop_capture()
	_voice_stop_all_speakers()
	_pcm_accum = PackedFloat32Array()
	_vad_active = false
	_vad_hangover = 0
	_vad_noise_floor = VOICE_VAD_NOISE_FLOOR_INIT
	if not _voice_backend_supported():
		# Steam 房间：保留按钮可见但标不支持；状态保持关，避免误采集
		_mic_state = VOICE_STATE_OFF
		_listen_state = VOICE_STATE_OFF
		_voice_refresh_buttons()
		return
	# 每次进入新房间：麦克风/收音器恢复成设置里的默认状态
	_mic_state = _voice_default_channel if _voice_mic_default_on else VOICE_STATE_OFF
	_listen_state = _voice_default_channel if _voice_listen_default_on else VOICE_STATE_OFF
	_voice_refresh_buttons()
	if _mic_state != VOICE_STATE_OFF:
		_voice_request_mic_on()


func _voice_on_leave_room() -> void:
	_mic_request_token += 1
	_mic_pending = false
	_mic_state = VOICE_STATE_OFF
	_listen_state = VOICE_STATE_OFF
	_voice_stop_capture()
	_voice_stop_all_speakers()
	_pcm_accum = PackedFloat32Array()
	_vad_active = false
	_vad_hangover = 0
	_voice_refresh_buttons()


func _voice_ensure_permission() -> bool:
	var mic = get_node_or_null("/root/Microphone")
	if mic != null and mic.has_method("ensure_permission"):
		var r = await mic.ensure_permission()
		return bool(r)
	# 旧版（无 Microphone helper）：桌面端本来不需要运行时权限；Android 旧版清单没声明权限，拿不到麦
	if OS.get_name() != "Android":
		return true
	return false


func _voice_request_mic_on() -> void:
	if _mic_state == VOICE_STATE_OFF or not _voice_backend_supported():
		return
	_mic_request_token += 1
	var token := _mic_request_token
	_mic_pending = true
	_voice_refresh_buttons()
	var ok: bool = await _voice_ensure_permission()
	if not _booted or token != _mic_request_token or _room_sig.is_empty() or _mic_state == VOICE_STATE_OFF:
		return
	_mic_pending = false
	if ok:
		_voice_start_capture()
	else:
		_mic_state = VOICE_STATE_OFF
		_voice_toast("未获得麦克风权限：可在 系统设置 → 应用 → 赛博排球 → 权限 中开启麦克风。需要赛博排球 v0.72.5 或更新版本。")
	_voice_refresh_buttons()


func _voice_on_mic_pressed() -> void:
	if _voice_has_open_modal():
		return
	if not _voice_can_use():
		return
	var prev := _mic_state
	var next_state := (prev + 1) % VOICE_STATE_COUNT
	if prev != VOICE_STATE_OFF and next_state != VOICE_STATE_OFF:
		# 开→换频道：不重启采集，下一包按新频道发送
		_mic_state = next_state
		_voice_refresh_buttons()
		return
	_mic_state = next_state
	if _mic_state == VOICE_STATE_OFF:
		_mic_request_token += 1
		_mic_pending = false
		_voice_stop_capture()
		_voice_refresh_buttons()
	else:
		_voice_request_mic_on()


func _voice_on_listen_pressed() -> void:
	if _voice_has_open_modal():
		return
	if not _voice_can_use():
		return
	_listen_state = (_listen_state + 1) % VOICE_STATE_COUNT
	_voice_stop_all_speakers()
	_voice_refresh_buttons()


func _voice_state_short(state: int) -> String:
	match state:
		VOICE_STATE_ALL:
			return "房间全员"
		VOICE_STATE_TEAM:
			return "仅队友"
		_:
			return "关"


func _voice_state_color(state: int) -> Color:
	match state:
		VOICE_STATE_ALL:
			return Color(0.55, 0.95, 0.66, 1.0)
		VOICE_STATE_TEAM:
			return Color(0.56, 0.82, 1.0, 1.0)
		_:
			return Color(0.86, 0.70, 0.70, 1.0)


func _voice_mic_tooltip() -> String:
	var s: String = "麦克风：%s。点击切换：房间全员 → 仅队友 → 关。\n开着时自动发送你的语音（不是按住说话）。" % _voice_state_short(_mic_state)
	if _mic_state == VOICE_STATE_ALL:
		s += "\n房间全员：同房间的人都能听到你（他们需开着收音器）。"
	elif _mic_state == VOICE_STATE_TEAM:
		s += "\n仅队友：队友能听到你；收音器设为房间全员的人也能听到队内频道。"
	if _voice_echo_filter:
		s += "\n回声过滤已开：听到别人说话时（及结束后约0.4秒）会自动停发你的麦克风，防外放回声；戴耳机可在 设置→显示 关闭。"
	return s


func _voice_listen_tooltip() -> String:
	var s: String = "收音器：%s。点击切换：房间全员 → 仅队友 → 关。\n" % _voice_state_short(_listen_state)
	if _listen_state == VOICE_STATE_ALL:
		s += "房间全员：能听到房间内所有人的发言，包括队内频道的发言。"
	elif _listen_state == VOICE_STATE_TEAM:
		s += "仅队友：只听到同队队友的发言。"
	else:
		s += "关：不接收任何人的语音。"
	return s


func _voice_refresh_buttons() -> void:
	if not is_instance_valid(_voice_btn_box):
		return
	var supported := _voice_backend_supported()
	if is_instance_valid(_voice_mic_btn):
		if not supported:
			_voice_mic_btn.text = "麦克风：不支持"
			_voice_mic_btn.disabled = true
			_voice_mic_btn.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 1.0))
			_voice_mic_btn.tooltip_text = "当前联机方式暂不支持语音（Steam 大厅 v1 不支持）；官方服务器/局域网房间可用。"
		else:
			_voice_mic_btn.disabled = false
			_voice_mic_btn.text = "麦克风：请求中…" if _mic_pending else ("麦克风：" + _voice_state_short(_mic_state))
			_voice_mic_btn.add_theme_color_override("font_color", _voice_state_color(_mic_state))
			_voice_mic_btn.tooltip_text = _voice_mic_tooltip()
	if is_instance_valid(_voice_listen_btn):
		if not supported:
			_voice_listen_btn.text = "收音器：不支持"
			_voice_listen_btn.disabled = true
			_voice_listen_btn.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 1.0))
			_voice_listen_btn.tooltip_text = "当前联机方式暂不支持语音（Steam 大厅 v1 不支持）；官方服务器/局域网房间可用。"
		else:
			_voice_listen_btn.disabled = false
			_voice_listen_btn.text = "收音器：" + _voice_state_short(_listen_state)
			_voice_listen_btn.add_theme_color_override("font_color", _voice_state_color(_listen_state))
			_voice_listen_btn.tooltip_text = _voice_listen_tooltip()


func _voice_get_fast_box() -> VBoxContainer:
	if not is_instance_valid(GameCanvs):
		return null
	var pm = GameCanvs.get("player_message")
	if pm == null or not is_instance_valid(pm):
		return null
	var fb = pm.get("fast_message_box")
	if fb is VBoxContainer:
		return fb
	var fallback = pm.get_node_or_null("%FastMessageBox")
	if fallback is VBoxContainer:
		return fallback
	return null


func _voice_ensure_buttons() -> void:
	var fb := _voice_get_fast_box()
	if fb == null or not is_instance_valid(fb):
		return
	var parent := fb.get_parent()
	if parent == null or not is_instance_valid(parent):
		return
	if is_instance_valid(_voice_btn_box) and _voice_btn_parent_id == parent.get_instance_id():
		return
	if is_instance_valid(_voice_btn_box):
		_voice_btn_box.queue_free()
	_voice_btn_box = VBoxContainer.new()
	_voice_btn_box.name = "BetterChat_VoiceButtons"
	_voice_btn_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_voice_btn_box.add_theme_constant_override("separation", 6)
	parent.add_child(_voice_btn_box)
	_voice_btn_parent_id = parent.get_instance_id()
	_voice_mic_btn = Button.new()
	_voice_mic_btn.name = "BetterChatVoiceMicButton"
	_voice_mic_btn.focus_mode = Control.FOCUS_NONE
	_voice_mic_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_voice_mic_btn.custom_minimum_size = Vector2(VOICE_BTN_WIDTH, VOICE_BTN_HEIGHT)
	_voice_mic_btn.add_theme_font_size_override("font_size", 14)
	_voice_mic_btn.pressed.connect(_voice_on_mic_pressed)
	_voice_btn_box.add_child(_voice_mic_btn)
	_voice_listen_btn = Button.new()
	_voice_listen_btn.name = "BetterChatVoiceListenButton"
	_voice_listen_btn.focus_mode = Control.FOCUS_NONE
	_voice_listen_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_voice_listen_btn.custom_minimum_size = Vector2(VOICE_BTN_WIDTH, VOICE_BTN_HEIGHT)
	_voice_listen_btn.add_theme_font_size_override("font_size", 14)
	_voice_listen_btn.pressed.connect(_voice_on_listen_pressed)
	_voice_btn_box.add_child(_voice_listen_btn)
	_voice_refresh_buttons()


func _voice_has_open_modal() -> bool:
	# 0.73.0 的模态有两类：
	#  1) ShowMessage mouse=true / UpdatePanel：在 message_control 注册 cv_modal_overlay 并把
	#     message_control.mouse_filter 设为 STOP；语音按钮是同父级兄弟且可能在弹窗矩形外，需隐藏。
	#  2) 新增 MatchSettingPanel（练习/开局界面的比赛设置）：z_index=80 的满屏 Control，不走
	#     message_control 的模态组；同样视为模态，避免语音按钮显示在设置面板后方或继续响应。
	if not is_instance_valid(_voice_btn_box):
		return false
	for n in GameCanvs.find_children("MatchSettingPanel", "Control", true, false):
		if n is Control:
			var panel_ctl := n as Control
			if not panel_ctl.is_queued_for_deletion() and panel_ctl.visible and panel_ctl.is_visible_in_tree():
				return true
	var p := _voice_btn_box.get_parent()
	if p == null or not is_instance_valid(p) or not (p is Control):
		return false
	if (p as Control).mouse_filter != Control.MOUSE_FILTER_STOP:
		return false
	for c in p.get_children():
		if c == _voice_btn_box or not (c is Control):
			continue
		var ctl := c as Control
		if ctl.is_queued_for_deletion() or not ctl.visible or not ctl.is_visible_in_tree():
			continue
		if ctl.is_in_group("cv_modal_overlay"):
			return true
	return false


func _voice_update_buttons_layout() -> void:
	if not is_instance_valid(_voice_btn_box):
		_voice_ensure_buttons()
	if _room_sig.is_empty():
		if is_instance_valid(_voice_btn_box):
			_voice_btn_box.visible = false
		return
	if not is_instance_valid(_voice_btn_box):
		return
	var fb := _voice_get_fast_box()
	if fb == null or not is_instance_valid(fb) or not fb.is_visible_in_tree():
		_voice_btn_box.visible = false
		return
	if _voice_has_open_modal():
		_voice_btn_box.visible = false
		return
	_voice_btn_box.visible = true
	# 紧贴快捷发言栏右侧，和它顶部对齐；若超出屏幕则夹回可见范围
	var fb_pos := fb.position
	var fb_size := fb.get_combined_minimum_size()
	# BetterQuickChat 可能把快捷发言排成多列/横排，以它的实际矩形为准
	if fb.size.x > 1.0:
		fb_size.x = maxf(fb_size.x, fb.size.x)
	if fb.size.y > 1.0:
		fb_size.y = maxf(fb_size.y, fb.size.y)
	var vb_min := _voice_btn_box.get_combined_minimum_size()
	var px := fb_pos.x + fb_size.x + 8.0
	var py := fb_pos.y
	var parent_ctl := fb.get_parent() as Control
	if parent_ctl != null and parent_ctl.size.x > 1.0:
		px = clampf(px, 0.0, maxf(0.0, parent_ctl.size.x - vb_min.x - 4.0))
	_voice_btn_box.position = Vector2(px, py)


# ---------------------------- 采集与发送 ----------------------------

func _voice_ensure_audio_buses() -> bool:
	if _voice_backend() == 3:
		return false
	# 游戏工程没有开启 audio/driver/enable_input；运行时打开引擎输入，否则 AudioStreamMicrophone 采不到数据
	if not _voice_input_enabled:
		_voice_prev_enable_input = bool(ProjectSettings.get_setting("audio/driver/enable_input"))
		if not _voice_prev_enable_input:
			ProjectSettings.set_setting("audio/driver/enable_input", true)
		if AudioServer.has_method("set_input_device_active"):
			AudioServer.set_input_device_active(true)
		_voice_input_enabled = true
	# 采集总线：必须「只听不出」（采集照常、绝不进耳机）。两条都设，而且**每次都重新断言**：
	#   * AudioServer.set_bus_send(ci, "") 在 Godot 4.6 实测**并不能断开输出**：get_bus_send 读回空串，
	#     但麦克风声音仍会进 Master → 耳机（戴耳机也会听到自己说话/回音，1.2.1 回声的根因）。
	#   * AudioServer.set_bus_mute(ci, true) 才真正挡住输出；挂在这条总线上的 AudioEffectCapture
	#     仍能拿到完整原始波形（真麦克风/真实音频驱动实测采集 RMS 0.3183 不变）。
	# 断言放在 if 外面：每次进入房间/新建播放器/换音频设备都会重新纠正，其他 Mod 改过也能恢复。
	var ci := AudioServer.get_bus_index("BetterChatCapture")
	if ci == -1:
		AudioServer.add_bus()
		ci = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(ci, "BetterChatCapture")
	AudioServer.set_bus_send(ci, "")
	AudioServer.set_bus_mute(ci, true)
	AudioServer.set_bus_volume_db(ci, 0.0)
	_voice_capture_bus = ci
	var cap: AudioEffectCapture = null
	for i in AudioServer.get_bus_effect_count(ci):
		var eff = AudioServer.get_bus_effect(ci, i)
		if eff is AudioEffectCapture:
			cap = eff
			break
	if cap == null:
		cap = AudioEffectCapture.new()
		cap.buffer_length = 0.25
		AudioServer.add_bus_effect(ci, cap)
	_capture_effect = cap
	# 播放总线：反过来，必须送 Master 且不静音，否则听不到别人说话；每次也重新断言。
	var pi := AudioServer.get_bus_index("BetterChatPlayback")
	if pi == -1:
		AudioServer.add_bus()
		pi = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(pi, "BetterChatPlayback")
	AudioServer.set_bus_send(pi, "Master")
	AudioServer.set_bus_mute(pi, false)
	AudioServer.set_bus_volume_db(pi, 0.0)
	_voice_playback_bus = pi
	return _capture_effect != null and is_instance_valid(_capture_effect)


func _voice_reset_capture_rate() -> void:
	_voice_capture_rate_est = 0.0
	_voice_capture_warm_t0_us = 0
	_voice_capture_measure_t0_us = 0
	_voice_capture_measure_frames = 0
	_voice_capture_warm_frames = PackedVector2Array()


func _voice_start_capture() -> void:
	if _voice_codec == null or _mic_state == VOICE_STATE_OFF or not _voice_backend_supported():
		return
	if not _voice_ensure_audio_buses():
		return
	if not is_instance_valid(_mic_player):
		_mic_player = AudioStreamPlayer.new()
		_mic_player.name = "BetterChatVoiceMic"
		_mic_player.stream = AudioStreamMicrophone.new()
		_mic_player.bus = "BetterChatCapture"
		_mic_player.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_mic_player)
	_mic_player.bus = "BetterChatCapture"
	if AudioServer.has_method("set_input_device_active"):
		AudioServer.set_input_device_active(true)
	_capture_effect.clear_buffer()
	_voice_reset_capture_rate()
	_voice_codec.reset_all()
	_pcm_accum = PackedFloat32Array()
	_vad_active = false
	_vad_hangover = 0
	_vad_noise_floor = VOICE_VAD_NOISE_FLOOR_INIT
	_mic_player.play()


func _voice_stop_capture() -> void:
	if _mic_player != null and is_instance_valid(_mic_player):
		_mic_player.stop()
	_voice_last_tx_us = 0
	if AudioServer.has_method("set_input_device_active"):
		AudioServer.set_input_device_active(false)
	if _capture_effect != null and is_instance_valid(_capture_effect):
		_capture_effect.clear_buffer()
	_voice_reset_capture_rate()
	_pcm_accum = PackedFloat32Array()


func _voice_process_capture() -> void:
	if _mic_state == VOICE_STATE_OFF or _mic_pending or _room_sig.is_empty():
		return
	if not _voice_backend_supported() or _voice_codec == null:
		return
	if _capture_effect == null or not is_instance_valid(_capture_effect):
		return
	if not is_instance_valid(_mic_player) or not _mic_player.playing:
		return
	var avail: int = _capture_effect.get_frames_available()
	if avail <= 0:
		return
	var frames: PackedVector2Array = _capture_effect.get_buffer(avail)
	if frames.is_empty():
		return
	var now_us: int = Time.get_ticks_usec()
	var samples: PackedFloat32Array = PackedFloat32Array()
	# 关键修复：不能拿 AudioServer.get_mix_rate() 当采集实际帧率。
	# 游戏 0.72.6 WASAPI 实测 get_mix_rate()/get_input_mix_rate() 都是 48000，但 AudioStreamMicrophone+AudioEffectCapture
	# 每帧实际给约 190000 帧/秒；按 48000 做重采样会把语音发成约 4 倍速（对方听到的就是又尖又快的“嘀嘀嘀”电流/机器人声）。
	# 这里先缓存启动后约 0.4 秒的真实采集帧，按“帧数 / 真实时间”测出本机实际帧率，再用它重采样；之后一直沿用。
	if _voice_capture_rate_est <= 0.0:
		if _voice_capture_warm_t0_us == 0:
			_voice_capture_warm_t0_us = now_us
		_voice_capture_warm_frames.append_array(frames)
		if _voice_capture_measure_t0_us == 0:
			if now_us - _voice_capture_warm_t0_us >= VOICE_CAPTURE_WARMUP_SKIP_US:
				_voice_capture_measure_t0_us = now_us
				_voice_capture_measure_frames = frames.size()
			return
		_voice_capture_measure_frames += frames.size()
		var measure_us: int = now_us - _voice_capture_measure_t0_us
		if measure_us < VOICE_CAPTURE_WARMUP_MEASURE_US:
			return
		var measured: float = float(_voice_capture_measure_frames) / (float(measure_us) / 1000000.0)
		_voice_capture_rate_est = clampf(measured, 8000.0, 384000.0)
		print(MOD_TAG, " 语音采集实测帧率 ", int(round(_voice_capture_rate_est)), " 帧/秒（引擎报告 ", int(round(AudioServer.get_mix_rate())), " 帧/秒）")
		samples = _voice_codec.append_capture(_voice_capture_warm_frames, _voice_capture_rate_est)
		_voice_capture_warm_frames = PackedVector2Array()
	else:
		samples = _voice_codec.append_capture(frames, _voice_capture_rate_est)
	if samples.is_empty():
		return
	_pcm_accum.append_array(samples)
	while _pcm_accum.size() >= VOICE_SAMPLES_PER_PACKET:
		var chunk: PackedFloat32Array = _pcm_accum.slice(0, VOICE_SAMPLES_PER_PACKET)
		_pcm_accum = _pcm_accum.slice(VOICE_SAMPLES_PER_PACKET)
		_voice_send_chunk(chunk)


func _voice_send_chunk(chunk: PackedFloat32Array) -> void:
	if _mic_state == VOICE_STATE_OFF or _room_sig.is_empty() or not _voice_backend_supported():
		return
	if _voice_codec == null:
		return
	var packet := _voice_build_packet(chunk)
	if packet.is_empty():
		return
	_voice_last_tx_us = Time.get_ticks_usec()
	_voice_seq = (_voice_seq + 1) & 0xFFFF
	Net.send(packet, Net.SendMode.Broadcast, false, false)


## 根据当前麦克风状态构造一包；静音/门限未过返回 {}。
func _voice_build_packet(chunk: PackedFloat32Array) -> Dictionary:
	if _voice_codec == null or chunk.size() != VOICE_SAMPLES_PER_PACKET:
		return {}
	# 回声过滤（外放防回授）：远端语音正在播放/刚播完约 0.35s 内，不发送本机采集到的声音，
	# 否则麦克风会把扬声器里的对方语音（以及回灌回来的自己声音）再发回去形成回声。
	if _voice_echo_filter and Time.get_ticks_usec() < _voice_echo_guard_until_us:
		_vad_active = false
		_vad_hangover = 0
		return {}
	# 能量门限（自动开麦模式下的静音省流）：安静/底噪时不发包，不占网络/不占对端 CPU。
	# 1.2.3：旧门限 0.0035 低于实测环境底噪（空房间约 0.009–0.021），开麦会一直发噪声，
	# 既浪费流量又会和回声过滤互相锁死；现在抬高门限并让底噪在非语音能量下持续学习。
	var energy := 0.0
	for i in chunk.size():
		energy += chunk[i] * chunk[i]
	energy = sqrt(energy / float(chunk.size()))
	var threshold: float = maxf(VOICE_VAD_MIN_THRESHOLD, _vad_noise_floor * VOICE_VAD_NOISE_MULT)
	if energy >= threshold:
		_vad_active = true
		_vad_hangover = VOICE_VAD_HANGOVER_PACKETS
	elif _vad_hangover > 0:
		_vad_hangover -= 1
	else:
		_vad_active = false
	# 噪声底噪学习：只有“未激活”或“中等能量（不是明显大声说话）”才更新，避免把正常说话学成底噪。
	if not _vad_active or energy < 0.04:
		_vad_noise_floor = lerpf(_vad_noise_floor, clampf(energy, 0.0, 0.03), 0.08 if _vad_active else 0.12)
	if not _vad_active:
		return {}
	# 麦克风音量（0–200%）：在 VAD 判定之后只放大/缩小要编码的语音，不影响门限灵敏度；
	# 0% 等于不发语音。增益在本地编码前应用，只改变发给别人的音量。
	var gain: float = _voice_mic_volume
	if gain <= 0.0001:
		return {}
	var out_chunk: PackedFloat32Array = chunk
	if absf(gain - 1.0) > 0.001:
		out_chunk = PackedFloat32Array()
		out_chunk.resize(chunk.size())
		for i in chunk.size():
			out_chunk[i] = clampf(chunk[i] * gain, -1.0, 1.0)
	var pcm: PackedInt32Array = _voice_codec.floats_to_pcm16(out_chunk)
	var payload: PackedByteArray = _voice_codec.encode_packet(pcm)
	var scope := VOICE_SCOPE_ALL if _mic_state == VOICE_STATE_ALL else VOICE_SCOPE_TEAM
	return {
		"type": VOICE_TYPE,
		"v": VOICE_PROTO,
		"s": int(Game.peer_id),
		"q": _voice_seq & 0xFFFF,
		"c": scope,
		"d": payload,
	}


# ---------------------------- 接收、抖动缓冲与播放 ----------------------------

func _voice_handle_packet(packet: Dictionary) -> void:
	if not _booted or _room_sig.is_empty():
		return
	if not _voice_backend_supported() or _listen_state == VOICE_STATE_OFF:
		return
	if _voice_codec == null:
		return
	# 1.2.3：不再在接收侧按“自己刚发过语音”丢弃远端包。
	# 旧逻辑在双方都开麦时会互相丢包锁死：两边都在发→两边都收不到对方→收音器像坏了、只能听见自己/一片静音。
	# 回声过滤只保留发送侧：听到别人语音（播放）期间暂停自己的麦克风，避免外放声学回授。
	if str(packet.get("type", "")) != VOICE_TYPE:
		return
	var ver = packet.get("v", 0)
	if int(ver) != VOICE_PROTO:
		return
	var s_raw = packet.get("s", -1)
	var speaker: int = int(s_raw)
	if speaker <= 0 and speaker != int(Game.peer_id):
		# Steam/部分平台 peer id 可能为负数/0？这里要求有效 id
		if speaker == -1 or speaker == 0:
			return
	if speaker == int(Game.peer_id):
		return
	if not _voice_room_member(speaker):
		return
	var scope: int = int(packet.get("c", -1))
	if scope != VOICE_SCOPE_ALL and scope != VOICE_SCOPE_TEAM:
		return
	# 收音器过滤：
	#   房间全员 = 接收房间内所有人的发言（包括仅队友/队内频道的发言）
	#   仅队友   = 只接收同队队友的发言（无论对方麦克风选的是全员还是仅队友）
	if _listen_state == VOICE_STATE_TEAM:
		if not _voice_same_team(speaker, int(Game.peer_id)):
			return
	var raw = packet.get("d")
	if not (raw is PackedByteArray):
		return
	var samples: PackedFloat32Array = _voice_codec.decode_packet(raw)
	if samples.is_empty():
		return
	_voice_push_speaker(speaker, samples, int(packet.get("q", 0)))


func _voice_push_speaker(speaker: int, samples: PackedFloat32Array, seq: int) -> void:
	var st = _speakers.get(speaker)
	if st == null:
		st = _voice_create_speaker(speaker)
		if st == null:
			return
		_speakers[speaker] = st
	var now_us: int = Time.get_ticks_usec()
	st["last_rx_us"] = now_us
	# 只有收音器实际有声（音量>0）时才需要发送侧回声保护。收音器 0% 时远端帧全为静音，
	# 不会再产生声学回授；若仍设 guard，会在别人说话时无故把本机麦克风压掉约 0.35s。
	if _voice_radio_volume > 0.0001:
		_voice_echo_guard_until_us = maxi(_voice_echo_guard_until_us, now_us + VOICE_ECHO_GUARD_US)
	seq = seq & 0xFFFF
	var next_seq: int = int(st["next_seq"])
	if next_seq == -1:
		next_seq = seq
		st["next_seq"] = next_seq
	var pending: Dictionary = st["pending"]
	if seq == next_seq:
		_voice_append_pcm(st, samples)
		next_seq = (next_seq + 1) & 0xFFFF
		while pending.has(next_seq):
			var ps = pending[next_seq]
			pending.erase(next_seq)
			_voice_append_pcm(st, ps)
			next_seq = (next_seq + 1) & 0xFFFF
		st["next_seq"] = next_seq
		# 连续补齐后若仍留下新的不连续未来包，保留/启动等待计时；否则清空缺口计时。
		if pending.is_empty():
			st["gap_since_us"] = 0
		elif int(st["gap_since_us"]) == 0:
			st["gap_since_us"] = now_us
	else:
		var ahead: int = (seq - next_seq) & 0xFFFF
		if ahead >= 0x8000:
			# 迟到/重复的旧包（序号落在 next_seq 之后）：直接丢弃；不能进 pending，
			# 更不能在跳缺口时把 next_seq 回退去重播已经播过的音频。
			pass
		elif pending.size() < 8:
			pending[seq] = samples
			if int(st["gap_since_us"]) == 0:
				st["gap_since_us"] = now_us
			# 丢包/乱序：等约 80ms 或积到 4 个未来包就跳过缺口。
			# 80ms 超时亦由 _voice_process_speakers 每帧检查，不再依赖“之后必须再有新包”。
			if now_us - int(st["gap_since_us"]) > VOICE_GAP_TIMEOUT_US or pending.size() >= 4:
				_voice_skip_gap(st)
		else:
			_voice_skip_gap(st)
	# 防止缓冲越积越多：超过 0.6s 丢弃最旧的，保持低延迟
	var fifo: PackedFloat32Array = st["fifo"]
	if fifo.size() > VOICE_MAX_FIFO_SAMPLES:
		st["fifo"] = fifo.slice(fifo.size() - VOICE_MAX_FIFO_SAMPLES)


func _voice_skip_gap(st: Dictionary) -> void:
	var pending: Dictionary = st["pending"]
	if pending.is_empty():
		st["gap_since_us"] = 0
		return
	# 找序号最接近当前 next_seq 的待播包（模 65536 环绕）
	var next_seq: int = int(st["next_seq"])
	var best_key: int = -1
	var best_dist: int = 1 << 30
	for k in pending.keys():
		var dist: int = (int(k) - next_seq) & 0xFFFF
		if dist == 0 or dist >= 0x8000:
			continue
		if dist < best_dist:
			best_dist = dist
			best_key = int(k)
	if best_key == -1:
		# 只剩陈旧/重复包：清空，绝不回退 next_seq。
		pending.clear()
		st["gap_since_us"] = 0
		return
	st["next_seq"] = best_key
	while pending.has(int(st["next_seq"])):
		var ps = pending[int(st["next_seq"])]
		pending.erase(int(st["next_seq"]))
		_voice_append_pcm(st, ps)
		st["next_seq"] = (int(st["next_seq"]) + 1) & 0xFFFF
	# 丢掉落在新播放位置之后的陈旧/重复包；若还剩不连续的未来包，重新计等待时间。
	for k in pending.keys():
		var d: int = (int(k) - int(st["next_seq"])) & 0xFFFF
		if d == 0 or d >= 0x8000:
			pending.erase(k)
	st["gap_since_us"] = 0 if pending.is_empty() else Time.get_ticks_usec()


func _voice_append_pcm(st: Dictionary, samples: PackedFloat32Array) -> void:
	var fifo: PackedFloat32Array = st["fifo"]
	fifo.append_array(samples)
	st["fifo"] = fifo


func _voice_create_speaker(speaker: int) -> Variant:
	if _voice_backend() == 3:
		return null
	if not _voice_ensure_audio_buses():
		return null
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(VOICE_SAMPLE_RATE)
	gen.buffer_length = 0.2
	var player := AudioStreamPlayer.new()
	player.name = "BetterChatVoice_%s" % str(speaker)
	player.stream = gen
	player.bus = "BetterChatPlayback"
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.volume_db = 0.0
	add_child(player)
	player.play()
	var pb = player.get_stream_playback()
	if pb == null or not (pb is AudioStreamGeneratorPlayback):
		player.queue_free()
		return null
	var now_us: int = Time.get_ticks_usec()
	return {
		"speaker": speaker,
		"player": player,
		"playback": pb,
		"fifo": PackedFloat32Array(),
		"pending": {},
		"next_seq": -1,
		"last_rx_us": now_us,
		"next_push_us": now_us,
		"gap_since_us": 0,
	}


func _voice_process_speakers() -> void:
	if _speakers.is_empty():
		return
	var now_us: int = Time.get_ticks_usec()
	var chunk_frames: int = int(VOICE_SAMPLE_RATE * 0.02)   # 20ms = 160 frames
	var chunk_step_us: int = int(float(chunk_frames) / float(VOICE_SAMPLE_RATE) * 1000000.0)
	for speaker in _speakers.keys():
		var st = _speakers[speaker]
		var player = st.get("player")
		if player == null or not is_instance_valid(player):
			_speakers.erase(speaker)
			continue
		if now_us - int(st["last_rx_us"]) > VOICE_SPEAKER_TIMEOUT_US:
			_voice_drop_speaker(speaker)
			continue
		var pb = st.get("playback")
		if pb == null or not is_instance_valid(pb):
			_voice_drop_speaker(speaker)
			continue
		# 缺口超时不能只在收到下一个包时检查：否则说完了只差/乱序的末尾 1~3 个包会一直滞留在
		# pending 里，直到 3 秒超时整段说话人被丢弃。这里每帧按真实时间检查并补齐。
		if not (st["pending"] as Dictionary).is_empty():
			var gap_since: int = int(st["gap_since_us"])
			if gap_since == 0:
				st["gap_since_us"] = now_us
			elif now_us - gap_since > VOICE_GAP_TIMEOUT_US:
				_voice_skip_gap(st)
		var next_push: int = int(st["next_push_us"])
		if now_us - next_push > 250000:
			next_push = now_us
		var guard := 0
		while now_us >= next_push and guard < 10:
			guard += 1
			var avail: int = 0
			if pb.has_method("get_frames_available"):
				avail = int(pb.get_frames_available())
			if avail > 0:
				var n: int = mini(chunk_frames, avail)
				var frames := PackedVector2Array()
				frames.resize(n)
				var fifo: PackedFloat32Array = st["fifo"]
				var have: int = mini(n, fifo.size())
				for i in have:
					var v: float = clampf(fifo[i] * _voice_radio_volume, -1.0, 1.0)
					frames[i] = Vector2(v, v)
				for i in range(have, n):
					frames[i] = Vector2.ZERO
				if have > 0:
					st["fifo"] = fifo.slice(have)
					if _voice_radio_volume > 0.0001:
						_voice_echo_guard_until_us = maxi(_voice_echo_guard_until_us, now_us + VOICE_ECHO_GUARD_US)
				if pb.has_method("push_buffer"):
					pb.push_buffer(frames)
			next_push += chunk_step_us
		st["next_push_us"] = next_push


func _voice_drop_speaker(speaker: int) -> void:
	var st = _speakers.get(speaker)
	if st == null:
		return
	var player = st.get("player")
	if player != null and is_instance_valid(player):
		player.stop()
		player.queue_free()
	_speakers.erase(speaker)


func _voice_stop_all_speakers() -> void:
	for speaker in _speakers.keys():
		_voice_drop_speaker(speaker)
	_speakers.clear()
	_voice_echo_guard_until_us = 0


func _voice_cleanup_audio() -> void:
	_voice_stop_all_speakers()
	_voice_stop_capture()
	if _mic_player != null and is_instance_valid(_mic_player):
		_mic_player.queue_free()
	_mic_player = null
	_capture_effect = null
	if _voice_input_enabled:
		_voice_input_enabled = false
		ProjectSettings.set_setting("audio/driver/enable_input", _voice_prev_enable_input)
	for nm in ["BetterChatPlayback", "BetterChatCapture"]:
		var idx: int = AudioServer.get_bus_index(nm)
		if idx >= 0:
			AudioServer.remove_bus(idx)
	_voice_capture_bus = -1
	_voice_playback_bus = -1


func _voice_shutdown() -> void:
	_mic_request_token += 1
	_mic_pending = false
	_voice_disconnect_transport()
	_voice_cleanup_audio()
	_mic_state = VOICE_STATE_OFF
	_listen_state = VOICE_STATE_OFF
	_room_sig = ""
	_voice_seq = 0
	_pcm_accum = PackedFloat32Array()
	_vad_active = false
	_vad_hangover = 0
	_vad_noise_floor = VOICE_VAD_NOISE_FLOOR_INIT
	_voice_echo_guard_until_us = 0
	_voice_last_tx_us = 0
	if is_instance_valid(_voice_btn_box):
		_voice_btn_box.queue_free()
	_voice_btn_box = null
	_voice_mic_btn = null
	_voice_listen_btn = null
	_voice_btn_parent_id = 0
	_voice_codec = null


func _voice_toast(text: String) -> void:
	push_warning(MOD_TAG + " " + text)
	# ShowMessage 是 class_name（非 autoload）：直接调静态方法
	if is_inside_tree() and is_instance_valid(Game) and Game.get("message_control") != null:
		ShowMessage.show_message(text, "Normal", Color(0.34, 0.22, 0.12))
