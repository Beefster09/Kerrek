package diagnostics

import "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:reflect"


Code :: enum {
	// A placeholder code used when no other diagnostic code fits the situation.
	TBD,
	// == Lexer diagnostics ==

	// A rune literal does not contain a code point.
	Empty_Rune,
	// An escape sequence is unknown or malformed.
	Invalid_Escape,
	// The source contains a malformed numeric literal.
	Invalid_Number_Literal,
	// A numeric literal and identifier are not separated by whitespace.
	Number_Followed_By_Identifier,
	// A rune literal is missing its closing single quote.
	Unclosed_Rune,
	// A string literal is missing its closing quote or quotes.
	Unclosed_String,

	// == Parser diagnostics ==

	// A standalone semicolon forms an empty statement.
	Empty_Statement,
	// generics were found in a place where they are not normally valid
	Invalid_Generic_Type,
	// An import is basically syntactically valid but doesn't make sense
	Malformed_Import,
	// The source does not conform to the language grammar.
	Syntax_Error,

	// == Resolver diagnostics ==

	// A declaration reuses the name of a builtin.
	Builtin_Shadowing,
	// A declaration shadows an outer name in a way that is likely accidental.
	Dubious_Shadowing,
	// A package-level name is defined more than once.
	Duplicate_Global,
	// A local, parameter, return, or annotation parameter name is repeated.
	Duplicate_Local,
	// An import collides with another import or a defined name.
	Import_Conflict,
	// An imported package or module cannot be loaded.
	Import_Not_Found,
	// A name resolves at first, but its remaining field path does not.
	Incomplete_Resolution,
	// Cannot find a library collection with the given name
	Invalid_Library_Collection,
	// A field is accessed on a symbol kind that cannot have a namespace.
	Invalid_Namespace_Access,
	// A referenced name or qualified-name component cannot be found.
	Unresolved_Name,

	// == Semantic analysis diagnostics ==

	// An annotation receives the wrong number of arguments.
	Annotation_Arity_Mismatch,
	// A value's type does not match a function parameter.
	Argument_Type_Mismatch,
	// A function argument has units incompatible with its parameter.
	Argument_Unit_Mismatch,
	// An assignment receives the wrong number of values.
	Assignment_Arity_Mismatch,
	// A rhs expression is not assignable to its corresponding lhs expression
	Assignment_Type_Mismatch,
	// A binary operator is not defined for the type(s)
	Binop_Not_Defined,
	// A function call passes the wrong number of values.
	Call_Arity_Mismatch,
	// A flexible value cannot be assigned a concrete type in this context.
	Cannot_Infer_Type,
	// A flexible value cannot be materialized to the target concrete type.
	Cannot_Materialize_Value,
	// Declarations form a recursive dependency cycle.
	Cyclical_Dependency,
	// The expression context requires a destination result scale
	Decimal_Result_Scale_Required,
	// a cast is technically valid but should be represented another way
	Dubious_Cast,
	// The requested decimal scale is possibly lower than would be expected by its context
	Dubious_Decimal_Scale,
	// A parameter is passed more than once.
	Duplicate_Argument,
	// The entry point accepts parameters.
	Entry_Point_Has_Parameters,
	// The entry point returns values.
	Entry_Point_Returns_Values,
	// A context requires exactly one value.
	Expected_Single_Value,
	// a fail statement has the wrong number of values
	Fail_Arity_Mismatch,
	// a fail statement has the wrong type of value
	Fail_Type_Mismatch,
	// a fail statement was present in an infallible function
	Failed_Infallible_Function,
	// The entry point is fallible.
	Fallible_Entry_Point,
	// the incorrect number of index dimensions were provided
	Index_Dimension_Mismatch,
	// An applied annotation name does not denote an annotation.
	Invalid_Annotation_Name,
	// An annotation cannot be applied to the declaration it annotates.
	Invalid_Annotation_Target,
	// A fixed array has an invalid shape
	Invalid_Array_Shape,
	// An expression is not valid as a left-side expression of an assignment
	Invalid_Assign_Destination,
	// A capability expression refers to something that is not a capability.
	Invalid_Capability,
	// the requested cast is not valid
	Invalid_Cast,
	// An expression is not valid as a condition
	Invalid_Condition,
	// A Decimal type specifies an invalid number of digits.
	Invalid_Decimal_Digits,
	// A Decimal type specifies a scale outside the supported range.
	Invalid_Decimal_Scale,
	// more than one dimension spread appeared in an index-of expression
	Invalid_Dimension_Spread,
	// the given field name is not a valid member of the expression
	Invalid_Field_Access,
	// an index-of expression is not valid for the base collection
	Invalid_Index_Of,
	// a loop control variable is not valid for this kind of loop
	Invalid_Loop_Control_Variable,
	// a range loop is not valid
	Invalid_Loop_Range,
	// A named argument was given where named arguments are not allowed.
	Invalid_Named_Argument,
	// An expression that returns no values was used in a context where values are expected
	Invalid_Nullary_Expression,
	// A type argument has an invalid value or cannot be evaluated at compile time.
	Invalid_Type_Argument,
	// A type name does not resolve to a type.
	Invalid_Type_Name,
	// A symbol cannot be used as a type tag.
	Invalid_Type_Tag,
	// A unit conversion factor is not a valid compile-time numeric value.
	Invalid_Unit_Conversion_Factor,
	// A unit conversion references a target that is not a unit.
	Invalid_Unit_Conversion_Target,
	// A unit exponent is not valid for exponentiation.
	Invalid_Unit_Exponent,
	// A name does not denote a unit.
	Invalid_Unit_Name,
	// An operator cannot combine the supplied units.
	Invalid_Unit_Operation,
	// A unit reinterpretation specifies an invalid target unit.
	Invalid_Unit_Reinterpretation,
	// A decimal type was defined or inferred to require more than 64 bits
	Large_Decimal,
	// a poison node was left over in an otherwise valid HIR
	Leftover_Poison,
	// The entry package does not define a main function.
	Missing_Entry_Point,
	// A parametric type is used without its required arguments.
	Missing_Type_Arguments,
	// A variable declaration omits a required type.
	Missing_Variable_Type,
	// Named arguments are used with a callee whose parameters are not statically known.
	Named_Argument_Requires_Static_Callee,
	// A call-style cast receives a named argument.
	Named_Cast_Argument,
	// A type argument is passed by name where only positional arguments are allowed.
	Named_Type_Argument,
	// An operand's type has no zero value required by the operation.
	Nonzeroable_Operand,
	// A variable's type has no zero value where one is required.
	Nonzeroable_Variable,
	// An expression or symbol is not callable.
	Not_Callable,
	// The value needed to be known at compile time, but wasn't
	Not_Compile_Time_Known,
	// a value that is not a pointer of a known type was attempted to be dereferenced
	Not_Dereferenceable,
	// Type arguments are applied to a type that is not parametric.
	Not_Parametric_Type,
	// A return statement produces the wrong number of values.
	Return_Arity_Mismatch,
	// A returned value's type does not match the function signature.
	Return_Type_Mismatch,
	// A symbol cannot be passed as a function argument.
	Symbol_Not_Argument,
	// A symbol cannot be used as a constant definition's value.
	Symbol_Not_Constant,
	// A symbol cannot be used as an operator operand.
	Symbol_Not_Operand,
	// A symbol cannot be used as a runtime or compile-time value.
	Symbol_Not_Value,
	// A parametric type receives the wrong number of arguments.
	Type_Argument_Count_Mismatch,
	// A global variable is declared unbound.
	Unbound_Global_Variable,
	// A unit exponent cannot be represented by the compiler.
	Unit_Exponent_Not_Representable,
	// Two values have incompatible units.
	Unit_Mismatch,
	// A named argument does not match a parameter.
	Unknown_Named_Argument,
	// An unnamed argument was passed after a named one
	Unnamed_Arg_After_Named_Arg,
	// a foreign function was defined without a name
	Unnamed_Foreign_Function,
	// A unary operator is not defined for the type
	Unop_Not_Defined,
	// An expression produces a value that isn't used
	Unused_Value,

	// == MISC ==

	// this part of the compiler is not yet implemented
	Not_Implemented,

	// == TEST ==

	// A test-only diagnostic used to exercise diagnostic reporting.
	Test,
}

Code_Metadata :: struct {
	origin:        Origin,
	category:      Category,
	default_level: Level,
	stable_id:     string,
	summary:       string,
	description:   string,
}

@(rodata)
CODE_METADATA := [Code]Code_Metadata {
	.TBD = {
		summary = "A placeholder code used when no other diagnostic code fits the situation.",
		stable_id = "K????",
	},
	// Lexer diagnostics
	.Empty_Rune = {
		origin = .Lexer,
		default_level = .Error,
		summary = "A rune literal does not contain a code point.",
	},
	.Invalid_Escape = {
		origin = .Lexer,
		default_level = .Error,
		summary = "An escape sequence is unknown or malformed.",
	},
	.Invalid_Number_Literal = {
		origin = .Lexer,
		default_level = .Error,
		summary = "The source contains a malformed numeric literal.",
	},
	.Number_Followed_By_Identifier = {
		origin = .Lexer,
		category = .Style,
		default_level = .Warning,
		summary = "A numeric literal and identifier are not separated by whitespace.",
	},
	.Unclosed_Rune = {
		origin = .Lexer,
		default_level = .Error,
		summary = "A rune literal is missing its closing single quote.",
	},
	.Unclosed_String = {
		origin = .Lexer,
		default_level = .Error,
		summary = "A string literal is missing its closing quote or quotes.",
	},

	// Parser diagnostics
	.Empty_Statement = {
		origin = .Parser,
		default_level = .Notice,
		summary = "A standalone semicolon forms an empty statement.",
	},
	.Invalid_Generic_Type = {
		origin = .Parser,
		default_level = .Error,
		summary = "generics were found in a place where they are not normally valid",
	},
	.Malformed_Import = {
		origin = .Parser,
		default_level = .Error,
		summary = "An import is basically syntactically valid but doesn't make sense",
	},
	.Syntax_Error = {
		origin = .Parser,
		default_level = .Error,
		summary = "The source does not conform to the language grammar.",
	},

	// Resolver diagnostics
	.Builtin_Shadowing = {
		origin = .Resolution,
		default_level = .Notice,
		summary = "A declaration reuses the name of a builtin.",
	},
	.Dubious_Shadowing = {
		origin = .Resolution,
		category = .Dubious,
		default_level = .Warning,
		summary = "A declaration shadows an outer name in a way that is likely accidental.",
	},
	.Duplicate_Global = {
		origin = .Resolution,
		default_level = .Error,
		summary = "A package-level name is defined more than once.",
	},
	.Duplicate_Local = {
		origin = .Resolution,
		default_level = .Error,
		summary = "A local, parameter, return, or annotation parameter name is repeated.",
	},
	.Import_Conflict = {
		origin = .Resolution,
		default_level = .Error,
		summary = "An import collides with another import or a defined name.",
	},
	.Import_Not_Found = {
		origin = .Resolution,
		default_level = .Error,
		summary = "An imported package or module cannot be loaded.",
	},
	.Incomplete_Resolution = {
		origin = .Resolution,
		default_level = .Error,
		summary = "A name resolves at first, but its remaining field path does not.",
	},
	.Invalid_Library_Collection = {
		origin = .Resolution,
		default_level = .Error,
		summary = "Cannot find a library collection with the given name",
	},
	.Invalid_Namespace_Access = {
		origin = .Resolution,
		default_level = .Error,
		summary = "A field is accessed on a symbol kind that cannot have a namespace.",
	},
	.Unresolved_Name = {
		origin = .Resolution,
		default_level = .Error,
		summary = "A referenced name or qualified-name component cannot be found.",
	},

	// Semantic analysis diagnostics
	.Annotation_Arity_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An annotation receives the wrong number of arguments.",
	},
	.Argument_Type_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A value's type does not match a function parameter.",
	},
	.Argument_Unit_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A function argument has units incompatible with its parameter.",
	},
	.Assignment_Arity_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An assignment receives the wrong number of values.",
	},
	.Assignment_Type_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A rhs expression is not assignable to its corresponding lhs expression",
	},
	.Binop_Not_Defined = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A binary operator is not defined for the type(s)",
	},
	.Call_Arity_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A function call passes the wrong number of values.",
	},
	.Cannot_Infer_Type = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A flexible value cannot be assigned a concrete type in this context.",
	},
	.Cannot_Materialize_Value = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A flexible value cannot be materialized to the target concrete type.",
	},
	.Cyclical_Dependency = {
		origin = .Semantic,
		default_level = .Error,
		summary = "Declarations form a recursive dependency cycle.",
	},
	.Decimal_Result_Scale_Required = {
		origin = .Semantic,
		default_level = .Error,
		summary = "The expression context requires a destination result scale",
	},
	.Dubious_Cast = {
		origin = .Semantic,
		default_level = .Warning,
		summary = "a cast is technically valid but should be represented another way",
	},
	.Dubious_Decimal_Scale = {
		origin = .Semantic,
		default_level = .Warning,
		summary = "The requested decimal scale is possibly lower than would be expected by its context",
	},
	.Duplicate_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A parameter is passed more than once.",
	},
	.Entry_Point_Has_Parameters = {
		origin = .Semantic,
		default_level = .Error,
		summary = "The entry point accepts parameters.",
	},
	.Entry_Point_Returns_Values = {
		origin = .Semantic,
		default_level = .Error,
		summary = "The entry point returns values.",
	},
	.Expected_Single_Value = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A context requires exactly one value.",
	},
	.Fail_Arity_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a fail statement has the wrong number of values",
	},
	.Fail_Type_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a fail statement has the wrong type of value",
	},
	.Failed_Infallible_Function = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a fail statement was present in an infallible function",
	},
	.Fallible_Entry_Point = {
		origin = .Semantic,
		default_level = .Error,
		summary = "The entry point is fallible.",
	},
	.Index_Dimension_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "the incorrect number of index dimensions were provided",
	},
	.Invalid_Annotation_Name = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An applied annotation name does not denote an annotation.",
	},
	.Invalid_Annotation_Target = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An annotation cannot be applied to the declaration it annotates.",
	},
	.Invalid_Array_Shape = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A fixed array has an invalid shape",
	},
	.Invalid_Assign_Destination = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An expression is not valid as a left-side expression of an assignment",
	},
	.Invalid_Capability = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A capability expression refers to something that is not a capability.",
	},
	.Invalid_Cast = {
		origin = .Semantic,
		default_level = .Error,
		summary = "the requested cast is not valid",
	},
	.Invalid_Condition = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An expression is not valid as a condition",
	},
	.Invalid_Decimal_Digits = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A Decimal type specifies an invalid number of digits.",
	},
	.Invalid_Decimal_Scale = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A Decimal type specifies a scale outside the supported range.",
	},
	.Invalid_Dimension_Spread = {
		origin = .Semantic,
		default_level = .Error,
		summary = "more than one dimension spread appeared in an index-of expression",
	},
	.Invalid_Field_Access = {
		origin = .Semantic,
		default_level = .Error,
		summary = "the given field name is not a valid member of the expression",
	},
	.Invalid_Index_Of = {
		origin = .Semantic,
		default_level = .Error,
		summary = "an index-of expression is not valid for the base collection",
	},
	.Invalid_Loop_Control_Variable = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a loop control variable is not valid for this kind of loop",
	},
	.Invalid_Loop_Range = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a range loop is not valid",
	},
	.Invalid_Named_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A named argument was given where named arguments are not allowed.",
	},
	.Invalid_Nullary_Expression = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An expression that returns no values was used in a context where values are expected",
	},
	.Invalid_Type_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A type argument has an invalid value or cannot be evaluated at compile time.",
	},
	.Invalid_Type_Name = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A type name does not resolve to a type.",
	},
	.Invalid_Type_Tag = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A symbol cannot be used as a type tag.",
	},
	.Invalid_Unit_Conversion_Factor = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A unit conversion factor is not a valid compile-time numeric value.",
	},
	.Invalid_Unit_Conversion_Target = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A unit conversion references a target that is not a unit.",
	},
	.Invalid_Unit_Exponent = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A unit exponent is not valid for exponentiation.",
	},
	.Invalid_Unit_Name = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A name does not denote a unit.",
	},
	.Invalid_Unit_Operation = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An operator cannot combine the supplied units.",
	},
	.Invalid_Unit_Reinterpretation = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A unit reinterpretation specifies an invalid target unit.",
	},
	.Large_Decimal = {
		origin = .Semantic,
		default_level = .Warning,
		summary = "A decimal type was defined or inferred to require more than 64 bits",
	},
	.Leftover_Poison = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a poison node was left over in an otherwise valid HIR",
		stable_id = "KPSN0",
	},
	.Missing_Entry_Point = {
		origin = .Semantic,
		default_level = .Error,
		summary = "The entry package does not define a main function.",
	},
	.Missing_Type_Arguments = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A parametric type is used without its required arguments.",
	},
	.Missing_Variable_Type = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A variable declaration omits a required type.",
	},
	.Named_Argument_Requires_Static_Callee = {
		origin = .Semantic,
		default_level = .Error,
		summary = "Named arguments are used with a callee whose parameters are not statically known.",
	},
	.Named_Cast_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A call-style cast receives a named argument.",
	},
	.Named_Type_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A type argument is passed by name where only positional arguments are allowed.",
	},
	.Nonzeroable_Operand = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An operand's type has no zero value required by the operation.",
	},
	.Nonzeroable_Variable = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A variable's type has no zero value where one is required.",
	},
	.Not_Callable = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An expression or symbol is not callable.",
	},
	.Not_Compile_Time_Known = {
		origin = .Semantic,
		default_level = .Error,
		summary = "The value needed to be known at compile time, but wasn't",
	},
	.Not_Dereferenceable = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a value that is not a pointer of a known type was attempted to be dereferenced",
	},
	.Not_Parametric_Type = {
		origin = .Semantic,
		default_level = .Error,
		summary = "Type arguments are applied to a type that is not parametric.",
	},
	.Return_Arity_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A return statement produces the wrong number of values.",
	},
	.Return_Type_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A returned value's type does not match the function signature.",
	},
	.Symbol_Not_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A symbol cannot be passed as a function argument.",
	},
	.Symbol_Not_Constant = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A symbol cannot be used as a constant definition's value.",
	},
	.Symbol_Not_Operand = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A symbol cannot be used as an operator operand.",
	},
	.Symbol_Not_Value = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A symbol cannot be used as a runtime or compile-time value.",
	},
	.Type_Argument_Count_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A parametric type receives the wrong number of arguments.",
	},
	.Unbound_Global_Variable = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A global variable is declared unbound.",
	},
	.Unit_Exponent_Not_Representable = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A unit exponent cannot be represented by the compiler.",
	},
	.Unit_Mismatch = {
		origin = .Semantic,
		default_level = .Error,
		summary = "Two values have incompatible units.",
	},
	.Unknown_Named_Argument = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A named argument does not match a parameter.",
	},
	.Unnamed_Arg_After_Named_Arg = {
		origin = .Semantic,
		default_level = .Error,
		summary = "An unnamed argument was passed after a named one",
	},
	.Unnamed_Foreign_Function = {
		origin = .Semantic,
		default_level = .Error,
		summary = "a foreign function was defined without a name",
	},
	.Unop_Not_Defined = {
		origin = .Semantic,
		default_level = .Error,
		summary = "A unary operator is not defined for the type",
	},
	.Unused_Value = {
		origin = .Semantic,
		default_level = .Warning,
		summary = "An expression produces a value that isn't used",
	},

	// MISC
	.Not_Implemented = {
		origin = .Unknown,
		default_level = .Error,
		summary = "this part of the compiler is not yet implemented",
	},

	// TEST
	.Test = {
		origin = .Resolution,
		default_level = .Notice,
		summary = "A test-only diagnostic used to exercise diagnostic reporting.",
		stable_id = "KTEST",
	},
}

_fmt_code :: proc(fi: ^fmt.Info, arg: any, verb: rune) -> bool {
	assert(arg.id == Code)
	switch verb {
	case 'v':
		fmt.fmt_enum(fi, arg, verb)
	case 's':
		code := (cast(^Code)arg.data)^
		meta := CODE_METADATA[code]
		stable_id := meta.stable_id
		if stable_id == "" {
			stable_id = reflect.enum_name_from_value(code) or_else "???"
		}
		fmt.fmt_string(fi, stable_id, verb)
	case:
		return false
	}
	return true
}

_marshal_code :: proc(w: io.Stream, v: any, opt: ^json.Marshal_Options) -> json.Marshal_Error {
	assert(v.id == Code)
	code := (cast(^Code)v.data)^
	meta := CODE_METADATA[code]
	stable_id := meta.stable_id
	if stable_id == "" {
		stable_id = reflect.enum_name_from_value(code) or_else "???"
	}
	return json.marshal_to_writer(w, stable_id, opt^)
}
