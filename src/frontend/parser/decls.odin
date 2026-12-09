package parser

import "base:intrinsics"

import "../../common"
import "../../common/exact"
import "../ast"
import "../diagnostics"
import "../lexer"

_const_or_var :: proc(
	ps: ^Parser_State,
	$T: typeid,
) -> ^T where T == ast.Constant_Def ||
	T == ast.Local_Variable ||
	T == ast.Global_Variable {
	CONST :: T == ast.Constant_Def

	keyword, has_keyword := _match(ps, Keyword.Const when CONST else Keyword.Let)
	if !has_keyword {
		return nil
	}

	name_tok, ok := _match1(ps, Identifier)
	if !ok {
		_error_here(ps, "expected variable name here")
		_attempt_recovery(ps)
		return nil
	}

	type_expr: ast.Type_Expression
	if _just_match(ps, Punctuation.Colon) {
		type_expr = _type_expr(ps)
	}

	unit: ast.Declared_Unit
	if _just_match(ps, Punctuation.Bar) {
		if kw, ok := _match(ps, Keyword.Nil); ok {
			no_unit := new(ast.No_Unit)
			no_unit.span = kw[0].span
			unit = no_unit
		} else if kw, ok := _match(ps, Keyword.Placeholder); ok {
			flex_unit := new(ast.Flexible_Unit)
			flex_unit.span = kw[0].span
			unit = flex_unit
		} else {
			parsed_unit := _compound_unit(ps)
			if parsed_unit == nil {
				_error_here(ps, "expected a unit here")
				_attempt_recovery(ps)
				return nil
			}
			unit = parsed_unit
		}
	} else {
		inferred_unit := new(ast.Inferred_Unit)
		inferred_unit.span = _span_between(ps)
		unit = inferred_unit
	}

	assert(unit != nil)

	value: union {
		ast.Expression,
		ast.Unbound_Var,
	}
	if _just_match(ps, Punctuation.Assign) {
		if ellipsis, matched := _match(ps, Punctuation.Ellipsis); matched {
			value = ast.Unbound_Var {
				span = ellipsis[0].span,
			}
		} else {
			value = _expr(ps)
			if value == nil {
				_error_here(ps, "expected an expression here")
				_attempt_recovery(ps)
				return nil
			}
		}
	}

	end_span := name_tok.span
	switch v in value {
	case ast.Expression:
		if v != nil {
			end_span = ast.expression_span(v)
		}
	case ast.Unbound_Var:
		end_span = v.span
	case nil:
		if type_expr != nil {
			end_span = ast.span(type_expr)
		}
	}
	span := common.merge_spans(keyword[0].span, end_span)

	when CONST {
		expr, has_expr := value.(ast.Expression)
		if !has_expr || expr == nil {
			diagnostics.emit(.Syntax_Error, name_tok.span, "constants must be given a value")
			ps.error_count += 1
			return nil
		}
		decl := new(ast.Constant_Def)
		decl^ = {
			span = span,
			name = _name(name_tok),
			type = type_expr,
			unit = unit,
			expr = expr,
		}
		return decl
	} else {
		when T == ast.Local_Variable {
			decl := new(ast.Local_Variable)
			decl^ = {
				span = span,
				name = _name(name_tok),
				type = type_expr,
				unit = unit,
				expr = value,
			}
			return decl
		} else {
			if _, unbound := value.(ast.Unbound_Var); unbound {
				diagnostics.emit(.Syntax_Error, end_span, "global variables cannot be unbound")
				ps.error_count += 1
				return nil
			}
			expr, _ := value.(ast.Expression)
			decl := new(ast.Global_Variable)
			decl^ = {
				span = span,
				name = _name(name_tok),
				type = type_expr,
				unit = unit,
				expr = expr,
			}
			return decl
		}
	}
}

_import :: proc(ps: ^Parser_State) -> ^ast.Import {
	kw, ok := _match(ps, Keyword.Import)
	assert(ok)

	local_name: ast.Name
	local_name_set := false
	if m, ok := _match(ps, M.Identifier, Punctuation.Assign); ok {
		local_name = _name(m[0])
		local_name_set = true
	}

	root: ast.Import_Root
	skip_slash := false
	if m, ok := _match(ps, M.Identifier, Punctuation.DColon); ok {
		root = _name(m[0])
		skip_slash = true
	} else if _just_match(ps, Punctuation.DDot) {
		ancestor := 1
		for _just_match(ps, Punctuation.Slash, Punctuation.DDot) {
			ancestor += 1
		}
		root = ancestor
	} else if _just_match(ps, Punctuation.Dot) {
		root = 0
	} else if _would_match(ps, Punctuation.Slash) {
		root = ast.Project_Root{}
	}

	path := make([dynamic]ast.Import_Path_Element)
	for skip_slash || _just_match(ps, Punctuation.Slash) {
		skip_slash = false
		if ident, ok := _match1(ps, Identifier); ok {
			append(&path, {span = ident.span, pkg = ident.what})
		} else if str, ok := _match1(ps, String); ok {
			if str.what.is_multiline {
				diagnostics.emit(
					.Malformed_Import,
					str.span,
					"multiline strings are not allowed in imports",
				)
				ps.error_count += 1
			}
			append(&path, {span = str.span, pkg = str.what.value})
		} else if root == (ast.Project_Root{}) {
			break
		} else {
			_error_here(ps, "expected an identifier or single-line string here")
			return nil
		}
	}

	last_path_elem := path[len(path) - 1] if len(path) > 0 else {span = kw[0].span}

	if !local_name_set {
		if ident, ok := last_path_elem.pkg.(Identifier); ok {
			local_name = {
				span = last_path_elem.span,
				id   = ident,
			}
		} else {
			diag := diagnostics.emit(
				.Malformed_Import,
				last_path_elem.span,
				"import name cannot be inferred",
			)
			diagnostics.note(
				diag,
				"the last path element needs to be an identifier to infer the import name",
			)
			ps.error_count += 1
		}
	}

	if root == nil {
		diag := diagnostics.emit(
			.Malformed_Import,
			common.merge_spans(path[0].span if len(path) > 0 else kw[0].span, last_path_elem.span),
			"import does not have an explicit root",
		)
		diagnostics.suggest(
			diag,
			"prefix with a collection name or use a leading /, ./, or ../ to make your intent clear",
		)
		ps.error_count += 1
	}

	shrink(&path)
	imp := new(ast.Import)
	imp^ = {
		span      = common.merge_spans(kw[0].span, last_path_elem.span),
		namespace = local_name,
		root      = root,
		path      = path[:],
	}

	if _just_match(ps, Keyword.Using) {
		usings := make([dynamic]ast.Name)
		for {
			if ident, ok := _match1(ps, Identifier); ok {
				append(&usings, _name(ident))
			} else {
				_error_here(ps, "expected an identifier here")
				return nil
			}

			if !_just_match(ps, Punctuation.Comma) {
				break
			}
		}

		imp.using_names = usings[:]
	}

	return imp
}

_unit_definition :: proc(ps: ^Parser_State) -> ast.Top_Level_Declaration {
	if m, matched := _match(ps, Keyword.Unit, M.Identifier, Punctuation.Assign); matched {
		// unit alias
		base := _compound_unit(ps, required = true)
		if base != nil && _end_of_statement(ps) {
			decl := new(ast.Unit_Alias_Decl)
			decl^ = {
				span = common.merge_spans(m[0].span, base.span),
				name = _name(m[1]),
				orig = base,
			}
			return decl
		}

	} else if m, matched := _match(ps, Keyword.Unit, M.Identifier); matched {
		// unit declaration
		unit_type: ast.Qualified_Name

		if _just_match(ps, Punctuation.LCurly) {
			conversions := make([dynamic]^ast.Unit_Conversion_Def)

			rcurly: lexer.Token
			closed := false
			for tok in _peek(ps) {
				if tok.what == Punctuation.RCurly {
					rcurly = tok
					closed = true
					break
				}

				conversion := _unit_conversion(ps)
				if conversion == nil {
					_attempt_recovery(ps)
					return nil
				}

				append(&conversions, conversion)
			}
			if !closed {
				_error_before_here(ps, "unit declaration was not closed")
				return nil
			}
			ps.cur_token += 1

			decl := new(ast.Unit_Decl)
			decl^ = {
				span        = common.merge_spans(m[0].span, rcurly.span),
				name        = _name(m[1]),
				conversions = conversions[:],
			}
			return decl

		} else if _end_of_statement(ps, required = false) { 	// required = false is a bit weird here; prevents redundant diagnostic
			end_span := m[1].span
			if len(unit_type.path) > 0 {
				end_span = unit_type.span
			}
			decl := new(ast.Unit_Decl)
			decl^ = {
				span = common.merge_spans(m[0].span, end_span),
				name = _name(m[1]),
			}
			return decl
		} else {
			_error_before_here(ps, "expected '{{' or ';' here")
			_attempt_recovery(ps)
			return nil
		}
	}

	_error_here(ps, "invalid form of unit declaration")
	_attempt_recovery(ps)

	return nil
}

_unit_conversion :: proc(ps: ^Parser_State) -> ^ast.Unit_Conversion_Def {
	direction: ast.Conversion_Direction
	direction_tok: lexer.Token
	if m, ok := _match(ps, Keyword.To); ok {
		direction_tok = m[0]
		direction = .To
	} else if m, ok := _match(ps, Keyword.From); ok {
		direction_tok = m[0]
		direction = .From
	} else {
		_error_here(ps, "expected a unit conversion here")
		return nil
	}

	other, ok := _qualname(ps, required = true)
	if !ok {
		return nil
	}
	end_span := other.span

	if !_just_match(ps, Punctuation.Colon) {
		_error_here(ps, "expected a colon here")
		return nil
	}

	multiplier: ast.Unit_Conversion_Operand = exact.Rat{1, 1}
	divisor: ast.Unit_Conversion_Operand = exact.Rat{1, 1}
	has_multiplier := false
	has_divisor := false

	if _just_match(ps, Punctuation.Star) {
		has_multiplier = true
		if num, ok := _match1(ps, Numeric); ok {
			multiplier = num.what.value
			end_span = num.span
		} else if qualname, ok := _qualname(ps); ok {
			multiplier = qualname
			end_span = qualname.span
		} else {
			_error_here(ps, "expected a number or named constant as the multiplier")
			return nil
		}
	}

	if _just_match(ps, Punctuation.Slash) {
		has_divisor = true
		if num, ok := _match1(ps, Numeric); ok {
			divisor = num.what.value
			end_span = num.span
		} else if qualname, ok := _qualname(ps); ok {
			divisor = qualname
			end_span = qualname.span
		} else {
			_error_here(ps, "expected a number or named constant as the divisor")
			return nil
		}
	}

	if !has_multiplier && !has_divisor {
		_error_here(ps, "a multiplier and/or divisor is required for unit conversions")
	}
	if !_end_of_statement(ps) {
		return nil
	}

	conversion := new(ast.Unit_Conversion_Def)
	conversion^ = {
		span       = common.merge_spans(direction_tok.span, end_span),
		direction  = direction,
		other      = other,
		multiplier = multiplier,
		divisor    = divisor,
	}
	return conversion
}

// parse a '| unit' piece of a declaration, including the bar.
// this form does not allow flexible units or inference,
// as it's used in function signatures and structs
_unit_decl :: proc(ps: ^Parser_State) -> ast.Declared_Unit {
	if _just_match(ps, Punctuation.Bar) {
		parsed_unit := _compound_unit(ps)
		if parsed_unit == nil {
			_error_here(ps, "expected a unit here")
			_attempt_recovery(ps)
			return nil
		}
		return parsed_unit
	} else {
		default_unit := new(ast.No_Unit)
		default_unit.span = _span_between(ps)
		return default_unit
	}
}

_type_alias :: proc(ps: ^Parser_State) -> ^ast.Type_Alias {
	initial, ok := _match(ps, Keyword.Type, M.Identifier, Punctuation.Assign)
	if !ok {
		return nil
	}

	is_distinct := _just_match(ps, Keyword.Distinct)
	underlying := _type_expr(ps)

	alias := new(ast.Type_Alias)
	alias^ = {
		span        = common.merge_spans(initial[0].span, ast.span(underlying)),
		name        = _name(initial[1]),
		type        = underlying,
		is_distinct = is_distinct,
	}
	return alias
}

_struct_def :: proc(ps: ^Parser_State, anonymous_ok := false) -> ^ast.Struct_Def {
	struct_kw, is_struct := _match(ps, Keyword.Struct)
	assert(is_struct)


	name: Maybe(ast.Name)
	if n, has_name := _name(ps); has_name {
		name = n
	} else if !anonymous_ok {
		return nil
	}

	if _just_match(ps, Punctuation.LParen) {
		panic("TODO: parametric structs")
	}

	if !_just_match(ps, Punctuation.LCurly) {
		_error_here(ps, "expected '{' here")
		return nil
	}

	annotations := make([dynamic]^ast.Annotation, context.temp_allocator)
	fields := make([dynamic]^ast.Struct_Field)
	body: for {
		tok, has_tok := _peek(ps)
		if !has_tok {
			_error_here(ps, "unexpected EOF inside struct definition")
			return nil
		}

		switch tok.what {
		case Punctuation.RCurly:
			break body
		case Punctuation.At:
			anno := _annotation(ps)
			if anno != nil {
				append(&annotations, anno)
			}

		case Keyword.Fact:
			panic("TODO: struct facts")

		case Keyword.Capability:
			panic("TODO: struct-scoped capabilities")

		case:
			if m, ok := _match(ps, M.Identifier, Punctuation.Colon); ok {
				field_name := _name(m[0])

				field_type := _type_expr(ps)
				if field_type == nil {
					return nil
				}
				end_span := ast.span(field_type)

				unit := _unit_decl(ps)

				if _would_match(ps, Keyword.Requires) {
					panic("TODO: struct field 'requires' expressions")
				}

				_end_of_statement(ps)

				field := new(ast.Struct_Field)
				field^ = {
					span = common.merge_spans(field_name.span, end_span),
					name = field_name,
					type = field_type,
					unit = unit,
				}
				_attach_annotations(field, &annotations)
				append(&fields, field)
			} else {
				_error_here(
					ps,
					"expected an annotation, fact declaration, capability declaration, or field here",
				)
			}
		}
	}

	end, has_rbrace := _match(ps, Punctuation.RCurly)
	if !has_rbrace {
		_error_here(ps, "expected '}' here")
	}

	struct_def := new(ast.Struct_Def)
	struct_def^ = {
		span   = common.merge_spans(struct_kw[0].span, end[0].span),
		name   = name,
		fields = fields[:],
		// TODO: facts and capabilities
	}

	return struct_def
}

_enum_def :: proc(ps: ^Parser_State) -> ^ast.Enum_Def {
	panic("not implemented: Enum")
}

_interface_def :: proc(ps: ^Parser_State) -> ^ast.Interface {
	panic("not implemented: Interface")
}

_impl_def :: proc(ps: ^Parser_State) -> ^ast.Interface_Impl {
	panic("not implemented: Impl")
}
