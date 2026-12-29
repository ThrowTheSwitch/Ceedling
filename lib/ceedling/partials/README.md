# Partials

Partials allow a test to exercise a C module’s features in ways otherwise impossible. Partials copies selected functions and variables out of their home source file and into a file generated just for one test. Selected functions are stripped of `static`, `extern` and `inline`, and variables of `static`, whether the module spells them directly or through a macro. A test can then access the variables and call the functions, and CMock can mock the functions like any other. This not only allows access to functions that previously required source rewrites, but it also allows mocking of individual functions inside a module instead of mocking all functions in a header file. The generated file also carries what the selected functions rely on, such as prototypes of functions defined elsewhere and helpers the module header defines, so the selection compiles and links on its own.

See the detailed documentation for using Partials in `docs/mkdocs/testing-guide/partials/`. This documentation discusses Partials' implementation.

## Where This Fits in a Test Build

Ceedling’s test pipeline drives this subsystem through a handful of stages dedicated to Partials. Those stages read a test’s Partial configuration, preprocess the real header and source files that a test’s Partials depend on, and then generate the Partial files themselves. The stage-by-stage view of that pipeline lives in this codebase’s `test_invoker/` documentation. A module’s original source never links into a test executable, and only a coverage build compiles it, as that documentation describes.

## Choosing Functions With Macros

A test file selects its Partials through macros typically located near the top of the file, such as `TEST_PARTIAL_PRIVATE_MODULE(calculator)`. Each macro names a module and a selection mode.

Four selection modes exist, and each answers a different question about where to start. A public mode begins with every one of the module’s ordinary, non-`static` functions. A private mode begins with every one of the module’s `static` or `inline` functions instead, the header’s helpers included. An accumulate mode begins with nothing at all. A deduct mode begins with everything, public and private alike.

A second macro, `TEST_PARTIAL_CONFIG` or `MOCK_PARTIAL_CONFIG`, can add or remove specific functions by name to the list the macros described above create. A name written plainly, or with a leading `+`, is an addition. A name written with a leading `-` is a subtraction. An accumulate mode has no baseline to subtract from, so subtractions are not allowed there. A deduct mode already starts with everything, so additions are not allowed there either. Both rules exist because either combination would be a contradiction rather than a meaningful instruction.

A single test file can select both a test side and a mock side for the same module, or for two different modules entirely. It is common, for example, to test a module’s public functions directly while mocking one of its private helpers, all from within one test file.

## Reading a Test’s Configuration

Before any real C file is touched, a class called `PartializerConfig` scans a test file’s own source text for the macro calls discussed in the previous section. It works in three passes. The first pass reads every `MODULE` macro and starts a `PartializerConfig::Config` record for each module it names. The second pass reads every `CONFIG` macro and fills in that module’s additions and subtractions. The third pass checks everything the first two passes built. Each `Config` record describes, for one module, what its Partialized test side and mock side should contain. The records describing a module’s files and functions live in a shared module called `Partials`, alongside the rest of this subsystem’s common vocabulary.

This scan enforces a few rules of its own. A `CONFIG` macro must refer to a module already named by an earlier `MODULE` macro, since a configuration with nothing to configure is meaningless. A module’s test side or mock side may only be declared once, since declaring it twice would leave two contradictory instructions in place at once. An accumulate mode with no additions at all is also rejected, since it would describe a Partial with nothing in it.

A further round of checks happens later, once the module’s real functions are known. Every function named in an addition or a subtraction must genuinely exist in the module. No function may be named as both an addition and a subtraction on the same side. And subtractions on a public or private side must actually match that side’s own visibility, since subtracting a private function from a public selection would be removing something that was never there to begin with.

## Extracting the Real Content

Once a module’s configuration is known, a class called `Partializer` locates its real header and source files and hands them off for preprocessing. The preprocessed result is then handed to the c_extractor subsystem, which returns a structured picture of every function, variable, and type the module contains. The header’s picture and the source’s picture are merged into one combined view of the whole module.

A module’s files are looked up by the end of their paths, among the project’s headers, in the test’s search order, and the project’s sources. The compiler finds a header differently. It joins the `#include`’s text with each search path. So `Partializer#populate_filepaths` also asks the test’s `HeaderSearch` for a true join, and three things follow:

- **The lookup finds no header, but the search does.** This happens where `.` is a search path and the module is `src/drivers/sensor`, since the lookup lists only the files directly in each search path. A module named by directory with no source takes the searched header as its own. Any other module is read without it, and the header is kept apart in `ConfigFileInfo#searched_filepath`. Only the [second form](#two-forms-of-each-header) of the generated headers includes it.
- **Both find one, and they differ.** The Partial keeps the lookup’s header. A notice names both. It also says how to name the module so that both agree, where a directive can.
- **Neither finds one, and the module has no source.** A module named by directory stops the build here. A bare module name passes, though a mock of one then fails in CMock.

Each file is extracted on its own before the merge, so every item can record where it came from. `CModule#stamp_origin!` marks each function, variable, and statement `:header` or `:source`. The extractor reads text alone and cannot know a file’s role, so `Partializer` stamps it. Deciding what a Partial carries depends on that origin. So does where a generated header writes the source’s later includes.

Every statement records its kind, `:macro`, `:typedef`, `:aggregate` or `:invocation`, which matches the `CModule` list that holds it. A type statement also records the tag it names and, for a typedef, the one name it gives.

A declaration can define its type and declare variables at once, as in `static struct { int count; } s_ctx;`. The extractor reads it as two things (`CExtractorDefinedType`). The type becomes an aggregate statement ahead of its variables. Each variable names it through `CVariableDeclaration#defined_type`, and its own `type` and `text` hold only what follows the type. The extractor can't know the module, so `Partials.name_defined_types` names each such type after its first variable once promotion is done (`Partials.type_name`). The name is `ceedling_partial_<module>_<variable>_t`, the module folded as `CIdentifier.fold` folds it, and `ceedling.h`’s `PARTIAL_TYPE()` builds the same name. A struct or union forward declaration, as in `struct node;`, is a type statement too.

`PartializerReconciler` pairs each item extracted from a file with its twin in a fully macro-expanded copy of the same file. A project can hide `static` behind a macro of its own, such as `#define PRIVATE static`. A file preprocessed only far enough to preserve macros cannot see through that indirection, and a fully expanded file can. Reconciliation runs on each file before the merge. It never changes a code block, so line tracing still finds the written text.

- **Definitions** pair by name. Each takes its decorators, signatures and body from its twin, where a call hidden inside a macro becomes visible. Each also records the decorators its written head doesn't spell, as `hidden_decorators`.
- **Declarations** pair by name, then by order. Each takes its decorators and stripped signature, and keeps its signature as written.
- **File-scope variables** pair by name, then by order, and only where a name appears as often in both copies. Fallback can keep both branches of a conditional, so a count that differs pairs nothing. A variable whose storage class disagrees with its twin's takes every parsed field from it, since a mix could read `extern static`. A macro that supplies only a qualifier, as `#define ROM const`, leaves the variable as written. A type the macro hid ahead of the variable is adopted from the twin.
- **Type attributes** a macro writes after a type's closing brace rejoin the type (`Partials::TypeMacros`). The written text reads `PACKED` in `struct pk { … } PACKED;` as a variable, and in `struct pk { … } PACKED inst;` as the start of the variable's type. The expansion shows the attribute joined the type, so the type takes the macro back and keeps its layout. A macro that gives a variable a storage class or a qualifier stays with the variable.

Next, `PartializerHelper` finishes preparing the combined view. It traces every function back to its original line number, following it through preprocessing to the real file it came from. This traceability matters later, when a generated file needs to point a coverage tool, a debugger, or a compiler message back at the true home of what it holds, rather than at the generated Partial standing in for it. `PartializerHelper` leans on a lower layer of its own, `PartializerUtils`, for the actual text work this requires.

Under C99, a file declaring a function that an included header defines inline holds that function’s external definition, unless every declaration says `inline` without `extern`. Only a function the module never defines can have its body elsewhere. After merging the header and source, `Partializer` reads the raw directives-only copy of each file that declares such a function, as bytes. That copy holds every header the file includes. `PartializerHelper#mark_inline_elsewhere` then marks each such declaration whose inline body the copy holds as `inline_elsewhere`. A file preprocessed its fallback way has no raw copy, so nothing is marked for it, and only a declaration that says `inline` itself counts.

Splitting a signature into its decorators and the rest removes only the storage-class keywords `static` and `extern` and the inline specifiers (`inline`, `__inline`, `__inline__` and `__forceinline`). Every other word before the function name keeps its place, qualifiers, attributes and `_Noreturn` included. `_Noreturn` stays on a selected function. Only a mock’s signature drops it, along with every other noreturn marking, since a mock always returns.

## Promoting Function-Scoped Statics

C allows a `static` variable to live inside a single function, retaining its value between calls while staying invisible to the rest of the file. Once that function is copied into a generated Partial file, this kind of variable becomes a problem. It needs a home at module scope in the new file, with a name that cannot collide with anything else.

`PartializerHelper` solves this by renaming the variable to something unique, built from the function’s name and the variable’s own name, and moving its declaration out to module scope in the generated file. It reads the declarations that open the function’s body, recording where each statement of statics sits in the function’s code block. Each statement is replaced in place with one harmless no-op per variable, followed by a comment holding the statement. The comment keeps the statement’s line breaks, so the function’s line count holds, keeping line numbers and coverage data lined up correctly. The text around the statements is renamed with `Partials::Rename`. A test author reaches a promoted variable through a small macro of its own, letting a test read or reset the variable between calls without needing to know the generated name directly.

A promoted static can define its type, as in `static struct { int n; } last;`. The type moves to module scope with it, ahead of the variable and just ahead of the function, like every promoted item. It is named `ceedling_partial_<module>_<function>_<variable>_t`. A tag the function defines takes that name as its tag, since a tag local to the function can collide at module scope, and the function’s other uses of the tag follow. A struct or union body holding a promoted name renames its members alike wherever they’re used, and a promoted type’s body counts though it no longer sits in the function.

## Deciding What’s Tested and What’s Mocked

With the module’s content extracted, and its configuration validated, `Partializer` splits the functions into two lists. One list holds `FunctionDefinition` records for the functions destined to be tested directly, each complete with its body. The other holds `FunctionDeclaration` records for the functions destined to be mocked, each needing only its signature. Both record shapes live in the shared `Partials` module.

A function the module only declares can be mocked, since a mock needs only a signature. A function the module only declares and another header defines inline is the exception. Its body lives in a header the module includes, which a mock cannot replace, so it never becomes a mock candidate.

A module often has `typedef`s and struct definitions that both lists would otherwise need to repeat. Rather than duplicate that content, and risk defining the same type twice in one test file, it is written once to a shared types file. Both the testable file and the mockable file then include that shared file relying on its internal `#include` guards instead of restating its contents. A type a declaration defines is written there as a typedef of its body with the name the Partial gives it, so its variables can name it and an anonymous type stays one type.

A function can never appear in both lists at once. Being directly tested means its real body is compiled into the test. Being mocked means the linker is provided a mock in its place instead. These two things cannot both be true of the same function in the same test, so this case is rejected outright.

## Carrying What the Selected Functions Rely On

A Partial’s implementation source carries more than the selected functions. The module’s code relies on prototypes of functions defined elsewhere, and on small `static` or `inline` helpers its header defines. Without them, selected code fails to compile, or an `extern inline` function never gets its external definition. `PartializerHelper#plan_carry` decides what comes along, and `Partializer#plan_carry` logs that decision. `PartialsManager` plans only when it regenerates the implementation source, so the plan’s notices appear with that build.

The decision is made per function name, from facts extraction already recorded. Those facts are whether the module defines a body for the name, whether the test selected it, which file each item came from, and its reconciled storage class. Each name falls into one category.

- **Selected to test or to mock.** Nothing is carried. The selection itself is written, and its own prototypes stay behind.
- **External.** The module declares the function but never defines it. A prototype that is not `static` is carried when kept code uses the name. A prototype of an inline function another header defines is carried regardless, since it makes this file hold the function’s external definition.
- **Header helper.** Every body for the name sits in the module header and is `static` or `inline`. The body and its prototypes are carried when kept code uses it.
- **Left out.** Any other unselected body. Prototypes that are neither `static` nor `inline` are carried when kept code uses the name, so a test stub for a subtracted function links.

Kept code is the selected bodies, the variables and macro invocations the implementation source writes, and each helper already carried. Each is scanned once for the names it uses. Code uses any name it holds, so a callback passed by name counts as surely as a call. A body is read from its expanded copy, where a macro’s call is visible. Its own parameters and local variables are taken away, since they only share a name with any function. Literals and comments are blanked first, and member accesses and struct, union and enum tags are dropped, so a field or a type sharing a function’s name never counts. Under fallback preprocessing, macro definitions count as kept code too, since expansion is unreliable there. Helpers are followed transitively, and the prototypes are decided once the helpers are known. Apart from a prototype of an inline function another header defines, nothing is carried unless something uses it. Carrying therefore never forces unneeded code to compile, nor puts a prototype where a later header’s macro could mangle it.

Two rules hold helpers back. A module header without an include guard cannot be stood in for, so the real header may still arrive through another include, helpers and all. Its referenced helpers are skipped and named in a notice. Fallback preprocessing can also leave two different copies of one name. Carrying both would fail to compile, so neither is carried and a notice names the function.

The result is a `Partials::CarryPlan`. It holds the carried prototypes, the carried helpers by name, and the skipped names, each with a one-line reason. Prototypes are indexed by object identity, since the generator later walks the very declarations the plan chose. `Partializer#plan_carry` then locates each carried prototype in its original file’s own text, reading each file once, so its `#line` can name the right file and line.

The plan also names each `extern` variable whose struct or union type the module never completes. No definition of such a variable compiles, weak or not. `Partializer#plan_carry` looks for the type’s completing definition in the module’s files and in their raw directives-only copies, which hold every header each file includes. It reads them all as bytes. A file preprocessed its fallback way has no raw copy, so for that file it searches the file alone.

## Keeping a Mocked Header’s Content

A mocked Partial’s interface header stands in for the real header everywhere the test build includes it, since it spoofs that header’s guard. The interface declares only the mocked functions, and CMock mocks everything it declares. Whatever else the real header supplied would vanish. A module the test mocks but doesn’t test therefore keeps the rest in an extras header, `ceedling_partial_<module>_extras.h`, which the interface includes and CMock never reads. The extras header exists only when it keeps something. `PartializerHelper#plan_interface_extras` decides what it keeps, and `Partializer#plan_interface_extras` logs that decision. `PartialsManager` plans only when it regenerates the interface, and only when the test has no implementation for the module.

The result is a `Partials::InterfaceExtras`. It holds the kept items in the module’s order, and the items withheld from a header without an include guard. It keeps four kinds of header-origin items:

- **Helpers** the mock leaves out, written as the header writes them, with their prototypes and the statics promoted from them. Every such helper is kept, used or not, since the extras stand in for the header in every file that includes it. Each promoted static records its function in `CVariableDeclaration#promoted_from`.
- **`static` variables**, written with `static` and the variable’s definition.
- **`extern` declarations**, written as the header declares them, since the source may size or type the variable with what the extras never see.
- **Plain prototypes** of functions the mock leaves out.

The extras compile and link in every file of the test that includes the interface, which shapes what stays behind. Nothing from the source comes along, nor a definition without `static`, which each of those files would define again. A `static` or `inline` prototype comes along only with its helper. A prototype that a function-like macro of its name rewrites stays behind, since calls use the macro. Fallback’s duplicate copies of a name come along once when alike and not at all when they differ. A variable’s tentative definitions come along with its one initialized definition, which C allows.

GCC emits an unused `static` variable or non-inline `static` function at `-O0`, so one that names a module function the mock leaves undefined breaks the link. `_drop_unlinkable` withholds each kept static variable, promoted static, and non-inline helper that names such a function. It withholds any item, inline helpers too, that names a function with conflicting prototypes. Then it follows a worklist. Whatever names a withheld item is withheld too, and a withheld promoted static takes its function along. Names are read through the module’s macros, transitively, from each item’s expansion: a helper’s expanded body, and a variable’s `CVariableDeclaration#expanded_text`, which reconciliation sets from its twin. Under fallback, an item’s written text counts too, since fallback may pair a variable with the other side of a conditional.

A header without an include guard may still arrive through another include, so its helpers and static variables are withheld rather than kept. Its externs and prototypes stay, since declarations repeat safely. A notice names what is withheld.

`GeneratorPartials#generate_extras` writes the header, with its own guard, through a `PartialSourceWriter`. A helper keeps its `#line` to the real header. The interface includes the extras header where the module header’s items end, ahead of the source’s later includes. The real header may still arrive first, through another header or the test file, and then supplied everything already. So the interface defines a macro, `CEEDLING_PARTIAL_WANTED_<hash>_<MODULE>_EXTRAS`, only when the real header’s guard isn’t yet defined, just ahead of its spoof. The extras hold their items under that macro. A header without a guard has no such macro, since its extras hold only declarations. `FileWrapper.generate_partial_macro` forms the name. The hash is of the extras header’s path, directory included, so two modules whose names fold alike keep separate macros.

A module the test both tests and mocks gets no extras. Its implementation carries what its own code uses, but other Partials including its header get the interface alone. `Partializer#explain_tested_mock` logs a notice naming what those other Partials’ code uses, read from their expansion copies, and stays quiet when that’s nothing.

## Writing the Generated Files

Once both lists are settled, a separate class named `GeneratorPartials` writes the actual files to disk. It lives outside this directory, alongside Ceedling’s other file-writing classes, deliberately kept apart from the classes that decide what belongs in a Partial. A tested module gets an implementation header and source. A mocked module gets an interface header, in the same shape CMock expects for any other header it mocks. A module mocked but not tested may also get an extras header (see [Keeping a Mocked Header’s Content](#keeping-a-mocked-headers-content)). Each promoted function is written with a line marker (`#line`) immediately ahead of it, pointing a coverage tool or a debugger back at the function’s real, original location rather than at the generated file holding it.

A selected definition whose head a macro made `static` is written from its expanded signature (`Partials::DefinitionHead`), since stripping can’t remove a `static` the head never spells. The head through its declarator’s last `)` becomes the stripped signature on one line, followed by the line breaks it held, so every body line keeps its line. Its `#line` names the function name’s line, where a coverage tool places the function. The implementation header declares the same signature, so the two agree. A K&R definition, a brace inside the parameter list, or a signature holding a directive keeps its head as written.

Every generated header orders its includes the way the module’s source compiles them. Each header first spoofs the real header’s include guard, so a header that includes the real one finds it already satisfied. That header then needs the module’s types and macros written ahead of it. So the includes come in two groups, split where the source includes the module’s own header:

- The leading group holds the source’s includes ahead of the module’s header, then the header’s own includes.
- The following group holds the source’s includes after the module’s header. It is written between the header’s items and the source’s.

A source that never includes the module’s header, and a module with no source, are read as including it last. `Partializer::OWN_HEADER_PLACE` holds that place, so the types header lands after the source’s includes, ahead of the header’s own includes and its items, and the following group is empty. The marker is matched by identity, so it can never pass for another module’s header.

An include names a partialized module when its filename, in any case, is the module’s basename (`Partializer#_names_module?`). A module named by directory, as an `_AT` macro names one, must also match by its header’s path, in any case, so another header sharing its filename is never taken for it. Paths compare as absolute paths when either one is absolute. A module named without a directory is named by basename alone, unless a same-named module named by directory claims the include by path. Fallback anchors a `..` include to its file’s own directory, so one naming no file there is matched by filename alone.

`PartialsManager` spells each of the module’s includes before any of this. An include’s spelling is the text it names its header by, and each include gets one that reaches its header through the test’s search paths or, where no spelling reaches it, its header’s absolute path (`Include#spelled_by`, through `HeaderSearch#spelling`). [Finding a test’s headers](../test_invoker/PIPELINE.md#finding-a-tests-headers) defines the term. A generated file then reaches `drivers/foo.h` through `src/` exactly as the module’s own files did. An include names the header the compiler found. A preprocessed file’s include holds that header’s path, which names the header itself (`HeaderSearch#at`), since a later search path joined with it could name another. Fallback’s text scan holds an include as written, which names a header beside its file first, as the compiler’s quote rule does. An include keeps its text wherever that already reaches the header, so the paths reconciliation tells same-named headers apart by stay. The spelled include takes the header as its path, so a module is matched against the exact header. An include whose header no search path reaches by any spelling takes the header's absolute path, whether the preprocessor entered it or fallback's text scan names it beside its file. A generated header in the build root keeps its text instead, since the compiler's own search paths reach it. A text scan's include with no header beside its file is spelled by the header the search paths find. One whose header isn't found keeps its text. Generated siblings, such as the types header, keep their filenames.

The types header also writes the header’s macros ahead of the following group, even a macro no type follows. A mocked Partial’s interface header takes the place of the real header it replaces. `Partializer` forms the groups as `Partials::IncludeGroups`, and `GeneratorPartials` writes them. A `PartialHeaderWriter` writes each header, keeping the state that spans items: the blank lines around functions and where the following group goes. `GeneratorPartials` decides what each item is by its kind. The real header’s own guard is removed from the extracted macros along with generated guards (`Partializer#sanitize`), since every generated file states it deliberately.

The implementation source also writes the carry plan. It walks the module’s items in their original order after every include, so a carried item sees each header the module’s code saw, the module’s own mock interface included. `GeneratorPartials` decides what each item is, and a `PartialSourceWriter` writes it. The writer keeps the state that spans items: an open run of prototypes, the file a `#line` last named, and the line count of the file so far.

A carried prototype is written as the user spelled it, behind a `#line` naming its original file and line. A run of carried prototypes sits inside GCC diagnostic pragmas that quiet `-Wredundant-decls`, unless `:partials` ↳ `:suppress_redundant_decls` is off. A carried helper is written as its header wrote it, any function-scope `static` promoted, and anchored with `#line` like a selected body. After any located item, a `#line` hands attribution back to the generated file before the next item without a location of its own. Every `#line` path uses forward slashes, since a backslash in its string starts an escape sequence. Nothing carried is written to a header, so the test file and runner compile exactly what the selection gives them.

Variables follow two rules of their own. The implementation header writes one `extern` declaration per variable name, taken from the variable’s definition when the module has one, so an array keeps its size. A variable the module only declares `extern` lives elsewhere. Under `:partials` ↳ `:extern_variables`, the implementation source gives it one weak definition that a real one overrides (`:weak`, the default), or none at all (`:test`). A variable of a type the module never completes gets no definition either way.

## Two Forms of Each Header

Each generated header except the extras header is written in two forms, and the compiler chooses between them. A generated header stands in for a real one. Whether the two can share a file with each other, and with other modules’ headers, depends on macros, conditionals and `#include`s that only the compiler reads correctly. So Ceedling doesn’t predict it. `TestBuildExecutor` compiles each file with the first form. If that fails, it compiles the file again with `CEEDLING_PARTIALS_SECOND_FORM` defined, which selects the second (see [Compiling an object](../test_invoker/PIPELINE.md#compiling-an-object)).

Here a source includes `helper.h`, which includes the real `b.h`, and the test mocks `b`. Under the first form the compiler reads the type of `b.h` twice, once from the real header and once from the generated one. The second form of the types header gives the type only where the real header hasn’t:

```c
#ifndef B_H
#define CEEDLING_PARTIAL_WANTED_<hash>_B_TYPES
#endif
#define B_H

#ifdef CEEDLING_PARTIAL_WANTED_<hash>_B_TYPES
typedef enum { B_OK, B_FAIL } b_status_E;
#endif
```

The first form is what the sections above describe. The second differs in four ways:

- **The header’s types and macros** stand under the module’s wanted macro. The real header may have given a macro another value, as it does with a default behind `#ifndef`, and the types then have that value too. Types and macros from the source file, and typedefs Ceedling forms, stay outside. A module header without an include guard gives no way to tell whether it came first, so its types and macros are written plainly.
- **Another tested module** keeps its real header’s `#include`. The first form leaves it out.
- **Another mocked module** gives its interface header in every generated header. All of these come ahead of the first real header kept, which may include a mocked module’s real header. The interface has then claimed that header’s guard, so its inline functions can’t answer in place of the mock. A mocked module whose own files include another Partial’s module keeps its place, since it needs what that module declares.
- **A header only the compiler’s search finds** is included ahead of the module’s content. `Partializer#searched_header` withholds it if it gives anything storage, or if the test mocks the module and it holds a function’s body. A `Partials::WithheldInclude` then stands in its place and always stops the compile. Another header could otherwise bring the real one in, with its variables and function bodies.

**The second form stops the compile where the real header would give a wrong answer.** Compiling is no proof that a test reads the right thing. An `#error` stands in a generated header for the case where the real header came first and defines one of these:

- A variable, or a function with a `static` variable of its own, in a tested module. The test would read a different object from the one the module changes. A macro invocation may define anything, so it counts too (`Partials.storage?`).
- A function the test mocks. The real one would run in place of the mock.

A real header without a guard can’t show whether it came first, so with either of these the second form always stops. An implementation header includes every other mocked module’s interface header, at its end where nothing earlier does, so the check also covers a real header that arrives some other way. Both forms then fail, and the developer sees the first form’s error.

The check knows a real header as Ceedling reads it: alone, with the project’s defines. Some differences get past it, and a test can then pass on the wrong thing:

- **A setting another file defines.** Where one file defines a macro ahead of the real header and another doesn’t, the two can read different sizes, variables or function bodies. C allows the same without Partials.
- **An `#if` that asks for a mocked module’s header.** The second form puts that module’s interface header first. A real header whose `#if` asks for the mocked header’s guard or macros can then read differently than in the source.
- **A file that compiles in its first form.** Each object settles its form for itself, and the first form has no `#error`. A test file that includes a mocked module’s real header ahead of the mock calls the real functions, whatever form the test’s other files use.
- **`#pragma pack`.** A Partial leaves pragmas out, so its copy of a struct isn’t packed and the real header’s is.
- **State in a header that the real one includes.** A `static` variable there has a copy in each file, and an inline function that counts in it counts apart.
- **A header CMock mocks.** A source that reaches it through a header beside it still calls its real inline functions (see [Header Collisions](../test_invoker/HEADER_COLLISIONS.md)).

`Partials::TwoForms` puts both forms in one file, inside the header’s one include guard:

```c
#ifndef <the header's own guard>
#define <the header's own guard>
#ifndef CEEDLING_PARTIALS_SECOND_FORM
/* first form */
#else
/* second form */
#endif
#endif // <the header's own guard>
```

The macro’s test takes the place of a blank line, so every line of the first form keeps the number it would have alone. A header whose forms are equal holds just the one. `GeneratorPartials` writes each form in memory with the same code, and `PartialsManager` hands it the includes of both.

Some collisions remain in both forms. A type is still defined twice where the module’s header has no include guard Ceedling can read, as with `#pragma once`. Two headers that include each other, and need each other’s types, still leave one without a type it needs. A failure at the link brings no second form, since only a failed compile does.

## Regenerating Partials

A delta build writes a Partial’s files again only when something generation reads has changed. The generated files of a module share one record of those inputs:

- The module’s original header and source, and each file’s preprocessed copies: the assembled copy extraction parses, the raw directives-only copy, and the expanded code reconciliation reads. The copies connect generation to preprocessing. Whatever rewrites them regenerates the Partial, such as forced fallback preprocessing, a different preprocessor, or an edit to a header the module includes. An unchanged rebuild rewrites nothing.
- The test’s selection for the module: each side’s selection mode, additions, and subtractions.
- The includes of each generated file, group by group, with those of each header’s second form, spelled as the test’s search paths reach them. They depend on the test’s other Partial modules and how each is selected. The record’s lists leave out the types header and the extras header, since the module’s files decide whether there is one.
- The real header’s include guard, which every generated file spoofs.
- The preprocessing flags, defines, and search paths, and the project’s `:partials` settings.

The record depends on nothing extraction finds, so a build checks it before extracting. A module whose implementation and interface are both fresh is not extracted at all. Each of those files records the types header it includes as an output, and the interface records its extras header too, so a missing or edited one regenerates them. A types header left by an earlier build, once the module has no types, is removed when the Partial next regenerates. So is an extras header the interface no longer includes.

The code that composes Partials is not among these inputs. A change to what it writes raises the dependency cache’s version instead, and the next build then regenerates every Partial (see [Dependency Cache Schema Versions](../dependencies/CACHE_SCHEMA.md#when-the-version-changes)).
