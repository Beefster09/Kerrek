# Facts and Capabilities

## Capabilities

Capabilities summarize things about the current state of the program and when certain data accesses and function calls are allowed.

Some example use cases:
- Functions that can only be called during certain phases of a game update loop
- Functions that should only be called if the request's current user is an admin

## Facts

Facts describe currently known invariants and properties about a particular value without having to create distinct types for each phase the value might be in or defensively validate because you're not sure. Facts on a value accumulate throughout a function scope using definite branch analysis.

### Declaration

Facts can be declared within a struct:

```kerrek
struct Dragon {
    wingalings: Int;
    beefy_arms: Int;
    beefy_legs: Int;
    fire_breath: Real64;

    fact is_trogor
        if wingalings == 2
        and beefy_arms == 1
        and beefy_legs == 0
    ;
    fact can_burninate;
}
```

Facts can also be declared external to the types they attach to:

```kerrek
fact String::non_empty if len(value) > 0;
fact String::trusted;
fact String::sql_safe from const;
```

The `from const` clause on a fact indicates that compile-time-known values are assumed to satisfy that fact at any site that requires the fact.

`from const` and `if` clauses are mutually exclusive.

### Requirement and Proof

Functions can require parameters to have certain facts known about them

```kerrek
func enter_trogdor_lair(p: Person ~smells_like_peasant ~dressed_like_peasant ~on_fire) {
    \\ implement here
}
```

Functions can also establish facts

```kerrek
func sanitize(s: String) -> String ~sql_safe {}
func validate(data: ComplicatedStruct) -> Bool
    proves data ~valid if result  \\ final syntax might vary
{}
```

Facts with an `if` clause can be established anywhere that the predicate is known to be satisfied.

Facts without an `if` clause are considered "axiomatic", and can only be established by functions defined in the same package that the fact was defined in.
