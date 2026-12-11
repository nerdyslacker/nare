package selection

import "core:unicode"
import vt "../vt"

MULTI_CLICK_MS :: 350
MULTI_CLICK_PIXELS :: 4
WORD_CHARACTERS :: "@-./_~?&=%+#"

State :: struct {
	anchor: vt.Cursor,
	focus: vt.Cursor,
	press: vt.Cursor,
	active: bool,
	dragging: bool,
	dragged: bool,
	click_count: int,
	click_timestamp: u64,
	click_x, click_y: int,
}

begin :: proc(state: ^State, screen: ^vt.Screen, position: vt.Cursor, activate: bool = true) {
	normalized := vt.screen_position(screen, position.row, position.column)
	state.anchor = normalized
	state.focus = normalized
	state.press = normalized
	state.active = activate
	state.dragging = true
	state.dragged = false
}

begin_click :: proc(state: ^State, screen: ^vt.Screen, position: vt.Cursor, timestamp: u64, x, y: int, activate: bool = true) {
	repeated := timestamp > 0 && state.click_timestamp > 0 &&
		timestamp >= state.click_timestamp && timestamp-state.click_timestamp <= MULTI_CLICK_MS &&
		abs(x-state.click_x) <= MULTI_CLICK_PIXELS && abs(y-state.click_y) <= MULTI_CLICK_PIXELS
	state.click_count = min(state.click_count+1, 3) if repeated else 1
	state.click_timestamp = timestamp
	state.click_x, state.click_y = x, y
	state.dragged = false
	switch state.click_count {
	case 2: select_word(state, screen, position)
	case 3: select_line(state, screen, position)
	case: begin(state, screen, position, activate)
	}
}

select_word :: proc(state: ^State, screen: ^vt.Screen, position: vt.Cursor) {
	normalized := vt.screen_position(screen, position.row, position.column)
	class := word_class(screen, normalized.row, normalized.column)
	start := normalized.column
	for start > 0 && word_class(screen, normalized.row, start-1) == class do start -= 1
	end := normalized.column
	for end < screen.columns-1 && word_class(screen, normalized.row, end+1) == class do end += 1
	state.anchor = vt.screen_position(screen, normalized.row, start)
	state.focus = vt.screen_position(screen, normalized.row, end)
	state.press = normalized
	state.active = true
	state.dragging = true
	state.dragged = false
}

select_line :: proc(state: ^State, screen: ^vt.Screen, position: vt.Cursor) {
	normalized := vt.screen_position(screen, position.row, position.column)
	cells := screen.cells[normalized.row*screen.columns:(normalized.row+1)*screen.columns]
	length := vt.row_content_length(cells)
	state.anchor = vt.screen_position(screen, normalized.row, 0)
	state.focus = vt.screen_position(screen, normalized.row, max(0, length-1))
	state.press = normalized
	state.active = length > 0
	state.dragging = true
	state.dragged = false
}

word_class :: proc(screen: ^vt.Screen, row, column: int) -> int {
	cell := vt.cell_at(screen, row, column)
	if cell.continuation && column > 0 do cell = vt.cell_at(screen, row, column-1)
	if cell.codepoint == ' ' && cell.combining_count == 0 do return 0
	if unicode.is_alpha(cell.codepoint) || unicode.is_number(cell.codepoint) do return 1
	for character in WORD_CHARACTERS do if cell.codepoint == character do return 1
	return 2
}

update :: proc(state: ^State, screen: ^vt.Screen, position: vt.Cursor) {
	if !state.dragging do return
	normalized := vt.screen_position(screen, position.row, position.column)
	if state.click_count >= 2 && !state.dragged && normalized == state.press do return
	if normalized != state.anchor do state.active = true
	state.focus = normalized
	state.dragged = true
}

finish :: proc(state: ^State, screen: ^vt.Screen, position: vt.Cursor) {
	if state.click_count < 2 || vt.screen_position(screen, position.row, position.column) != state.press {
		update(state, screen, position)
	}
	state.dragging = false
}

scroll :: proc(state: ^State, rows: int) {
	if !state.active && !state.dragging do return
	state.anchor.row += rows
	state.focus.row += rows
}

clear :: proc(state: ^State) {
	state.anchor = {}
	state.focus = {}
	state.press = {}
	state.active = false
	state.dragging = false
	state.dragged = false
}

contains :: proc(state: ^State, screen: ^vt.Screen, row, column: int) -> bool {
	if state == nil || !state.active do return false
	position := vt.screen_position(screen, row, column)
	first, last := bounds(state)
	return !vt.cursor_after(first, position) && !vt.cursor_after(position, last) && vt.screen_cell_selectable(screen, row, column)
}

bounds :: proc(state: ^State) -> (first, last: vt.Cursor) {
	first, last = state.anchor, state.focus
	if vt.cursor_after(first, last) do first, last = last, first
	return
}

text :: proc(state: ^State, screen: ^vt.Screen) -> string {
	if state == nil || !state.active do return ""
	return vt.screen_extract(screen, state.anchor, state.focus)
}
