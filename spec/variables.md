# Variables

`let` declares a runtime variable

Variable declarations may omit their type if they have been assigned an initial value

Variable declarations may omit their initial value if they are given a type with a well-defined zero value

You may also defer variable initialization using the ellipsis `...` as long as you have declared a type, which may be necessary if its type doesn't have a well-defined zero value. It is an error to access the variable if it might possibly be unbound.

```kerrek
let inferred = 123;
let zeroable: Integer(9);
let uninitialized: SomeEnum = ...;
```

## Type inference with flexibly typed values

- A plain numeric literal in hex, octal, or binary is inferred as `UInt64`
- An expression made of integer literals and no fractional division (truncated division is ok) is inferred as `Int`
- Fractional decimal literals are inferred as `Decimal(18, x)`, where `x` is the number of digits after the decimal point, assuming there are no more than 18 provided digits
- Hex float literals are inferred as `Real64`
- Any other numeric value *cannot be inferred*

- String literals are inferred as `String`
- Rune literals are inferred as `Rune`
- `true` and `false` are inferred as `Boolean`
- `nil` and `zero` cannot be inferred

# Constants

`const` declares a compile-time known constant

Constants *may* be omit their type, meaning their value will implicitly flex into whatever type is needed as long as it is compatible with the destination, unless the value expression evaluates to a singular well-defined type. If the constant value needs to be used to infer a type, then the inferred type should be the same as if the constant were replaced with the expression that defines its value

```kerrek
const PI = 3.141592653589793238;
const FLASK = "You can't get ye flask";
```

# "Weird" Identifiers

Constants, variables, functions, and anything else with a name can be given names that overlap with keywords by escaping the identifier with backticks. This additionally allows a variety of other characters in identifiers, such as emojis. Anything other than space characters, punctuation, control characters, enclosing marks, or ascii characters normally allowed in identifiers are valid within "weird" identifiers.

```kerrek
let `const` = "var";
let `😃` = 123;
```
