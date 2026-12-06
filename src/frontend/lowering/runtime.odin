package lowering

import "core:fmt"
import "core:reflect"

import "../../common"
import "../hir"
import "../mir"

get_runtime_type :: proc(t: ^Translation_Context, name: common.Identifier) -> mir.Type {
	#partial switch symbol in t.src.runtime_symbols[name] {
	case ^hir.Struct_Type:
		return lower_type(t, symbol)
	case ^hir.Interface:
		return lower_type(t, symbol)
	case ^hir.Enum_Type:
		return lower_type(t, symbol)
	case ^hir.Distinct_Type:
		return lower_type(t, symbol)
	}

	fmt.panicf(
		"expected %s to be a type, but was a %T",
		name,
		reflect.get_union_variant(t.src.runtime_symbols[name]),
	)
}
