extends "res://addons/gut/test.gd"

const REGULAR_FONT: FontVariation = preload("res://assets/fonts/noto_sans_sc_regular.tres")


func test_regular_font_selects_actual_weight_400_in_text_server() -> void:
	var server: TextServer = TextServerManager.get_primary_interface()
	var rid: RID = REGULAR_FONT.get_rids()[0]
	var coordinates: Dictionary = server.font_get_variation_coordinates(rid)
	var weight_tag: int = server.name_to_tag("wght")
	assert_true(coordinates.has(weight_tag), "The renderer must select the weight variation")
	assert_eq(float(coordinates.get(weight_tag, -1.0)), 400.0)


func test_game_font_contains_required_chinese_and_latin_glyphs() -> void:
	for codepoint: int in [
		0x6f6e, 0x75d5, 0x5b64, 0x5c9b, 0x751f, 0x5b58, 0x5f00, 0x59cb, 0x41, 0x39
	]:
		assert_true(REGULAR_FONT.has_char(codepoint), "Missing glyph " + str(codepoint))
