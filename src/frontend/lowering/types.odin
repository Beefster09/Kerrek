package lowering

import "core:fmt"
import "core:reflect"

import "../../common"
import "../hir"
import "../mir"

create_type_stub :: proc(ctx: ^Translation_Context, type: hir.Type_Definition) {
	switch type in type {
	case ^hir.Struct_Type:
		out := new(mir.Struct_Type, ctx.allocator)
		out^ = {
			id   = type.id,
			name = type.name.id,
		}
		ctx.types_by_id[type.id] = out
	case ^hir.Enum_Type:
		panic("TODO: enum stubs")
	case ^hir.Interface:
		panic("TODO: interface stubs")
	case ^hir.Distinct_Type:
	// Nothing to do; distinct only matters during semantic analysis and lowers to underlying type
	}
}

lower_type_def :: proc(ctx: ^Translation_Context, type: hir.Type_Definition) -> mir.Type_Def {
	switch type in type {
	case ^hir.Struct_Type:
		fields := make([]mir.Field, len(type.fields), ctx.allocator)
		for field, i in type.fields {
			fields[i].name = field.name.id
			fields[i].type = lower_type(ctx, field.type)
		}

		out := ctx.types_by_id[type.id].(^mir.Struct_Type)
		out^ = {
			fields = fields,
		}
		return out
	case ^hir.Enum_Type:
	case ^hir.Interface:
	case ^hir.Distinct_Type:
	}

	return nil
}

lower_type :: proc(ctx: ^Translation_Context, type: hir.Type) -> mir.Type {
	switch type in type {
	case hir.Primitive_Type:
		switch type {
		case .Int:
			return mir.Primitive_Type.Int64
		case .Int128:
			return mir.Primitive_Type.Int128
		case .Int64:
			return mir.Primitive_Type.Int64
		case .Int32:
			return mir.Primitive_Type.Int32
		case .Int16:
			return mir.Primitive_Type.Int16
		case .Int8:
			return mir.Primitive_Type.Int8
		case .UInt128:
			return mir.Primitive_Type.UInt128
		case .UInt64:
			return mir.Primitive_Type.UInt64
		case .UInt32:
			return mir.Primitive_Type.UInt32
		case .UInt16:
			return mir.Primitive_Type.UInt16
		case .UInt8:
			return mir.Primitive_Type.UInt8
		case .Real64:
			return mir.Primitive_Type.Real64
		case .Real32:
			return mir.Primitive_Type.Real32
		case .Real16:
			return mir.Primitive_Type.Real16
		case .Boolean:
			return mir.Primitive_Type.Boolean
		case .String:
			return get_runtime_type(ctx, "RawString")
		case .Rune:
			return mir.Primitive_Type.UInt32
		case .Byte:
			return mir.Primitive_Type.UInt8
		case .AnyDecimal:
			return get_runtime_type(ctx, "RawAnyDecimal")
		case .TypeID:
			return mir.Primitive_Type.UInt64
		case .Any:
			return get_runtime_type(ctx, "RawAny")
		case .RawPtr:
			return mir.Primitive_Type.RawPtr
		}

	case hir.Fixed_Decimal:
		switch {
		case type.magnitude < common.INT64_DECIMAL_MAX_MAGNITUDE:
			return mir.Primitive_Type.Int64
		case type.magnitude < common.INT128_DECIMAL_MAX_MAGNITUDE:
			return mir.Primitive_Type.Int128
		case type.magnitude < common.INT256_DECIMAL_MAX_MAGNITUDE:
			return mir.Primitive_Type.Int256
		}

	case ^hir.Struct_Type:
		return ctx.types_by_id[type.id].(^mir.Struct_Type)

	case ^hir.Enum_Type:
	case ^hir.Distinct_Type:
		return lower_type(ctx, type.underlying)
	case ^hir.Interface:
	case ^hir.Generic_Type:
	case ^hir.Fixed_Array_Type:
		// TODO: figure out how to de-duplicate (or if it's even worth it)
		full_size := 1
		for dim in type.shape {
			full_size *= dim
		}
		arr := new(mir.Array_Type, ctx.allocator)
		arr^ = {
			elem = lower_type(ctx, type.elem),
			size = full_size,
		}
		return arr
	case ^hir.Dynamic_Array_Type:
		return get_runtime_type(ctx, "RawDynamicArray")
	case ^hir.View_Type:
		if type.dimensions == 1 {
			return get_runtime_type(ctx, "RawSlice")
		} else {
			panic("TODO: MIR lowering for multidimensional views")
		}
	case ^hir.Map_Type:
	case ^hir.Optional_Type:
	case ^hir.Pointer_Type:
		if type.ownership == .Weak {
			panic("TODO: MIR lowering for weak pointers")
		} else {
			ptr := new(mir.Pointer_Type, ctx.allocator)
			ptr.to = lower_type(ctx, type.to)
			return ptr
		}
	case ^hir.Tagged_Type:
	case ^hir.Func_Type:
	}

	fmt.panicf("MIR type lowering not yet implemented for %T", reflect.get_union_variant(type))
}
