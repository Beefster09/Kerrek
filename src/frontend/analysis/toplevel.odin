package analysis

import "core:fmt"
import "core:reflect"
import "core:slice"

import "../../common"
import "../../common/exact"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"
import "../units"


process_toplevel_items :: proc(ts: ^Translation_State) -> bool {
	assert(ts != nil)

	symbol_count := 0
	malformed_count := 0
	for pkg in ts.symbol_resolver.packages {
		for file in pkg.files {
			for symbol in file.defined_symbols {
				switch ensure_toplevel_symbol_processed(ts, symbol) {
				case .OK:
					symbol_count += 1
				case .Not_Implemented:
					fmt.eprintfln(
						"cannot process symbol '%s' because translation for %T is not yet implemented",
						resolver.symbol_name(symbol),
						reflect.get_union_variant(symbol),
					)
				case .Malformed, .Cyclical_Dependency:
					malformed_count += 1

				}
				free_all(context.temp_allocator)
			}
		}
	}

	if ts.output.entry_point == nil {
		diagnostics.emit(
			.Missing_Entry_Point,
			{},
			"entry package does not define a 'main' function",
		)
		return false
	} else if !_validate_entry_point(ts.output.entry_point) {
		return false
	}

	return malformed_count == 0
}

Symbol_Processing_Error :: enum {
	OK,
	Malformed,
	Cyclical_Dependency,
	Not_Implemented = -1,
}

ensure_toplevel_symbol_processed :: proc(
	ts: ^Translation_State,
	symbol: resolver.Symbol,
) -> (
	ret_err: Symbol_Processing_Error,
) {
	header := resolver.symbol_header(symbol)
	if header == nil {
		return .OK
	}

	switch header.state {
	case .Unseen:
		header.state = .Processing
	case .Processing:
		header.state = .Failed
		_emit_cyclical_dependency_error(ts, symbol)
		return .Cyclical_Dependency
	case .Done:
		return .OK
	case .Failed:
		return .Malformed
	}
	owns_processing_stack := ts.processing_stack == nil
	if owns_processing_stack {
		ts.processing_stack = make([dynamic]resolver.Symbol, context.temp_allocator)
	}
	defer if owns_processing_stack {
		ts.processing_stack = nil
	}

	append(&ts.processing_stack, symbol)
	defer pop(&ts.processing_stack)
	defer if ret_err == .OK && header.state != .Failed {
		header.state = .Done
	} else {
		header.state = .Failed
	}

	switch symbol in symbol {
	case ^resolver.Function:
		err := translate_function_signature(ts, symbol, symbol.defined_in)
		if err != .OK {
			return .Malformed
		}
		if symbol.hir == nil { 	// this will eventually become an assert
			return .Not_Implemented
		}

		if symbol.name == "main" &&
		   symbol.defined_in != nil &&
		   symbol.defined_in.own_package == ts.entry_package {
			ts.output.entry_point = symbol.hir
		}

	case ^resolver.Foreign_Function:
		err := translate_function_signature(ts, symbol, symbol.defined_in, ignore_shadowing = true)
		if err != .OK {
			return .Malformed
		}
		if symbol.hir == nil { 	// this will eventually become an assert
			return .Not_Implemented
		}

	case ^resolver.Constant:
		#partial switch evaluated in evaluate(ts, symbol.ast.expr, symbol.defined_in) {
		case Comptime_Value:
			symbol.value = evaluated
		case:
			diagnostics.emit(
				.Not_Compile_Time_Known,
				ast.expression_span(symbol.ast.expr),
				"this expression is not constant at compile-time",
			)
			return .Malformed
		}

	case ^resolver.Global_Variable:
		variable := _build_var(ts, symbol.ast, symbol.defined_in, symbol.id, hir.Global_Variable)
		if variable == nil {
			return .Malformed
		}
		symbol.hir = variable
		if symbol.foreign_block != nil {
			variable.flags += {.Foreign}
		}
		append(&ts.hir_items.variables, variable)

	case ^resolver.Base_Unit:
		symbol.hir = new(hir.Base_Unit, ts.output.allocator)
		symbol.hir^ = {
			span = symbol.ast.span,
			id   = symbol.id,
			name = symbol.ast.name,
		}
		// TODO: annotations
		conversions_ok := true
		for conv in symbol.ast.conversions {
			#partial switch other in resolver.resolve_qualname(symbol.defined_in, conv.other) {
			case ^resolver.Base_Unit:
				mul, m_ok := _get_conversion_operand(ts, symbol.defined_in, conv.multiplier)
				div, d_ok := _get_conversion_operand(ts, symbol.defined_in, conv.divisor)
				if m_ok && d_ok {
					ratio := exact.div(mul, div, ts.output.allocator)
					if conv.direction == .To {
						units.add_conversion(
							&ts.unit_conversions,
							conv.span,
							symbol.id,
							other.id,
							ratio,
						)
					} else {
						units.add_conversion(
							&ts.unit_conversions,
							conv.span,
							other.id,
							symbol.id,
							ratio,
						)
					}
				}
			case ^resolver.Unit_Alias:
				diagnostics.emit(
					.Not_Implemented,
					conv.other.span,
					"unit conversions to aliases not yet implemented",
				)
			case nil:
				conversions_ok = false
			// diagnostics should have already been emitted
			case:
				conversions_ok = false
				diagnostics.emit(
					.Invalid_Unit_Conversion_Target,
					conv.other.span,
					"unit '%s' defines a conversion %s '%s', which is not a unit",
					symbol.name,
					"to" if conv.direction == .To else "from",
					conv.other,
				)
			}
		}
		return .OK if conversions_ok else .Malformed

	case ^resolver.Unit_Alias:
		if unit, ok := get_canonical_unit(ts, symbol.ast.orig, symbol.defined_in, ts.allocator);
		   ok {
			symbol.canonical = unit
			// TODO: register in conversions (once I figure out how compound units are encoded there)
			return .OK
		} else {
			return .Malformed
		}

	case ^resolver.Struct_Type:
		struct_type := _build_struct(ts, symbol.ast, symbol.defined_in, symbol.id)
		if struct_type == nil {
			return .Malformed
		}
		symbol.hir = struct_type
		append(&ts.hir_items.types, struct_type)

	case ^resolver.Enum_Type:
		return .Not_Implemented
	case ^resolver.Interface_Type:
		return .Not_Implemented
	case ^resolver.Interface_Impl:
		return .Not_Implemented
	case ^resolver.Type_Alias:
		for annotation in symbol.ast.annotations {
			diagnostics.emit(
				.Invalid_Annotation_Target,
				annotation.span,
				"annotations are not allowed on type aliases",
			)
		}
		if type, ok := build_type(ts, symbol.ast.type, symbol.defined_in); ok {
			symbol.hir = type
		} else {
			return .Malformed
		}
	case ^resolver.Distinct_Type:
		if underlying, ok := build_type(ts, symbol.ast.type, symbol.defined_in); ok {
			type := new(hir.Distinct_Type, ts.output.allocator)
			// TODO: annotations
			type^ = {
				span        = symbol.ast.span,
				id          = symbol.id,
				name        = symbol.ast.name,
				underlying  = underlying,
				annotations = process_annotations(
					ts,
					symbol.ast.annotations,
					symbol.defined_in,
				) or_else nil,
			}
			symbol.hir = type
			append(&ts.hir_items.types, type)
		} else {
			return .Malformed
		}
	case ^resolver.Annotation:
		return .Not_Implemented
	case ^resolver.Capability:
		return .Not_Implemented

	case ^resolver.Local_Variable, ^resolver.Formal_Parameter:
		// getting here is a logic error; locals should ALWAYS be pre-resolved and have their state set to .Done
		fmt.panicf(
			"%s(...) got a %T that wasn't already fully resolved",
			#location().procedure,
			reflect.get_union_variant(symbol),
		)

	case ^resolver.Builtin, ^resolver.Import:
		panic("unreachable")
	}

	return .OK
}

_emit_cyclical_dependency_error :: proc(ts: ^Translation_State, symbol: resolver.Symbol) {
	idx, found := slice.linear_search(ts.processing_stack[:], symbol)
	if !found {
		return
	}

	last_name := resolver.symbol_name(symbol)
	diag := diagnostics.emit(
		.Cyclical_Dependency,
		resolver.span_of_name(symbol) or_else {},
		"'%s' forms a cyclical dependency",
		last_name,
	)

	for dep in ts.processing_stack[idx + 1:] {
		dep_name := resolver.symbol_name(dep)
		diagnostics.reference(
			diag,
			resolver.span_of_name(dep) or_else {},
			"%s depends on the definition of %s",
			last_name,
			dep_name,
		)
		last_name = dep_name
	}
}

_validate_entry_point :: proc(entry: ^hir.Func_Definition) -> bool {
	ok := true
	if len(entry.params) != 0 {
		diagnostics.emit(
			.Entry_Point_Has_Parameters,
			common.merge_spans(entry.params[0].span, entry.params[len(entry.params) - 1].span),
			"func 'main' must not accept parameters",
		)
		ok = false
	}
	if entry.ret != nil {
		diagnostics.emit(
			.Entry_Point_Returns_Values,
			entry.ret.span,
			"func 'main' must not return values",
		)
		ok = false
	}
	if .Fallible in entry.flags {
		diagnostics.emit(
			.Fallible_Entry_Point,
			entry.name.span,
			"func 'main' must not be fallible",
		)
		ok = false
	}
	return ok
}
