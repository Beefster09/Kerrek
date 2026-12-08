package analysis

import "core:fmt"
import "core:io"
import "core:math/big"
import "core:reflect"

import "../../common"
import "../../common/exact"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"
import "../units"

_build_struct :: proc(
	ts: ^Translation_State,
	src: ^ast.Struct_Def,
	scope: resolver.Scope,
	id: hir.Symbol_ID,
) -> ^hir.Struct_Type {
	all_ok := true

	name: common.Name
	if n, ok := src.name.?; ok {
		name = n
	} else {
		name = {
			span = {},
			id   = common.Identifier(
				fmt.aprintf("(anonymous %d)", id, allocator = ts.output.allocator),
			),
		}
	}

	fields := make([]hir.Struct_Field, len(src.fields), ts.output.allocator)
	for f, i in src.fields {
		type, ftype_ok := build_type(ts, f.type, scope)
		if !ftype_ok {
			// error should have already been emitted
			all_ok = false
			continue
		}

		unit: hir.Realized_Unit
		if f.unit != nil {
			unit_ok: bool
			unit, unit_ok = build_unit(ts, f.unit, scope, hir.Indeterminate_Unit.No_Unit)
		}

		fields[i] = {
			span = f.span,
			name = f.name,
			type = type,
			unit = unit,
		}
	}

	annotations, annos_ok := process_annotations(ts, src.annotations, scope, nil, nil)
	// TODO: process builtin annotations specific to structs

	if !all_ok {
		return nil
	}

	struct_type := new(hir.Struct_Type)
	struct_type^ = {
		span   = src.span,
		id     = id,
		name   = name,
		fields = fields,
	}
	return struct_type
}
