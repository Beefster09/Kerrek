# Kerrek

An experimental new programming language that tries to make "correct" the path of least resistance.

[Contribution Guidelines](/CONTRIBUTING.md)

[Features](/features.md)

[WIP Spec](/spec/index.md)

# Language Design Philosophy

The goal of Kerrek is to be a pragmatic balance of features that prioritizes correctness, runtime speed, compilation speed, and encoding programmer intent, all within a data-oriented and procedural paradigm.

## Priorities: Correct, Auditable, Explicit without Ceremony

Kerrek is not on a mission to squash every possible instance of every bug or entire classes of bugs. It's mathematically impossible to guarantee any nontrivial property about a program, be it memory safety or anything else.

Rather, the goal is provide tools that allow you to encode your assumptions and intent in ways that the compiler can reason about quickly and locally, all with the goal of allowing you to write fast code that you can be reasonably confident is correct. Provide tools that are *good enough* with *low overhead* instead of promising big things like zero-cost abstractions (there is no such thing) or absolute memory safety.

Business bugs are more important than memory safety bugs. One of the core goals is to make semantics obvious enough that a technical non-programmer would be able to audit code and logic for correctness. For instance, an accountant could come in and check that tax is calculated and rounded correctly and wouldn't have to know anything about the finer points of language semantics.

Kerrek is not going to prevent every bug, but I hope to make it easier and more pleasant to write code that is both correct and performant. This language and its runtime aren't going to be as fast as the optimally produced C program and it isn't trying to be. It just wants to help you not trip over yourself, your team, and your AI agents while making programs safer to evolve.

## The path of least resistance is the correct one

There are a lot of really powerful things that computers can do that will shoot you in the foot if you don't understand them.

My goal is to make choosing those powerful things a deliberate decision. You can still shoot yourself in the foot if you want, but there is friction involved.

Dangerous things should look ugly or sketchy, and safe things should look clean and pleasant. The path of least resistance should have the fewest footguns.

## Keep reasoning direct and local

I remember the first bug I ever fixed in my first internship in a Java codebase. 8 hours in the debugger. Following interfaces and complex inheritance graphs all over the place. Nothing was ever as it appeared. Method calls could go damn near anywhere with no rhyme or reason. This is the maze of indirection that OOP creates.

No more of that. No classes. No methods. No implicit overloading. Not even implicit interfaces.

That may sound radical, but the one thing these all have in common is indirection.

There are tools for making interfaces when you absolutely need it, but for everything else, just call a function or use a switch statement. Don't make programmers have to follow crazy dependency injections and inheritance hierarchies across 10 classes just to follow what that one button does.

## Instead of Immutability or Encapsulation ...

In many programs, it's unclear when data can be mutated. It's an implicit understanding that probably lives in one engineer's brain or some comment tucked away in a class definition. So programmers are just defensive about it instead. Immutability. Encapsulation. Defensive copies. All because nobody is sure when it's appropriate to mutate data. We make computers work harder than they really need to copying objects all the time. Frameworks create convoluted "functional" mazes that pretend data doesn't change, when really they've accidentally invented a system of carefully scoped mutation.

Encapsulation tries to address the problem a different way by using getters and setters, but really all that enables is ensuring variants are maintained, all at the cost of awkward method calls or property accessors that hide control flow. You can still call setters at any time, even when it might actually be invalid to do so. Nothing is really protected, and it cost you eight lines of code (counting whitespace and brackets) of pointless ceremony to do it.

Why not dispense with all that ceremony and provide information to the compiler about when it is valid to mutate certain values? Instead of that understanding being tucked away in documentation or some principal engineer's brain, put it in the source code and verify it with the compiler.

## Don't try to guess intent

There can still be some implicit or default behavior, and type inference is a thing; such situations have only one possible interpretation. However, if there is any sort of ambiguity of intent, the compiler should not guess what the programmer means. A compile time error is better than a runtime surprise.

I thought about this for a while, and as much as I wanted to make semicolons optional at the end of the line, there are enough edge cases and possible issues it might invite that I decided to make semicolons required in most cases.

# An aside on AI development

This language is not explicitly or solely designed for LLMs. 2026 (the year I started working on this language) was a year with a lot of different ideas on where programming languages stand relative to AI. It ranged from "English is the new programming language" to "every program will ship with a proof of correctness". I am mindful of how people code with LLMs and the kinds of guardrails they want. On the other hand, I still think it is absolutely critical that code is readable because no amount of guardrails can ensure that the agent implemented what you intended.

I suppose I'm throwing my "prove the code is correct" hat into the ring with some of the features I've designed. However, I aim for a pragmatic level of verification that helps to aid nonlocal reasoning without a tremendous cost to compile time. Context and integration are the main limitations of LLMs and iteration speed helps a lot with agent loops.

## Couldn't a lot of this be a linter?

Units, capabilities, and facts could likely be made into a linter...

However, fixed point decimal has basically zero native support in most mainstream languages, which creates the temptation to reach for a float when dealing with money, which is wrong. The language will probably have a standard arbitrary precision decimal type at some point in the future, but that typically comes with performance penalties and poor ergonomics.

# Status / Roadmap

This compiler is in the early stages of experimentation and finding an identity.

The goal for the first real functional version of the language is a C backend.

The C backend will always be a thing, as it helps to ensure trust by being able to start with a known safe compiler and verifiable source code (though it will be ugly generated code with gotos) and bootstrap from there.
