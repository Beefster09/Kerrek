# `if`/`else`

if, else if, and else blocks require a boolean or nullable as the condition

the condition is not parenthesized, but the braces are mandatory:

```kerrek
if some_pointer { \\ not nil
    fmt.println("pointer is not nil");
} else if another_condition and yet_another {
    fmt.println("both are true");
} else {
    fmt.println("fallback condition");
}
```

# `switch`/`case`

You can `switch` on any singular value. There is no opening brace before the cases. Every `case` requires braces:

```kerrek
switch some_enum
case .One {
    return x;
}
case .Two {
    return y;
}
case .Three {
    return z;
}
```

Each case is a distinct scope and there is no fallthrough. `break` *does not bind to the switch*.

# Loops

Loops are denoted with the `loop` keyword. There are 5 loop forms.


## Range Loops

```kerrek
loop item in 0 ..< 10 {
    \\ bounded loop over exclusive range
}
loop item in 1 ..= 10 {
    \\ bounded loop over inclusive range
}
loop item in 0 ..= 7000 by 7 {
    \\ bounded loop with interval
}
loop item in 0 ..< math.TAU * math.E by math.GOLDEN_RATIO / math.PI {
    \\ bounded loop with reals by interval
}
```

`..<` and `..=` ranges support integer, Rune, and Byte values; and Real and Decimal types if an interval is explicitly given.

Even though Rune and Byte do not normally support addition, they are perfectly valid to iterate with a range loop.

## Iterable Loops

```kerrek
loop item in 10 {
    \\ equivalent to loop item in 0 ..< 10
}
loop item in some_slice {
    \\ bounded loop over a slice without the index
}
loop i, item in some_slice {
    \\ bounded loop over a slice with the index
}
loop key, value in some_map {
    \\ bounded loop over map
}
```

Iterable loops iterate over collections, with an optional index

An integer or byte in place of the collection is syntactic sugar for an exclusive range starting at 0

## Step-Before Loops

```kerrek
loop
    step let item = next_item(&iterator),
    while item,
{
    \\ the "while (item = next())" loop, but without making assignment an expression
    \\ the step clause runs before the first while clause, and on each iteration
    \\ the step clause may, but does not have to, declare variables in this position
}
```

## Step-After Loops

```kerrek
loop
    let i = 1,
    while i < 256,
    step i *= 2,
{
    \\ the "3-clause for" loop
}
```

## Test-After Loops

```kerrek
loop {
    \\ the "do while" loop
} while after_condition;
```

## Unconditional Loops

```kerrek
loop {
    \\ unconditional loop
}
```
