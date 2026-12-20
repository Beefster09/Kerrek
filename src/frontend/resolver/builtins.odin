package resolver

import "core:fmt"


Builtin :: struct {
	id:        Builtin_ID,
	name:      Identifier,
	kind:      Builtin_Kind,
	namespace: Builtin_Namespace,
}

Builtin_ID :: enum {
	Int = 1,
	Int128,
	Int64,
	Int32,
	Int16,
	Int8,
	UInt128,
	UInt64,
	UInt32,
	UInt16,
	UInt8,
	Decimal,
	Real64,
	Real32,
	Real16,
	Boolean,
	String,
	Rune,
	Byte,
	AnyDecimal,
	TypeID,
	Any,
	Anno_Doc,
	Anno_Backing,
	Anno_Deprecated,
	Anno_Pure,
	Anno_Layout,
	Anno_Diverges,
	Abs, // produces an expression that turns negative values positive
	Min, // produces an expression that selects the smallest argument
	Max, // produces an expression that selects the largest argument
	Len, // length of a string or 1d array
	Cap, // dynamic array capacity
	Shape, // shape of any array, expressed as a fixed array
	Count, // total number of indexable elements of any collection
	Type_Size, // the size of any given type, or a value's type
	RawPtr,
	Pointer,
	PtrAdd,
	PtrCast,
	Transmute,
	C_stdout,
	C_stderr,
	C_stdin,
}

Builtin_Kind :: enum {
	Primitive_Type,
	Parametric_Type,
	Variable,
	Callable,
	Annotation,
}

Builtin_Namespace :: enum {
	Prelude = 0,
	Unsafe,
	Floats,
	RTTI,
	SIMD,
	CLib,
}
NOT_A_BUILTIN :: Builtin_Namespace(-1)

BUILTIN_NAMESPACE_PACKAGES := [Builtin_Namespace]struct {
	path: string,
	name: Identifier,
} {
	.Prelude = {"builtins", "builtins"},
	.Unsafe  = {"unsafe", "unsafe"},
	.Floats  = {"floats", "floats"},
	.RTTI    = {"rtti", "rtti"},
	.SIMD    = {"simd", "simd"},
	.CLib    = {"bootstrap/clib", "clib"},
}

// Builtin symbol IDs are assigned from declaration order by initialize. This
// keeps them deterministic without requiring each builtin to maintain its own
// ID, and makes adding a builtin unable to collide with an existing ID.
BUILTINS := [Builtin_ID]Builtin {
	// = <prelude> =
	// Core Types
	.Int = {name = "Int", kind = .Primitive_Type},
	.Int128 = {name = "Int128", kind = .Primitive_Type},
	.Int64 = {name = "Int64", kind = .Primitive_Type},
	.Int32 = {name = "Int32", kind = .Primitive_Type},
	.Int16 = {name = "Int16", kind = .Primitive_Type},
	.Int8 = {name = "Int8", kind = .Primitive_Type},
	.UInt128 = {name = "UInt128", kind = .Primitive_Type},
	.UInt64 = {name = "UInt64", kind = .Primitive_Type},
	.UInt32 = {name = "UInt32", kind = .Primitive_Type},
	.UInt16 = {name = "UInt16", kind = .Primitive_Type},
	.UInt8 = {name = "UInt8", kind = .Primitive_Type},
	.Decimal = {name = "Decimal", kind = .Parametric_Type},
	.Real64 = {name = "Real64", kind = .Primitive_Type},
	.Real32 = {name = "Real32", kind = .Primitive_Type},
	.Real16 = {name = "Real16", kind = .Primitive_Type},
	.Boolean = {name = "Boolean", kind = .Primitive_Type},
	.String = {name = "String", kind = .Primitive_Type},
	.Rune = {name = "Rune", kind = .Primitive_Type},
	.Byte = {name = "Byte", kind = .Primitive_Type},
	.AnyDecimal = {name = "AnyDecimal", kind = .Primitive_Type}, // prob will go in RTTI eventually...
	.TypeID = {name = "TypeID", kind = .Primitive_Type, namespace = .RTTI},
	.Any = {name = "Any", kind = .Primitive_Type, namespace = .RTTI},

	// Annotations
	.Anno_Doc = {name = "doc", kind = .Annotation},
	.Anno_Backing = {name = "backing", kind = .Annotation},
	.Anno_Deprecated = {name = "deprecated", kind = .Annotation},
	.Anno_Pure = {name = "pure", kind = .Annotation},
	.Anno_Layout = {name = "layout", kind = .Annotation},
	.Anno_Diverges = {name = "diverges", kind = .Annotation},

	// Functions
	.Abs = {name = "abs", kind = .Callable},
	.Min = {name = "min", kind = .Callable},
	.Max = {name = "max", kind = .Callable},
	.Len = {name = "len", kind = .Callable},
	.Cap = {name = "cap", kind = .Callable},
	.Shape = {name = "shape", kind = .Callable},
	.Count = {name = "count", kind = .Callable},
	.Type_Size = {name = "sizeof", kind = .Callable},

	// = core::unsafe =
	.RawPtr = {namespace = .Unsafe, name = "RawPtr", kind = .Primitive_Type},
	.Pointer = {namespace = .Unsafe, name = "Pointer", kind = .Parametric_Type},
	.PtrAdd = {namespace = .Unsafe, name = "ptr_add", kind = .Callable},
	.PtrCast = {namespace = .Unsafe, name = "ptr_cast", kind = .Callable},
	.Transmute = {namespace = .Unsafe, name = "transmute", kind = .Callable},

	// = clib =
	.C_stdout = {namespace = .CLib, name = "stdout", kind = .Variable},
	.C_stderr = {namespace = .CLib, name = "stderr", kind = .Variable},
	.C_stdin = {namespace = .CLib, name = "stdin", kind = .Variable},
}

_builtins: [Builtin_Namespace]map[Identifier]^Builtin

initialize :: proc() {
	for &b in _builtins {
		b = make(map[Identifier]^Builtin)
	}

	for &builtin, id in BUILTINS {
		builtin.id = id

		fmt.assertf(
			builtin.name not_in _builtins[builtin.namespace],
			"duplicate %s builtin name %q",
			builtin.namespace,
			builtin.name,
		)
		_builtins[builtin.namespace][builtin.name] = &builtin
	}
}

builtin_lookup :: proc(name: Identifier) -> Symbol {
	if builtin, ok := _builtins[.Prelude][name]; ok {
		return builtin
	}
	return nil
}
