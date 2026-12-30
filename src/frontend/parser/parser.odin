package parser

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:slice"

import "../../common"
import "../ast"
import "../diagnostics"
import "../lexer"


// external-facing parse error
Parse_Error :: enum {
	OK,
	Syntax_Error, // an unrecoverable syntax error
	Not_Found,
	Cannot_Read,
	Other_OS_Error,
}

parse :: proc {
	parse_path,
	parse_source_file,
}

parse_path :: proc(src_path: string) -> (file: ^ast.File, err: Parse_Error) {
	sf, ldsrc_err := common.load_source(src_path)
	switch ldsrc_err {
	case .Not_Found:
		return nil, .Not_Found
	case .Cannot_Read:
		return nil, .Cannot_Read
	case .Other_Error:
		return nil, .Other_OS_Error
	case .OK:
	// nothing to do; continue onward
	}
	defer common.unload_source(sf)
	return parse_source_file(sf)
}

parse_source_file :: proc(sf: ^common.Source_File) -> (file: ^ast.File, err: Parse_Error) {
	ps := Parser_State {
		tokens = lexer.tokenize(sf),
	}
	defer if ps.tokens != nil {
		delete(ps.tokens)
	}

	file = new(ast.File)
	file.source = sf
	defer if err != .OK {
		free(file)
		file = nil
	}

	if len(ps.tokens) == 0 {
		// HACK for now: workaround for infinite loop somewhere in parser
		return file, .OK
	}

	file.node_arena = new(mem.Dynamic_Arena)
	mem.dynamic_arena_init(file.node_arena)
	defer if err != .OK {
		mem.dynamic_arena_destroy(file.node_arena)
		free(file.node_arena)
	}

	temp_arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&temp_arena)
	defer mem.dynamic_arena_destroy(&temp_arena)

	{
		context.allocator = mem.dynamic_arena_allocator(file.node_arena)
		context.temp_allocator = mem.dynamic_arena_allocator(&temp_arena)

		err = _parse(&ps, file)
		if err != .OK {
			return // we can't set file to nil yet because there is some cleanup to do
		}
	}

	return file, .OK
}


_parse :: proc(ps: ^Parser_State, file: ^ast.File) -> Parse_Error {
	annotations := make([dynamic]^ast.Annotation, context.temp_allocator)
	imports := make([dynamic]^ast.Import, context.temp_allocator)
	declarations := make([dynamic]ast.Top_Level_Declaration, 0, 256, context.temp_allocator)

	for node_raw in _toplevel_item(ps) {
		if ps.error_count > 0 {
			return .Syntax_Error
		}
		if node_raw == nil {
			continue
		}

		switch node in node_raw {
		case ^ast.Annotation:
			append(&annotations, node)

		case ^ast.Import:
			append(&imports, node)
			_attach_annotations(node, &annotations)

		case ^ast.Constant_Def:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Global_Variable:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Type_Alias:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Annotation_Def:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Struct_Def:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Enum_Def:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Interface:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Interface_Impl:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Unit_Decl:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Unit_Alias_Decl:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Capability_Decl:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Func_Definition:
			append(&declarations, node)
			_attach_annotations(node, &annotations)

		case ^ast.Foreign_Block:
			append(&declarations, node)
			_attach_annotations(node, &annotations)
		}
	}

	if ps.error_count == 0 {
		file.imports = slice.clone(imports[:])
		file.declarations = slice.clone(declarations[:])
		return .OK
	} else {
		return .Syntax_Error
	}
}

_toplevel_item :: proc(ps: ^Parser_State) -> (result: ast.Top_Level_Item, more: bool) {
	tok, has_tok := _peek(ps)
	if !has_tok { 	// EOF
		return nil, false
	}

	// NOTE: many of these cases do a seemingly redundant null check
	// This is necessary because otherwise the resulting null is typed instead of being a top-level object

	switch tok.what {
	case Punctuation.At:
		anno := _annotation(ps)
		if anno != nil {
			_bail_out(ps)
		}
		return anno, true

	case Keyword.Import:
		imp := _import(ps)
		_end_of_statement(ps)
		if imp != nil {
			return imp, true
		}

	case Keyword.Type:
		alias := _type_alias(ps)
		_end_of_statement(ps)
		if alias != nil {
			return alias, true
		}

	case Keyword.Struct:
		struct_def := _struct_def(ps)
		if struct_def == nil {
			return nil, true
		}
		return struct_def, true

	case Keyword.Enum:
		enum_def := _enum_def(ps)
		if enum_def == nil {
			return nil, true
		}
		return enum_def, true

	case Keyword.Interface:
		interface_def := _interface_def(ps)
		if interface_def == nil {
			return nil, true
		}
		return interface_def, true

	case Keyword.Impl:
		interface_def := _interface_def(ps)
		if interface_def == nil {
			return nil, true
		}
		return interface_def, true

	case Keyword.Let:
		decl := _const_or_var(ps, ast.Global_Variable)
		_end_of_statement(ps)
		if decl != nil {
			return decl, true
		}
	case Keyword.Const:
		decl := _const_or_var(ps, ast.Constant_Def)
		_end_of_statement(ps)
		if decl != nil {
			return decl, true
		}

	case Keyword.Unit:
		#partial switch decl in _unit_definition(ps) {
		case ^ast.Unit_Decl:
			return decl, true
		case ^ast.Unit_Alias_Decl:
			return decl, true
		case:
			return nil, true
		}

	case Keyword.Func:
		func_def := _func_def(ps)
		if func_def == nil {
			return nil, true
		}
		return func_def, true

	case Keyword.Foreign:
		fblock := _foreign_block(ps)
		if fblock == nil {
			return nil, true
		}
		return fblock, true

	}

	tok_str: string
	switch what in tok.what {
	case Keyword:
		tok_str = fmt.tprintf("'%s'", lexer.KEYWORD_STRINGS[what])
	case Punctuation:
		tok_str = fmt.tprintf("'%s'", lexer.PUNCTUATION_STRINGS[what])
	case Identifier:
		tok_str = fmt.tprintf("an identifier: %s", what)
	case Directive:
		tok_str = fmt.tprintf("'\\%s'", what)
	case Numeric:
		tok_str = fmt.tprintf("a number: %s", what.raw)
	case String:
		if what.is_multiline {
			tok_str = "a multiline string"
		} else {
			tok_str = fmt.tprintf("a string: %s", what.raw)
		}
	case Rune:
		tok_str = fmt.tprintf("a rune: %s", what.raw)
	case lexer.Garbage:
		tok_str = fmt.tprintf("garbage: %s", what)
	}

	_error_at(ps, tok.span, "expected a top-level declaration here but got %s", tok_str)
	ps.cur_token = len(ps.tokens)

	return nil, true
}

_annotation :: proc(ps: ^Parser_State) -> ^ast.Annotation {
	at, has_at := _match(ps, Punctuation.At)
	if !has_at {
		return nil
	}
	base, ok := _qualname(ps)
	if !ok {
		_error_here(ps, "expected annotation name after the @")
		return nil
	}
	annotation := new(ast.Annotation)
	annotation^ = {
		span = common.merge_spans(at[0].span, base.span),
		base = base,
	}
	return annotation
}
