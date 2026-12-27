# Units

Units describe what a numeric value measures. They are checked separately from
the numeric type, so values with the same representation can still have
different units.

## Declaring units

`unit name;` declares a base unit. A base unit has its own identity and does
not imply a relationship to another base unit.

```kerrek
unit meter;
unit second;
```

An alias gives another name to a unit or defines a compound unit:

```kerrek
unit m = meter;
unit velocity = meter per second;
```

Compound units multiply adjacent components. `per` puts the remaining
components in the denominator, and `^` gives a component an integer or
rational exponent. `1` is the dimensionless unit.

## Unit conversions

A unit declaration may list conversions to or from other units. Each rule
specifies a multiplier, divisor, or both; factors can be numeric literals or
named numeric constants.

```kerrek
unit minute {
    to second: * 60;
}
```

`to` describes conversion from the declared unit to the named unit, while
`from` describes conversion in the other direction. Conversion rules are
directed. Aliases have the same canonical unit as their target.

## Annotating values

Put a unit after `|` in a variable or constant declaration, or in a function
parameter or result type.

```kerrek
let distance: Real64 | #meter = 12;
func speed(distance: Real64 | meter, time: Real64 | second) -> Real64 | meter per second {
    return distance / time;
}
```

In local declarations, `| _` leaves the unit flexible for inference. Omitting
the unit annotation also infers the unit from an initializer. `| nil` means
the value has no unit. A flexible unit can match a concrete unit during
inference; a unitless value is distinct from a value measured in a base unit.

## Unit-aware operations

Addition, subtraction, remainder, modulo, and comparisons require matching
units. Multiplication combines units, and division subtracts the denominator's
unit exponents. Raising a measured value to a power requires a compile-time
known, unitless integer exponent. Bitwise operations require unitless values.

For example, multiplying a length by a length produces an area, and dividing
a length by a time produces a speed. Unit expressions that reduce to the same
base-unit exponents are treated as the same unit, regardless of the aliases
used to write them.
