# Primitive Types

This document outlines the expected observable semantics of each primitive type.

# Numeric Types

Numeric types support all standard mathematical operators

The zero value is as you would expect, which must be represented as all bits set to zero

All numeric types may be explicitly converted between one another via casts, even when such a conversion would lose precision. Explicit casts emit an `OverflowError` if the destination type cannot hold the magnitude of the original value.

Numeric types additionally support all implicit conversions which can losslessly represent all possible values of the original type

## Compile-time numerics

Numbers at compile time should be stored as losslessly as possible (e.g. rationals/BigRat/Fraction).

When materializing into `Decimal(digits, scale)`, rational flex-values are rounded according to the decimal rounding rules. Decimal flex-values, including decimal literals and the results of addition, subtraction, and multiplication on them, must be exactly representable at the destination scale; otherwise explicit narrowing is required.

When an irrational number is demanded by some calculation, the result must have at least as much precision as the input values, or a double-precision float, whichever is more precise.

## Integers

- The standard integer `Int` is a bounded mathematical integer with a large practical range.
	- overflow and underflow are checked and will panic
		- this is also the case on release builds by default
	- the size is 64 bits or the size of a standard machine register, whichever is larger. On most hardware, this is 64 bits, but theoretically this could be 128 bits or 256 bits on some theoretical CPU with registers that size.
	- even though these are register-sized on most platforms and their size is known at compile time, intrinsics for wrapped and saturating arithmetic are not defined for `Int`
		- however, checked arithmetic *is* available if you want to handle edge cases instead of panicking.
- Sized machine integers (`Int64`, `UInt32`, etc...) behave as expected for machine integers
	- overflow and underflow wrap, as specifying the size is taken as consent for wrapping behavior
	- you can opt-in to other behaviors (checked, saturating, trapping) via intrinsics

The safe standard `Int` requires explicit conversion to and from the sized machine integers

### Operator Semantics

All mathematical operators except for `/` are defined for integers. The operator you are looking for is `//`, the truncated-division operator. Requiring you to opt into truncated division instead of silently truncating helps to prevent subtle logic bugs and surprises.

## Decimals

Decimals are intended as the "business" and "accounting" numeric type, with statically-known precision and scale.

The Decimal types are:
- `Decimal(digits, scale)`: Signed fixed point decimal with enough storage for at least `digits` significant  digits and exactly `scale` of those digits after the decimal point
	- stored in the smallest power-of-two sized machine integer that will fit that many digits
		- if no standard machine integer will fit it, it overflows into a multi-word integer (e.g. Int128) with the smallest number of 64-bit legs that will hold the desired range
		- requesting more digits than can fit in an i64 (i.e. 18 digits) will emit a diagnostic warning to alert the user that operations on it may be slower than expected
	- `digits` must be a compile-time known positive integer within [1, 76]
		- 76 is chosen because it is the number of decimal digits that could be held by an i256
	- `scale` must be a compile-time known integer within [-76, 76]
		- negative `scale` and `scale > digits` are both well-formed and allowed
	- Intermediate values of decimal arithmetic must hold the digits and scale that would result from maximum values in either operand. The compiler is free to use a smaller machine integer than would normally be expected by the digit count (e.g. a Decimal(19, 3) in an i64) if it can definitively prove the value would never exceed the bounds of the machine integer
		- if an intermediate result cannot fit within the 76 digits, it may produce a compiler error. The compiler may allow use of the headroom past 76 decimal digits in an i256 for intermediate values as long as it can prove all possible value would fit.
	- Narrowing is an explicit operation required to fit results back into a narrower type than was produced by an expression. Trying to assign a value that possibly wouldn't fit losslessly in the destination without defining how to narrow it is a compile-time error.

Floating point decimal and arbitrary precision decimal are not primitive types, as they do not have widespread support on consumer hardware.

### Operator Semantics

Addition and subtraction both widen intermediate results to something slightly larger than the largest magnitude

Multiplication widens into the sum of the digits and the sum of the scale

Division is only defined if the destination defines a Decimal with scale that is at least as large as the largest scale of the two operands.

Remainder and modulo narrow into the magnitude of the divisor/modulus and the larger precision


## Binary Floats

Floats are inaccessible in the prelude namespace and exposed via `core:float`. As useful as they are, they have some non-obvious subtleties to them which trip up many programmers and silently make programs incorrect. By placing them out of reach of the prelude namespace, it helps to add some friction so that programmers are more inclined to reach for the tools that are more likely to be correct. Use floats only when you know for sure you need them.

- `Real64`
- `Real32`
- `Real16`

Their unusual naming is intentional to highlight their somewhat surprising behavior and steer users toward using `Decimal(digits, scale)` types when that will suffice.

### Operator Semantics

All mathematical binary operators are supported for binary floats except for `==` and `!=`. These have been known to surprise programmers for a variety of reasons: `0.1 + 0.2 != 0.3` is one of those classic examples but there's also `NaN != NaN` and some other nuances.

This additionally means that floats are not allowed to be the keys of a map.

if you would like to opt into the conventional equality operator, with all of its sharp edges, it is available as the `ieee_equal` function in `core:float`. Otherwise, you may prefer one of the approximate equality functions:

```kerrek
float.approx_equal(0.1f + 0.2f, 0.3f, 0.000001f);  \\ values are within 0.000001f of each other
float.approx_equal_ulp(0.1f + 0.2f, 0.3f, 3);  \\ values are within 3 ulps
float.round_equal(0.1f + 0.2f, 0.3f, 3);  \\ would round to the same decimal value with 3 digits after the decimal point
float.trunc_equal(0.1f + 0.2f, 0.3f, 3);  \\ would truncate to the same decimal value with 3 digits after the decimal point
```

Or possibly you may even want:

```kerrek
float.bits_equal(0.1f + 0.2f, 0.3f);  \\ the bit pattern is exactly the same; 0 != -0 in this case
float.ieee_equal(0.1f + 0.2f, 0.3f);  \\ equality as defined by IEEE 754, including NaN != NaN
```

# Non-Numeric Types

These types do not support any form of implicit conversion between each other

## Boolean

Has two values, `true` and `false`, following all standard expectations of boolean logic

The zero value is `false`

Booleans within structs may be no larger than 8 bits

### Operator Semantics

Booleans support the logic operators `and`, `or`, and `not`

Booleans support equality operators `==` and `!=`, but not the other four comparison operators

They also support multiplication with any other type that has a well-defined and valid zero value:

- true \* x -> x
- x \* true -> x
- false \* x -> (the zero value of the same type as x)
- x \* false -> (the zero value of the same type as x)

## String

Strings have value semantics and behave like values under all conditions which do not sidestep normal safety guarantees. Whether that is managed via small string optimization, immutability, or aggressive copying is considered an implementation detail, however implementations *should* aim to optimize Strings as much as possible. The exact tradeoffs made over minimizing copying vs avoiding keeping large string buffers alive is left to the implementation.

- The zero value is the empty string, and a fully zeroed struct representing a string value must be an empty string.
	- fully-zero does not need to be the only possible representation of the empty string
- Strings are assumed to be UTF-8 encoded.
- Strings may contain null bytes.
- Strings may contain invalid UTF-8 sequences.
- Two Strings are considered equal if they are the same length and contain the same sequence of bytes
- Iterating over a string *must* yield runes at each step, and must return each rune in the string.
	- If any invalid UTF-8 sequences are encountered during iteration, the Unicode replacement character (U+FFFD) should be yielded
- An index n into a string corresponds to the nth UTF-8 byte, and the return value of said indexing operation is of type Byte
- The result of `len` corresponds to the size of the buffer, not the number of codepoints in a string.
- String slicing *may* create a copy of part of the string buffer
- String slicing which does not copy *must* ensure the source buffer outlives the slice
- String concatenation via the `+` operator is only allowed at compile-time for string values known at compile time.

## Rune

A rune represents a single unicode codepoint and is able to represent values from U+0000 to U+10FFFF, inclusive

The zero value is U+0000

Runes are stored in 32 bits i.e. 4 bytes

### Operator Semantics

Runes are fully comparable, supporting all six comparison operators.

All other operations are not allowed


## Byte

A byte is a single 8-bit value without numeric semantics. It can be converted to and from numeric types and accepts both integer and rune literals (and folded constants) within range.

The zero value is 0x00

### Operator Semantics

Bytes are fully comparable, supporting all six comparison operators.

All other operations are not allowed


# Truthiness

Of the primitive types, only booleans are allowed in contexts that require booleans.

All values with a zero value of `nil` additionally implicitly convert to boolean.
