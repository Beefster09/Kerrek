package lowering

import "core:fmt"
import "core:reflect"

import "../../common"
import "../hir"
import "../mir"

get_runtime_type :: proc(t: ^Translation_Context, name: common.Identifier) -> mir.Type {
	switch symbol in t.src.runtime_symbols[name] {
	case ^hir.Struct_Type:
		return lower_type(t, symbol)
	case ^hir.Interface:
		return lower_type(t, symbol)
	case ^hir.Enum_Type:
		return lower_type(t, symbol)
	case ^hir.Distinct_Type:
		return lower_type(t, symbol)

	case ^hir.Interface_Impl:
	case ^hir.Annotation_Def:
	case ^hir.Global_Variable:
	case ^hir.Base_Unit:
	case ^hir.Capability:
	case ^hir.Local_Variable:
	case ^hir.Formal_Parameter:
	case ^hir.Func_Definition:
	case ^hir.Func_Overload_Group:
	case ^hir.Func_Return:
	}

	fmt.panicf(
		"expected %s to be a type, but was a %T",
		name,
		reflect.get_union_variant(t.src.runtime_symbols[name]),
	)
}
