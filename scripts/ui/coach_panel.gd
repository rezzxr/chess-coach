class_name CoachPanel
extends VBoxContainer
## Слова тренера: заголовок, текст, пункты и кнопки действий. Что показывать, решает MainScreen.

signal action_pressed(id: StringName)
signal point_pressed(insight: Insight)

@onready var _scroll: ScrollContainer = $Scroll
@onready var _content: VBoxContainer = $Scroll/Content
@onready var _actions: HFlowContainer = $Actions


func begin() -> void:
	for child: Node in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	for child: Node in _actions.get_children():
		_actions.remove_child(child)
		child.queue_free()
	_actions.visible = false
	_scroll.scroll_vertical = 0


func add_heading(text: String, color: Color = Palette.TEXT, side_text: String = "", side_hint: String = "") -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var title: Label = make_label(text, &"TitleLabel")
	title.add_theme_color_override("font_color", color)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(title)
	if side_text != "":
		var side: Label = make_label(side_text, &"HeadingLabel")
		side.tooltip_text = side_hint
		side.mouse_filter = Control.MOUSE_FILTER_STOP
		side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(side)
	_content.add_child(row)


func add_subheading(text: String, color: Color = Palette.TEXT) -> void:
	var line: Label = make_label(text, &"HeadingLabel")
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_color_override("font_color", color)
	_content.add_child(line)


func add_caption(text: String) -> void:
	var line: Label = make_label(text, &"MutedLabel")
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(line)


func add_text(text: String, muted: bool = false) -> void:
	if text == "":
		return
	var line: RichTextLabel = RichTextLabel.new()
	line.fit_content = true
	line.scroll_active = false
	line.selection_enabled = true
	line.text = text
	if muted:
		line.add_theme_color_override("default_color", Palette.MUTED)
	_content.add_child(line)


func add_gap(height: float = 6.0) -> void:
	var gap: Control = Control.new()
	gap.custom_minimum_size.y = height
	_content.add_child(gap)


## Пункт с заголовком. Если есть поля или стрелки, наведение покажет их на доске.
func add_point(insight: Insight, link_text: String = "") -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var head: HBoxContainer = HBoxContainer.new()
	var title: Label = make_label(insight.title, &"HeadingLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(title)
	if link_text != "":
		var link: Button = Button.new()
		link.text = link_text
		link.theme_type_variation = &"LinkButtonFlat"
		link.pressed.connect(point_pressed.emit.bind(insight))
		head.add_child(link)
	box.add_child(head)
	var body: RichTextLabel = RichTextLabel.new()
	body.fit_content = true
	body.scroll_active = false
	body.text = insight.text
	box.add_child(body)
	_content.add_child(box)


func add_counts(counts: Dictionary[int, int]) -> void:
	var flow: HFlowContainer = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 18)
	flow.add_theme_constant_override("v_separation", 4)
	for category: int in RezzxrCoach.TITLES.size():
		if not counts.has(category):
			continue
		var item: Label = make_label("%s: %d" % [RezzxrCoach.TITLES[category], counts[category]], &"")
		item.add_theme_color_override("font_color", Palette.CATEGORIES[category])
		flow.add_child(item)
	_content.add_child(flow)


func add_action(id: StringName, text: String, primary: bool = false) -> void:
	var button: Button = Button.new()
	button.text = text
	if primary:
		button.theme_type_variation = &"PrimaryButton"
	button.pressed.connect(action_pressed.emit.bind(id))
	_actions.add_child(button)
	_actions.visible = true


static func make_label(text: String, variation: StringName) -> Label:
	var line: Label = Label.new()
	line.text = text
	if variation != &"":
		line.theme_type_variation = variation
	return line
