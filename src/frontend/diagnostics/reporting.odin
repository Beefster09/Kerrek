package diagnostics

import "base:intrinsics"
import "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import "core:terminal"
import "core:terminal/ansi"
import "core:unicode"

import "../../common"


Report_Format :: enum {
	Simple,
	Pretty,
	JSON,
}

Report_Config :: struct {
	format: Maybe(Report_Format),
	color:  Maybe(bool),
}

_report_format: Report_Format
_report_colors: Color_Scheme

Color_Scheme :: struct #all_or_none {
	levels:   [Level]string, // the color of the level and error code of each diagnostic
	message:  string, // the base message
	location: string, // the file path + numeric span
	gutter:   string, // the line number gutter for showing files
	span:     string, // the color of the pointer of the span
	addendum: string, // each addendum message
	label:    [Note_Disposition]string, // the color of the label in addendum messages
	clear:    string,
}

@(rodata)
DEFAULT_THEME_3BIT := Color_Scheme {
	levels = {
		.Error = ansi.CSI + ansi.FG_RED + ansi.SGR,
		.Warning = ansi.CSI + ansi.FG_YELLOW + ansi.SGR,
		.Notice = ansi.CSI + ansi.FG_CYAN + ansi.SGR,
	},
	message = (ansi.CSI + ansi.FG_DEFAULT + ansi.SGR),
	addendum = (ansi.CSI + ansi.FG_DEFAULT + ansi.SGR),
	location = (ansi.CSI + ansi.FG_DEFAULT + ansi.SGR),
	gutter = (ansi.CSI + ansi.FG_BLUE + ansi.SGR),
	span = (ansi.CSI + ansi.FG_YELLOW + ansi.SGR),
	label = {
		.Positive = (ansi.CSI + ansi.FG_GREEN + ansi.SGR),
		.Neutral = (ansi.CSI + ansi.FG_MAGENTA + ansi.SGR),
		.Negative = (ansi.CSI + ansi.FG_RED + ansi.SGR),
	},
	clear = (ansi.CSI + ansi.RESET + ansi.SGR),
}

@(rodata)
DEFAULT_THEME_4BIT := Color_Scheme {
	levels = {
		.Error = ansi.CSI + ansi.FG_BRIGHT_RED + ansi.SGR,
		.Warning = ansi.CSI + ansi.FG_YELLOW + ansi.SGR,
		.Notice = ansi.CSI + ansi.FG_CYAN + ansi.SGR,
	},
	message = (ansi.CSI + ansi.BOLD + ";" + ansi.FG_DEFAULT + ansi.SGR),
	addendum = (ansi.CSI + ansi.FG_DEFAULT + ansi.SGR),
	location = (ansi.CSI + ansi.FAINT + ";" + ansi.FG_DEFAULT + ansi.SGR),
	gutter = (ansi.CSI + ansi.FG_BLUE + ansi.SGR),
	span = (ansi.CSI + ansi.BOLD + ";" + ansi.FG_BRIGHT_YELLOW + ansi.SGR),
	label = {
		.Positive = (ansi.CSI + ansi.FG_BRIGHT_GREEN + ansi.SGR),
		.Neutral = (ansi.CSI + ansi.FG_BRIGHT_MAGENTA + ansi.SGR),
		.Negative = (ansi.CSI + ansi.FG_RED + ansi.SGR),
	},
	clear = (ansi.CSI + ansi.RESET + ansi.SGR),
}

@(rodata)
LEVEL_STRINGS := [Level]string {
	.Notice  = "notice",
	.Warning = "warning",
	.Error   = "error",
}


configure_reporting :: proc(conf: Report_Config) {
	stderr_is_tty := os.is_tty(os.stderr)

	if conf.format != nil {
		_report_format = conf.format.?
	} else {
		_report_format = .Pretty if stderr_is_tty else .Simple
	}

	color_enabled: bool
	if conf.color != nil {
		color_enabled = conf.color.?
	} else {
		color_enabled = terminal.color_enabled && _report_format == .Pretty
	}

	if color_enabled {
		switch terminal.color_depth {
		case .None:
		case .Three_Bit:
			_report_colors = DEFAULT_THEME_3BIT
		case .Four_Bit, .Eight_Bit, .True_Color:
			_report_colors = DEFAULT_THEME_4BIT
		}
	}
}

EXIT_REPORT_ERRORS :: 1

Report_Result :: struct {
	status:        enum {
		OK,
		Fatal,
	},
	error_count:   int,
	warning_count: int,
}

report_and_exit :: proc() {
	result := report()
	if result.status != .OK {
		os.exit(EXIT_REPORT_ERRORS)
	}
}

report :: proc() -> (result: Report_Result) {
	defer free_all(_msg_allocator)
	defer clear(&_current_diagnostics)

	switch _report_format {
	case .Simple:
		_report_simple()
	case .Pretty:
		_report_pretty()
	case .JSON:
		_report_json()
	}

	for diag in _current_diagnostics {
		#partial switch diag.level {
		case .Error:
			result.error_count += 1
		case .Warning:
			result.warning_count += 1
		}
	}

	if _report_format == .JSON && result.error_count > 0 {
		result.status = .Fatal
		return
	}

	if result.error_count > 0 {
		if result.warning_count > 0 {
			fmt.eprintfln(
				"%sencountered %d error%s and %d warning%s%s",
				_report_colors.levels[.Error],
				result.error_count,
				"s" if result.error_count != 1 else "",
				result.warning_count,
				"s" if result.warning_count != 1 else "",
				_report_colors.clear,
			)
		} else {
			fmt.eprintfln(
				"%sencountered %d error%s%s",
				_report_colors.levels[.Error],
				result.error_count,
				"s" if result.error_count != 1 else "",
				_report_colors.clear,
			)
		}
		result.status = .Fatal
	} else if result.warning_count > 0 {
		fmt.eprintfln(
			"%sencountered %d warning%s%s",
			_report_colors.levels[.Warning],
			result.warning_count,
			"s" if result.warning_count != 1 else "",
			_report_colors.clear,
		)
	}

	return
}

_report_pretty :: proc() {
	for diag in _current_diagnostics {
		fmt.eprintfln(
			"%s%s (%s)%s: %s%s%s",
			_report_colors.levels[diag.level],
			LEVEL_STRINGS[diag.level],
			diag.code,
			_report_colors.clear,
			_report_colors.message,
			diag.message,
			_report_colors.clear,
		)
		if diag.span.file != 0 {
			sf, _ := common.load_source(diag.span.file)
			if sf != nil {
				fmt.eprintfln(
					"\t%s@ %s%s",
					_report_colors.location,
					diag.span,
					_report_colors.clear,
				)
				_render_span(sf, diag.span)
			}

			for addendum in diag.extra {
				switch a in addendum {
				case Note:
					fmt.eprintfln(
						"\t%s%s%s: %s%s%s",
						_report_colors.label[a.disposition],
						a.label,
						_report_colors.clear,
						_report_colors.addendum,
						a.message,
						_report_colors.clear,
					)
				case Reference:
					fmt.eprintfln(
						"\t%snote%s: %s%s%s",
						_report_colors.label[.Neutral],
						_report_colors.clear,
						_report_colors.addendum,
						a.message,
						_report_colors.clear,
					)
					ref_sf, _ := common.load_source(a.span.file)
					if ref_sf != nil {
						fmt.eprintfln(
							"\t\t%s@ %s%s",
							_report_colors.location,
							diag.span,
							_report_colors.clear,
						)
						_render_span(ref_sf, a.span, indent = 1)
					}
				}
			}
		}
	}
}

_report_simple :: proc() {
	for diag in _current_diagnostics {
		fmt.eprintfln("%s (%s): %s", LEVEL_STRINGS[diag.level], diag.code, diag.message)
		if diag.span.file != 0 {
			fmt.eprintfln("\t@ %b", diag.span)
		}
	}
}

_report_json :: proc() {
	// IMPORTANT: json diagnostic reports reports go to *stdout*
	// as such, this should not be allowed if the backend output is directed to stdout
	json.marshal_to_writer(os.to_writer(os.stdout), _current_diagnostics, {use_enum_names = true})
	fmt.println()
}

CONTEXT_LINES :: 5

Span_Drawing_Components :: struct #all_or_none {
	line_single:                        rune,
	line_start, line_middle, line_end:  rune,
	long_top, long_middle, long_bottom: rune,
	top_runner, bottom_runner:          []rune,
	top_pointer, bottom_pointer:        string,
	gutter:                             string,
}

@(rodata)
FANCY_SPAN_CHARS := Span_Drawing_Components {
	line_single    = '↑',
	line_start     = '┖',
	line_middle    = '─',
	line_end       = '┚',
	long_top       = '╭',
	long_middle    = '│',
	long_bottom    = '╰',
	top_runner     = {'╴'},
	top_pointer    = "┰──▶",
	bottom_runner  = {'─'},
	bottom_pointer = "┚",
	gutter         = "║",
}

@(rodata)
ASCII_SPAN_CHARS := Span_Drawing_Components {
	line_single    = '^',
	line_start     = '^',
	line_middle    = '~',
	line_end       = '^',
	long_top       = '+',
	long_middle    = '|',
	long_bottom    = '+',
	top_runner     = {' ', '-'},
	top_pointer    = "+-->",
	bottom_runner  = {'-'},
	bottom_pointer = "┚",
	gutter         = " |",
}

_span_style := FANCY_SPAN_CHARS

_render_span :: proc(sf: ^common.Source_File, span: common.Span, indent := 0) {
	_line_arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&_line_arena)
	defer mem.dynamic_arena_destroy(&_line_arena)
	context.temp_allocator = mem.dynamic_arena_allocator(&_line_arena)

	n_lines := 1 + span.end.line - span.start.line

	gutter_width := max(2, math.count_digits_of_base(span.end.line, 10)) + 1

	if n_lines == 1 {
		lines: [1]string
		common.get_source_lines(lines[:], sf, span.start.line)

		expanded := strings.expand_tabs(
			strings.trim_right_space(lines[0]),
			int(common.tab_width),
			context.temp_allocator,
		)
		trimmed := strings.trim_left_space(expanded)
		_render_gutter(span.start.line, gutter_width, indent)
		fmt.eprintfln(" %s", trimmed)
		_render_gutter(' ', gutter_width, indent)
		for _ in len(expanded) - len(trimmed) ..< int(span.start.col) {
			os.write_rune(os.stderr, ' ')
		}
		os.write_string(os.stderr, _report_colors.span)
		span_width := max(1, span.end.col - span.start.col)
		if span_width == 1 {
			os.write_rune(os.stderr, _span_style.line_single)
		} else {
			os.write_rune(os.stderr, _span_style.line_start)
			for _ in 1 ..< span_width - 1 {
				os.write_rune(os.stderr, _span_style.line_middle)
			}
			os.write_rune(os.stderr, _span_style.line_end)
		}
		fmt.eprintln(_report_colors.clear)
	} else {
		lines: [CONTEXT_LINES * 2 + 1]string
		n_lines_snipped := max(int(n_lines) - len(lines), 0)
		if n_lines_snipped == 0 {
			common.get_source_lines(lines[:n_lines], sf, span.start.line)
		} else {
			common.get_source_lines(lines[:CONTEXT_LINES], sf, span.start.line)
			common.get_source_lines(
				lines[CONTEXT_LINES + 1:],
				sf,
				span.end.line - CONTEXT_LINES + 1,
			)
		}

		l := min(n_lines, len(lines))
		min_indent := 999_999_999_999
		for i in 0 ..< l {
			expanded := strings.expand_tabs(
				strings.trim_right_space(lines[i]),
				int(common.tab_width),
				context.temp_allocator,
			)
			lines[i] = expanded
			leading_space := -1
			for c, i in expanded {
				if c != ' ' {
					leading_space = i
					break
				}
			}

			if leading_space >= 0 && leading_space < min_indent {
				min_indent = leading_space
			}
		}

		w := os.to_writer(os.stderr)
		{
			span_run := int(span.start.col) - min_indent
			_render_gutter(' ', gutter_width, indent)
			io.write_string(w, _report_colors.span)
			io.write_rune(w, _span_style.long_top)
			for i in 0 ..< max(1, span_run) {
				io.write_rune(w, _span_style.top_runner[i % len(_span_style.top_runner)])
			}
			io.write_string(w, _span_style.top_pointer)
			fmt.eprintln(_report_colors.clear)
		}

		for i in 0 ..< l {
			trimmed: string
			if n_lines_snipped > 0 && i == CONTEXT_LINES {
				_render_gutter('⋮', gutter_width, indent)
				trimmed = "\\\\ ... snipped ..."
			} else {
				line_no := span.start.line + i
				if i > CONTEXT_LINES {
					line_no += u32(n_lines_snipped)
				}
				_render_gutter(line_no, gutter_width, indent)
				trimmed = lines[i][min_indent:] if len(lines[i]) > min_indent else ""
			}

			fmt.eprintfln(
				"%s%c%s %s",
				_report_colors.span,
				_span_style.long_middle,
				_report_colors.clear,
				trimmed,
			)
		}

		{
			span_run := int(span.end.col) - min_indent
			_render_gutter(' ', gutter_width, indent)
			io.write_string(w, _report_colors.span)
			io.write_rune(w, _span_style.long_bottom)
			for i in 0 ..< span_run - 1 {
				io.write_rune(w, _span_style.bottom_runner[i % len(_span_style.bottom_runner)])
			}
			io.write_string(w, _span_style.bottom_pointer)
			fmt.eprintln(_report_colors.clear)
		}
	}
}

_render_gutter :: proc(
	prefix: $T,
	width: int,
	indent: int,
) where intrinsics.type_is_integer(T) ||
	T == rune {
	w := os.to_writer(os.stderr)
	for _ in 0 ..< indent {
		io.write_rune(w, '\t')
	}
	io.write_string(w, _report_colors.gutter)

	when T == rune {
		for _ in 0 ..< width - unicode.normalized_east_asian_width(prefix) {
			io.write_rune(w, ' ')
		}
		io.write_rune(w, prefix)
	} else {
		for _ in 0 ..< width - math.count_digits_of_base(prefix, 10) {
			io.write_rune(w, ' ')
		}
		io.write_int(w, int(prefix))
	}

	io.write_string(w, _span_style.gutter)

	io.write_string(w, _report_colors.clear)
}
