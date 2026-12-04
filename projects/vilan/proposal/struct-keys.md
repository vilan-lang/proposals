# Struct keys: `S.x`, typed paths into a struct

Tracker B711. Filed by kolt (2026-11-05), from its reactive-list prototype. Rev 1 was written on vilan 0.54.0.

**Rev 2 (2026-11-25, vilan 0.56.1 and `next` @30247c7e).** A second consumer arrived: the optic spike (field optics over plain state, the owner's port of his Solid lens sketch), which wrote every field as two closures and a string and listed keys as its first prerequisite. Rev 2 checks rev 1 against the compiler, adds what the optic and std's own store need, and re-cuts the stages. Probes are in `proposal/struct-keys-lab/`.

Related:
- `TupleKey` (`spec/types.md`, "Walking a family"), which this generalizes from tuples to structs. The spec records `keyof` as future work.
- `std::reactive::store` (`derive(Storable)`), whose `project(index, read, write)` and `StoreStep` are a hand-rolled key (§1).
- `std::reactive::lens` (A185), whose parts are named by strings and whose nested call site passes two closures (reactive-lens.md §18, Q9).
- Labelled tuples (B569, in the spec).
- The contract hash (A144, B525).

---

## 0. Summary

**The gap.** A value that names a FIELD, checked by the compiler, is missing. Four places spell one today, each its own way, and three of them spell it as an index or a string plus two closures (§1).

**The proposal.** `S.x` is a value of type `Key<S, F>`. A key can be passed, stored, compared, hashed and composed, and `s[k]` reaches the field in place.

**What rev 2 changes.**

| # | Change | Why |
|---|---|---|
| 1 | Identity moves into the first stage: a key has equality, a hash, a name and a prefix test from the start | Every consumer keeps a table by key: the lens's parts, the store's child slots, the optic's nodes |
| 2 | In-place access is a compiler intrinsic, with a representation chosen per backend | A closure cannot return a view (§2.3), so no library value can hold an accessor |
| 3 | Partial places get their own type, `MaybeKey<S, F>`, and collection steps move from "later" into a stage | The store already has them (`StoreSome`, `StoreStep::Key`), and the optic needs `some`, `entry` and `at` |
| 4 | Field syntax on a handle (`store.user.name`) opens to library types | It is hard-wired to std's `Store` today; the optic and the lens's slots want the same thing |
| 5 | The inferred root `~` is deferred | With (4) most of its uses go away, and `~` is already the editor's spelling for a hinted type |
| 6 | Four statements of rev 1 are corrected against the code (§9) | The contract hash already covers layouts; fields have no visibility; the derives are already std macros; a native key needs generated access |

**Ruled 2026-11-25.** The owner accepted the recommendation on each of the fourteen questions (§8); the rulings are §8a.

---

## 1. Why

Four places name a field today:

| Who | How a field is named today | What goes wrong |
|---|---|---|
| std's lens (`slot.edit("status", ..)`, `slot.part("title", \|t\| t.title)`, `slot.sequence("items", [], lend, borrow)`) | a string, plus one or two closures | a typo compiles and leaves a binding stale; the string and the closure can disagree |
| std's store (`derive(Storable)`) | generated per field, on each of four handle types: `self.project(i, \|held, f\| f(&held.x), \|held, f\| f(&mut held.x))` | nothing goes wrong, but it is a field key written out by a macro: an index for identity and two closures for access |
| The optic spike (`user.field("name", \|u, read\| read(&u.name), \|u, change\| change(&mut u.name))`) | a string and two closures, or a derive that generates them | as the lens; and the result type is not inferred, so each binding needs an annotation |
| `derive(PartialEq)`, `Json`, `Wire`, `Hashable`, `Debug` | a generated walk over the fields | each is a macro over source text; none can be an ordinary generic function |

Three of the four hold the same three things: an identity for the field, a way to read it in place, and a way to write it in place. A typed key is those three things as one value the compiler checks.

## 2. What the consumers need, and what the language has

### 2.1 Requirements

| Need | Lens parts | Store | Optic | Derives |
|---|---|---|---|---|
| Name a field, checked at build time | yes | yes | yes | yes |
| Read the field in place (`&F`) | yes | yes | yes | yes |
| Write the field in place (`&mut F`) | yes (`edit`) | yes | yes | no |
| Equality and a hash (one table entry per key) | yes | yes | yes | no |
| A prefix test (a write at `address` reaches a watcher of `address.city`) | yes | yes (the slot tree) | yes | no |
| Composition (`a.then(b)`, paths) | yes (nested lenses) | yes | yes | no |
| An identity with the types erased (one table for every field type) | yes (`Edit(at, part)`) | yes (`StoreStep`) | yes (one node tree) | no |
| A place that may not be there (an `Option`'s payload, a variant, a list index, a map entry) | yes (a slot reads `Option<T>`) | yes (`StoreSome`, `at(key)`) | yes (`some`, `entry`, `at`) | no |
| A key from run-time data (a string, the wire) | later (the wire) | later (a mirror's slot paths) | no | `Json` by name |
| Every field of a struct, each at its own type | no | the diff | a covering write's diff | yes |

Rev 1 put identity and erasure in its second stage. The table says every reactive consumer needs them on day one, so they are in S1 here.

### 2.2 What exists

- **`TupleKey<T, U>`** names a tuple position. It is minted only by `keys()` and `entries()`, read by `get(key)`, which copies. It has no write, no in-place access, and no equality, hash, name or index a program can read. On JS it is `[at]`; natively it is `TupleKey(usize)` and a read goes through a generated per-arity match and an `Any` downcast.
- **`x[i]`** accepts a `List` or a `[T; n]` and a `usize`, and nothing else. There is no index trait. `&mut list[i]` panics out of range when the view is made, on both backends.
- **`Task.title`** parses, and fails at name resolution: "`Task` is a type, not a value". `Type.member` is never valid today, so the spelling is free.
- **A struct** is an array in field order on JS, and a named Rust struct natively. A native field cannot be reached by a run-time index without generated code.

### 2.3 Views decide the design

The memory spec's rule 3: a view may be a parameter, a short-lived local, or a return that projects a parameter (`borrows`). It may not be stored, captured, or returned any other way. Three consequences, each checked by a probe:

- **A closure cannot return a view.** The grammar gives a closure type no `borrows`, and the analyzer says "nothing sanctions a view leaving through one". `pick(&mut t).owner = "y"` over a `|&mut Task| &mut Meta` is refused as a write to a temporary (`lab/b3.vl`). So a key cannot be a library struct of accessor closures.
- **A function can** (`fun meta_of(t: &mut Task): &mut Meta borrows t`), so `s[k]` as a compiler-known place expression fits the existing rules: it is a field access whose field is chosen at run time.
- **Where a view cannot go, std passes a continuation.** The store, the lens's `Port` and the optic all use `|&S, (|&F| void)| void` and `|&mut S, (|&mut F| void)| void`. That shape works for any place, including one that may not be there.

A view of a variant's payload already exists: `match &mut place { V(let p) => .. }` binds `p` as a writable view, on both backends (`lab/c1.vl`). A payload of several fields is viewable one slot at a time; a binding of the whole sub-tuple is a copy.

---

## 3. The shape

### 3.1 Typed keys: `Key<S, F>`

`S.x`, where `S` is a struct TYPE and `x` one of its fields, is a value of type `Key<S, F>`. `F` is the field's type.

```
struct Task { title: str, status: str, meta: Meta }
struct Meta { owner: str }

let k: Key<Task, str> = Task.title;
let p: Key<Task, str> = Task.meta.owner;       // a path: two steps, one key type

fun read<F>(t: Task, k: Key<Task, F>): F { t[k] }
fun write<F>(t: &mut Task, k: Key<Task, F>, v: F) { t[k] = v; }
```

- **The field's type is in the key's type**, as `TupleKey<T, U>` carries its element type. There are no indexed-access types (`S[K]`) and no key-per-field types. A generic over keys monomorphizes per field TYPE `F`, never per key.
- **A key always names a real field.** No public constructor exists: `S.x` is checked when the program is built.
- **A key is total.** The field is always there, so `s[k]` is a place like `s.x` (§3.2). A place that may not be there is a `MaybeKey` (§3.4).
- **Paths are keys.** `Task.meta.owner` is one `Key<Task, str>` with two steps. `k.then(Meta.owner)` composes a `Key<S, Meta>` with a `Key<Meta, str>`.
- **Generic structs** infer their arguments from the expected type, as a struct literal does: `Pair.left` where a `Key<Pair<i32>, i32>` is expected. `Pair<i32>.left` does not parse today (`<` after a name is a comparison unless `::` follows), and this paper does not ask for it to (Q8).

### 3.2 Access in place

For a total key, on a struct `s: S` and `k: Key<S, F>`:

- `s[k]` is a place of type `F`. Reading it copies only the field. `s[k] = v` writes it. `&s[k]` and `&mut s[k]` are views, under the rules of `&s.x` and `&mut s.x`.
- A function may return it: `fun at<F>(s: &mut S, k: Key<S, F>): &mut F borrows s { s[k] }`.

This is `resolve_subscript` gaining one arm: a struct subject and a `Key` over that struct. It never panics, because a total key cannot miss.

### 3.3 Identity

A key is a value like any other:

- `Key<S, F>` implements `PartialEq` and `Hashable`. Two keys are equal when their paths are equal, however each was written: `Task.meta.owner == Task.meta.then(Meta.owner)`.
- `k.path(): KeyPath` is the key with its types erased: the steps and nothing else. `KeyPath` has equality, a hash, `name()` (`"meta.owner"`), `steps()`, `starts_with(other)` and `then(other)`. It cannot reach anything. It is what a table is keyed by and what an event carries: the lens's `Change::Edit(at, KeyPath)`, the optic's node table, the store's slot path.
- `k.name()` and `k.starts_with(other)` forward to the path.

The laws a consumer may rely on:

- **K1.** `s[k] = v; s[k] == v`.
- **K2.** `s[k] = s[k]` changes nothing.
- **K3.** Keys with equal paths reach the same place.
- **K4.** Keys where neither path starts with the other reach disjoint places: a write through one cannot change what the other reads.
- **K5.** `a.then(b).path() == a.path().then(b.path())`.

K4 is the wake rule of every consumer. A write at path `p` wakes a watcher at path `q` exactly when one starts with the other, and whether a watcher BELOW the write changed is a comparison of its value (the optic) or a diff (the store).

### 3.4 Places that may not be there: `MaybeKey<S, F>`

A step into an `Option`'s payload, an enum variant's payload, a list position or a map entry can miss at run time. A path with one such step is a `MaybeKey<S, F>`.

```
struct Doc { title: Option<str>, tags: List<str>, scores: HashMap<str, i32>, shape: Shape }
enum Shape { Circle(f64), Rect(f64, f64) }

Doc.title::Some           // MaybeKey<Doc, str>
Doc.shape::Rect.0         // MaybeKey<Doc, f64>: the first payload slot
Doc.tags[2]               // MaybeKey<Doc, str>: holds the index
Doc.scores["ada"]         // MaybeKey<Doc, i32>: holds the key
```

- **Why a second type and not `Key<S, Option<P>>`** (rev 1 §2.5). There is no `Option<P>` stored at a variant's payload for `&mut s[k]` to view, and a path that continues past the step (`Doc.shape::Rect.0`, or a field of a payload struct) would nest an `Option` per step. One bit in the type, "may miss", composes: total then total is total, and anything with a partial step is partial. A total key converts to a `MaybeKey` implicitly where one is expected.
- **Access is by continuation**, the form §2.3 says every consumer already uses:
  - `k.get(&s): Option<F>` copies the place out;
  - `k.view(&s, |place: &F| ..): bool` lends it, and answers whether it was there;
  - `k.change(&mut s, |place: &mut F| ..): bool` lends it for writing;
  - `k.put(&mut s, v): bool` is `change` with an assignment, std's `StoreSome::patch`.
  A `MaybeKey` has no `s[k]`. A view form (`if &mut s[k] is Some(let place) { .. }`) is possible later as sugar (Q3).
- **Steps that hold a value** (`[2]`, `["ada"]`) are built at run time from any expression: `Doc.tags[i]`. In generic code the same steps are methods on a key: `k.at(i)` where `F` is a `List<E>`, `k.entry(key)` where `F` is a `HashMap<K, V>`, `k.some()` where `F` is an `Option<T>`.
- **A value step's identity is the value's `Hash`**, as `StoreStep::Key(Hash)` already does. `Hash` is std's erased "hashable and comparable" value. It carries no type tag (`Id { n = 1 }` and `[1]` hash equal), which is sound here because one map has one key type and the step's KIND (field, variant, index, entry) is part of the step.
- **A list index is a position**, not an item. `Doc.tags[2]` names whatever sits at 2. A row that follows its item across an insert is the lens's slot, which is a different thing and stays the lens's.

### 3.5 Field syntax on a handle

A store handle already reads `app.user.name`: on `Store<T>` and `StoreSome<T>`, a member that names a field of `T` resolves to the projection method the derive generated. The rule is keyed on std's own two structs (`field_syntax_handles = ["Store", "StoreSome"]`), and each projection is generated four times (`Store`, `StoreSome`, `RemoteStore`, `RemoteStoreSome`).

With keys, the door is one attribute on one method:

```
export impl Optic<type S, type T> {
	[field_syntax]
	fun at<U>(self, key: Key<T, U>): Optic<S, U> { .. }
}

let city = user.address.city;     // user.at(User.address).at(Address.city)
```

- On a receiver whose type has a `[field_syntax]` method taking a `Key<T, _>`, a member name that is not a member of the receiver and names a field of `T` resolves to `receiver.at(T.name)`.
- The receiver's own members win, as today. A field the handle shadows (`get`) is reached with `handle.at(T.get)`; the derive's reserved-name list goes away.
- `derive(Storable)`'s projections become one generic method per handle type, and the derive is left with the diff (and with S5, with nothing).
- The lens's `slot.part(name, read)` and `slot.sequence(part, empty, lend, borrow)` become `slot.title` and `slot.items`.

This is what removes the closures and the annotation from the optic's call site, and it is why the inferred root can wait (§3.7).

### 3.6 Erased keys from run-time data: `AnyKey<S>`

Unchanged from rev 1 §2.3, and later than everything above. A key from a string, the wire or a URL has no static `F`:

```
let k: AnyKey<Task> = AnyKey<Task>::parse("meta.owner").unwrap();
match k.typed<str>() {                 // Option<Key<Task, str>>
	Some(let key) => print(task[key]),
	None => {},
}
for field in AnyKey<Task>::all() { print(field.name()); }   // the top-level fields
```

`AnyKey<S>` is a `KeyPath` that is known to be valid for `S`. `KeyPath` is the part of it the first stage needs.

### 3.7 The inferred root (`~`), deferred

Rev 1 proposed `~.x` for `S.x` and `~::Variant` for `E::Variant` where the type is expected. The integrator asked to weigh a new sigil with two meanings against inferring the root with no sigil. Three findings:

- `~` is not a token, but it is already something a user sees: the editor shows a hinted type as `: ~Pipe<..>` (E227).
- The language has no syntax today that takes a name from the expected type. Variants are `E::V` or imported.
- With §3.5, the call sites that motivated it stop needing a key expression at all: `slot.field(~.title)` is `slot.title`, and `slot.edit(~.status, ..)` is `slot.status.set(..)`.

Recommendation: no inferred root in this paper's stages. If key expressions turn out to be written often in argument position, it comes back as its own item, together with the variant half, which has nothing to do with keys (Q7).

---

### 3.8 A struct's fields as a typed family: `Key::fields<S>()` (S5, as built)

*Added 2026-12-01 from stage S5's design note (lane `keys-s5`, off `next` @cb958911), after
the integrator's review. It records what was built and measured; the spelling, and whether the
derives move onto it, are the owner's to rule (§3.8.1, §3.8.7). Every probe ran on both
backends.*

#### 3.8.0 Summary

`Key::fields<S>()` answers the tuple of `S`'s keys in declaration order,
`(Key<S, F1>, .., Key<S, Fn>)`, each element EQUAL to — and emitted as — the literal
`S.f_i`. Nothing new is declared anywhere: the compiler answers the call (as S4
answers `shape_of<S>()`), so a program that never writes it pays nothing and emits
what it did. Generic code walks a family it is HANDED:

```
fun fields_equal<S, T: (..: PartialEq)>(a: S, b: S, fields: (U in T: Key<S, U>)): bool {
	for key in fields { if a[key] != b[key] { ret false; } }
	true
}
fields_equal(x, y, Key::fields<Task>())
```

Everything in that function exists today: a mapped tuple of keys, the element bound
`(..: PartialEq)`, a `for` over a family (body checked once), `s[k]` on an abstract
`S`, arity 0 and 1 included. What does NOT exist is a way for a generic body over an
abstract `S` to ask for `S`'s family itself (a bound "S is a struct whose field types
are T"); §3.8.3 designs it and does not build it (a new compiler-answered trait and an
inference rule: the stop condition for that part).

#### 3.8.1 The spelling (the owner's to rule)

The paper wrote `S::fields()`. The owner raised that a member every struct gains fills
completion and invites collisions. Three spellings compared:

| | (a) `S::fields()` | (b) `Key::fields<S>()` (built) | (c) a key-namespace form (`Task.*`, `Task.(..)`) |
|---|---|---|---|
| What completion gains | `fields` after EVERY `S::` (if the server lists compiler-answered members; it lists only declared ones today, so either it is invisible there or every struct's list grows by one) | nothing after `S::` or `S.`; `fields` after `Key::` only (not listed today, see below) | nothing after `S::`; a new item after `S.` among the field names |
| Collides with | a user's own associated `fields` on `S` (inherent or trait-provided static), which MUST keep winning, so on such a struct the family is unreachable by this spelling; a blanket static `fields` likewise | nothing a user declares: `Key` is std's type. A program's own inherent `impl Key<..> { fun fields() }` would win (consistent: the program's member wins), and with it the family is unreachable by this spelling only in that program | a field named like the form if the form were a word (`Task.fields` IS the key of a field `fields`, so a word is impossible); a sigil cannot collide |
| Can a user member hide it | yes, per struct, silently (the user's `fields()` answers whatever it answers) | only by writing members on std's `Key` itself | no |
| Generic code over an abstract `S` | `S::fields()` needs a bound saying `S` has one (§3.8.3) | `Key::fields<S>()` needs the same bound | the same |
| Cost when unused | one branch in the static-path refusal, nothing emitted | one branch in the static-path refusal, nothing emitted (`Key` is a prelude name; a program writing it loads `std::key` already, M211's seed) | NEW SYNTAX: a grammar, formatter and editor change — the stop condition, so design only |
| Reads | `Task::fields()` | `Key::fields<Task>()`: the family is a family of KEYS, so it sits with `Key` the way S4's erased list sits with `AnyKey` (`AnyKey<Task>::all()`) | `Task.*` reads as "all of Task's keys" and is the tersest |

Probed today: `Task::fields()`, `Key::fields<Task>()` and `Key<Task, i32>::fields()` all
fail ("cannot find 'fields' in …"), so (a) and (b) change no accepted program; `S::fields()`
on a type parameter fails "cannot access 'fields' on an unconstrained type parameter".

Recommendation and what is built: **(b) `Key::fields<S>()`**. It adds nothing to any
struct's namespace, cannot be shadowed by a struct's own member, sits beside the key
type it answers, and is a thin layer: the spelling is ONE guard in the static-path
resolution (`member_name == "fields"` on the bare `Key` head) that marks the accessor,
and one call-site rule that reads the struct from the call's single type argument.
Moving it to (a) is a different guard (any struct head, nothing else answering) and
reading the struct from the head; to a std free function (`std::key::fields_of<S>()`)
a guard on that function's entity. The family itself (`resolve_key_family_call`) is
shared by all of them. (c) is new syntax and recorded only.

Alternatives inside (b) considered and not taken: `Key::fields<S>()` declared in std
with a placeholder signature as `Tuple::map` is (a std item costs every keyed program's
check something — an impl row, M212 — and the signature would be a lie the compiler
overrides anyway); a free function `fields_of<S>()` (needs an import or a prelude
entry, and the prelude re-export alone does not load `std::key` without the seed
learning a new name); a sibling of `AnyKey<S>::all()` (`std::key::erased` costs a tiny
program +43 M instructions to import, and the typed family has nothing to do with
erasure).

Editor: `fields` is not offered after `Key::` and hovering `fields` in
`Key::fields<Task>()` shows nothing (the accessor resolves to no declaration, as a
compiler-answered member). Each element's hover is not reachable by position (the
elements share the call's span). Nothing regresses (all three were errors before).
Completion after `Key::` is a small follow-up if the owner wants it.

#### 3.8.2 The surface and its type

`Key::fields<S>()` where `S` is a struct type written with its arguments (`Task`,
`Pair<i32>`, `Self` and `Pair<A>` inside an impl or a generic function):

- **Type**: the ordinary tuple `(Key<S, F1>, .., Key<S, Fn>)`, unlabelled, in
  declaration order. Each element IS the key literal `S.f_i`: equal to it (K3; identity
  is by path), reaching the same place, emitted as the same hoisted constant on JS and
  the same literal accessor natively.
- **Two edges at arity 0.** The empty tuple's TYPE is not
  writable (`()` in a type is refused: "the unit type is spelled `void`"), so an
  empty family cannot be annotated; and an empty family carries no `S`, so a
  generic function whose only `S`-bearing parameter is the family cannot infer
  `S` from it (natively the build then refuses an unbound parameter): pass an
  `S` value too, as `fields_equal` does, or write `f<Empty>(..)`.
- **Arity 0 and 1 hold.** `Key::fields<Empty>()` is `()` and `Key::fields<One>()` the
  one-slot `(Key<One, i32>)`. The tuple FAMILY machinery already admits both through a
  `(..)` bound (spread parameters made 0- and 1-arity tuple values reachable before
  this stage); probed: a `for` over `(U in T: Key<S, U>)` with `T: (..)` runs zero and
  one times on both backends. What is arity two or more is std's `Tuple` TRAIT
  (`keys()`, `map`, …: `impl type T: (2..) with Tuple`), which a generic walk does not
  need.
- **Generic structs** take their arguments as any type argument does:
  `Key::fields<Pair<i32>>()`. `Key::fields<Pair>()` is refused, naming the arguments
  (a family is one instance's). Inside `impl Pair<type A>`, `Key::fields<Self>()` and
  `Key::fields<Pair<A>>()` are `(Key<Pair<A>, A>, Key<Pair<A>, A>)`; inside
  `fun f<A>()`, `Key::fields<Pair<A>>()` likewise — the head is concrete, only its
  arguments are parameters. R8 is untouched: a written family's keys equal the R8
  literal (`keys_of<str>().0 == Pair.left`, probed).
- **`[internal]` std fields** are left out where they are no member (outside std), as
  `S.x` refuses them there and `AnyKey<S>::all()` skips them: `Key::fields<KeyPath>()`
  is `()` (every std struct with a public and an internal field today holds a
  resource, so no mixed case is reachable outside std to pin). Inside std the
  family is every field.
- **Refused by name** (each a ledger row): a type parameter (with the steer to take the
  family as a parameter), an enum, a resource or a struct holding one (the key literal's
  own reason), an external type, a tuple, `List`/`HashMap`/a scalar, a generic struct
  without its arguments, zero or two type arguments, any value argument, and
  `Key::fields` used as a value.
- **Fields that are fine**: a tuple-typed field (`Shape.at: (f64, f64)` — the key
  names the field; a key does not step INTO the tuple), a closure-typed field (R12), a
  recursive struct (`Node { children: List<Node> }`).
- `external` structs have no fields a key can name; refused as above.

The default of the brief — "everything `std::tuple` does walks it with no new
machinery" — holds for GENERIC code and not for concrete code. Over a CONCRETE tuple a
`for` and a comprehension are refused today ("a tuple comprehension's source must be a
mapped tuple"; grammar §3.5 records unrolling a concrete `for` as future work), and
`map` is the comprehension. So a concrete walk goes through a generic function (one
line), or the family is read positionally (`fields.0`). Unrolling a `for` over a
concrete tuple would make `for key in Key::fields<Task>() { .. }` work in place; it is
a language change of its own (it accepts refused programs; it changes no accepted one)
and not this stage's.

#### 3.8.3 Generic code over an abstract struct

What works today (probed, both backends):

- The family's type in a signature: `fields: (U in T: Key<S, U>)` with `T: (..)` — a
  mapped tuple over a pack `T` (the field types) of keys rooted at an abstract `S`.
  Inference binds `S` and `T` from a concrete family argument.
- A per-field trait bound: the pack's element bound, `T: (..: PartialEq)`,
  `T: (..: Debug)`; each element dispatches to its own impl (§5.9).
- The walk: `for key in fields { .. a[key] .. }` — the body is checked once with `key:
  Key<S, U>`, and `a[key]` on an abstract `S` is a place of type `U` (S1's subscript
  admits a type parameter `S` the key is over).

What does not:

1. **A bound "S is a struct with a field family"**, so a body can ask for
   `Key::fields<S>()` without a parameter. No bound says it; `S::fields()` on a type
   parameter is "unconstrained".
2. **A trait carrying the family.** `trait Fielded<S, T: (..)> { fun fields(): (U in T:
   Key<S, U>); }` with `impl Two with Fielded<Two, (i32, str)>` is refused at the impl's
   conformance check: "`Two`'s `fields` returns `(Key<Two, i32>, Key<Two, str>)`, but
   `Fielded` declares `(U in T: Key<S, U>)`" — the mapped return is compared without
   substituting the trait's arguments. Reproduced without keys (a mapped `Option<U>` return) on both backends: a defect,
   filed as B779, not fixed here. With `Self` in place of `S` the template prints `Key<Fielded, U>`.

Smallest additions, with a recommendation:

- **(i) Pass the family (built; no addition).** Every consumer is written once as a
  generic function taking `fields: (U in T: Key<S, U>)`; the caller (a derive's
  one-line impl body) passes `Key::fields<S>()`. Cost: one argument. This is enough for
  every derive (§3.8.5): a derive is per-struct anyway, so it knows `S`.
- **(ii) A compiler-answered bound `S: Fields<T>`** (a std marker trait every
  non-external, non-resource struct satisfies at `T` = its field types, answered by the
  compiler like a tuple bound — containment, not an impl search, so no impl rows and no
  M212 scan cost). Inside a body bounded by it, `Key::fields<S>()` types as `(U in T:
  Key<S, U>)`. Needs: the trait in std, the bound check's answer, inference of `T`
  from `S` at a call (`fields_equal(a, b)` binds `S`, and `T` follows from `S`'s
  declaration — a functional dependency the solver does not have), and the
  instance-time answer for each emitter. No new syntax, but a new kind of bound and a
  new inference rule: the stop condition, so designed and not built.
- **(iii) A field-pack type operator** (`fields_of S` as a type, the paper's recorded
  `keyof` future work): new form of type; not recommended before (ii) shows a need.

Recommendation: (i) now; (ii) only if a consumer appears that cannot be handed the
family (none of the six derives, nor the store's diff, is such a consumer — each is
generated per struct).

#### 3.8.4 The laws

- **F1.** `Key::fields<S>().i == S.f_i` for every position `i`, and `s[Key::fields<S>().i]`
  reaches `s.f_i` (K3; pinned for read, write, `&mut`, a `[field_syntax]` door and a
  store handle's `field`).
- **F2.** Erased in order, the family is `AnyKey<S>::all()`: position `i`'s key erased
  (`AnyKey<S>::of(k)`) equals `all()[i]`, and the lengths agree (pinned at a struct
  with an internal std field too: both skip it).
- **F3.** A struct with no nameable fields has the empty family `()`: an empty struct,
  and outside std a std struct whose fields are all `[internal]`.
- **F4.** The family of `Pair<A>` at `A = X` is the family of `Pair<X>` (an instance's
  family is the declaration's, substituted); its keys equal across instances' paths as
  R8 literals do (`Pair<i32>.left` and `Pair<str>.left` are the same step).

#### 3.8.5 Representation and cost

- **JS.** The call becomes a tuple literal whose elements are key literals, so each is
  the one hoisted constant per distinct path the literal already is:
  `Key::fields<Task>()` beside `Task.title` emits `[ $a, $b ]` and `$a` once.
- **The walk on JS.** A `for` over a family is emitted per instance as a loop
  over the positions with one arm per position; each arm reads its place
  through the HELD key (`__key_at(a, key)`, the run-time step walk), because the
  family is a value whose elements the body does not see. That is the run-time
  cost §3.8.7 measures; a derive that knew its keys at the instance could read
  `a[0]` directly, but only by unrolling at the call, which is new emitter work.
- **Native.** Each element is the literal's `__key_literalN()`: a static path and two
  non-capturing field projections (`KeyAccess::field(|s| &s.title, |s| &mut s.title)`),
  R11 exactly. No dynamic walk (S4's `typed<F>()` walk is not involved).
- **Unused.** No std item, no impl, no emitted line; the analyzer pays a `HashSet`
  lookup per resolved call subject (empty set) and one string compare on the static
  path's refusal arm. Measured in §3.8.7.

#### 3.8.6 The consumers as generic code

Worked, in the stage's pins (`tests/inference/field_family.rs`, native twin
`field_family.vl`):

```
fun fields_equal<S, T: (..: PartialEq)>(a: S, b: S, fields: (U in T: Key<S, U>)): bool {
	mut same = true;
	for key in fields { if a[key] != b[key] { same = false; } }
	same
}

fun debug_fields<S, T: (..: Debug)>(name: str, s: S, fields: (U in T: Key<S, U>)): str {
	mut parts: List<str> = [];
	for key in fields { parts.push(i"{key.name()}: {s[key].debug()}"); }
	i"{name} \{ {parts.join(", ")} }"
}
```

A derive becomes a one-line impl per struct: `impl Task with PartialEq { fun eq(self,
other: Task): bool { fields_equal(self, other, Key::fields<Task>()) } }`. The macro
still writes the impl (the opt-in is the derive), but the walk is code.

Sketches:

- **`Hashable`**: `T: (..: Hashable)`, fold `canonical_hash` over `s[key].hash()` per
  key — needs a std combiner over a list of `Hash` (the derive today builds the JSON
  text of the value; a field-wise fold must produce the same `Hash` or every hash, and
  every map's order, moves: a wire/storage-visible change, so it is the owner's).
- **`Json`**: `T: (..: Json)`, `key.name()` as the member name, `s[key].to_json()` as
  the value; decode needs to BUILD an `S` from fields, which a family cannot do (no
  constructor from keys; a `Default` then `s[key] = v` per field needs `S: Default`,
  which the derive does not require). Encode is generic; decode stays a macro.
- **`Wire`**: as `Json` by position (`key`'s index); decode the same obstacle.
- **`Debug`**: as above (pinned).
- **The store's diff**: per key, compare `old[key]` and `new[key]` and wake the field's
  child; the node per field is what the derive generates, so the diff could be generic
  over the family where `T: (..: StoreDiff)`; the store's child slot index is the key's
  position, which a generic body reads through `key.path()`. Not built.
- **Enums**: S5 is about struct fields. A derive over an enum walks variants and their
  payloads; a variant family (`MaybeKey` per payload slot, per variant) is not designed
  here, so the enum half of every derive stays a macro.

The migration's cost and risk (measured for `PartialEq` in §3.8.7): compile cost (each
derived struct still has its impl; the generic function adds one generic item, and each
instance a monomorphization), emitted-code churn (every corpus golden with a derived
`PartialEq` moves: the impl body changes from straight-line compares to a call), and
run time (a walk through keys against straight-line field compares).

#### 3.8.7 Measurements

Release builds of `next` @cb9589111 (base) and the stage (tip), both over ONE std
copy (`VILAN_STD`, `macro_std` beside it; the stage changes no std file), `vilan
check` instructions, medians of five warm runs (the large app of three):

| Program | base | tip | ratio |
|---|---|---|---|
| tiny, no keys | 254.447 M | 254.465 M | x1.00007 |
| tiny with keys | 271.188 M | 271.199 M | x1.00004 |
| tiny store | 1,272.065 M | 1,272.124 M | x1.00005 |
| `examples/math` | 256.841 M | 256.856 M | x1.00006 |
| `examples/watch` | 318.554 M | 318.566 M | x1.00004 |
| `examples/ui-counter` | 1,699.659 M | 1,699.699 M | x1.00002 |
| `examples/walkthrough` | 4,472.003 M | 4,472.827 M | x1.00018 |
| the large app | 43,570.019 M | 43,585.348 M | x1.00035 |
| tiny with `Key::fields` | does not check | 271.035 M | - |

The emitted JS of tiny, tiny-with-keys, the tiny store, math, watch and walkthrough
is byte-identical (ui-counter builds natively only); only the build caches' binary
stamp differs.

One derive, `PartialEq`, as the macro writes it against the generic form
(`impl X with PartialEq { fun eq(self, other: X): bool { fields_equal(self, other,
Key::fields<X>()) } }` over one `fields_equal`), on a small program (one struct of
three fields) and a medium one (eight structs, 2 to 5 fields, nested three deep):
half the comparisons equal (every field walked), half differing at the first field.

| | small macro | small generic | medium macro | medium generic |
|---|---|---|---|---|
| `vilan check` (tip, M instr.) | 321.40 | 342.27 (x1.065) | 329.83 | 363.44 (x1.102) |
| emitted JS (bytes) | 1,093 | 1,850 (x1.69) | 2,752 | 8,530 (x3.10) |
| JS, ns per comparison | 4.0 | 14.75 (x3.7) | 7.75 | 104 (x13) |
| native release, ns per comparison | 3.25 | 54 (x17) | 12 | 238 (x20) |

Part of the check cost is `std::key` loading at all (a program that names a key
pays about +16.8 M on a tiny program); the rest is the impls' generic instances.
Taking `a: &S, b: &S` changes neither backend's run time materially (JS 15/96 ns,
native 52/228 ns). By the emitted code: on JS each field read is the held key's
step walk (`__key_at`) and each `eq` allocates the family array; natively each
`eq` builds its family by cloning one `Key` per field (a `Vec` and two `str` per
key) and reads through each key's function pointer. Not profiled further.

Recommendation: do not migrate the derives onto this form. It is correct and
general, and it costs 3.7x to 20x per comparison and 7 to 10 % more check on the
programs measured. What would close the run-time gap is (a) a family that is a
constant (hoisted once per instance, natively a `&'static` per key, as the literal
already has `__key_literalN_lent`), and (b) a walk that, at an instance where the
family is a known constant, reads `a.f` directly — an unrolled read the emitters
would need to learn (the body is already unrolled per position; only the key's
value is unknown to it). With both, the generic form would be the macro's
straight-line code. Until then the derives' generated text is the faster code, and
the gain S5 offers the derives is the one-walk-written-once property, not speed.

#### 3.8.8 The integrator's review (2026-12-01)

- **Cost, measured again.** The same two release binaries over one std copy, medians of
  three: tiny x1.00006, tiny with keys x1.00005, `examples/walkthrough` x0.99992, the large
  app x0.99985. The table's +0.018 % and +0.035 % on the two largest programs are within the
  run-to-run spread; the unused cost is not distinguishable from zero.
- **A defect fixed before the merge: the editor.** A family's elements are minted key
  literals with the call's span and no member span, and the reference collector counted each
  as a reference it could not locate, so taking a struct's family made every one of its
  fields unrenamable. The analysis now hands the editor the minted elements and the collector
  skips them, as it skips a keyed field-syntax read's minted argument. Pinned: references,
  rename (the call's text is left alone, and the file checks clean after), hover, go to
  definition and colouring on the call, and a mid-edit of the struct's name.
- **A refusal reworded.** `Key::fields<Self>()` in a trait's default body said the trait "has
  no fields a key can name"; it now takes the type parameter's steer, by the trait's name.
- **Probed and unchanged:** a module-level `let` holding a family, a family in a closure and
  in an `async fun`, destructuring, `then` from a family element, a struct with a field named
  `fields` and one with its own `fields()` function, a struct declared in another module
  (bare and module-qualified), a program's own struct named `Key` (not answered: the rule is
  by the std type's identity), `import std::key::Key as K; K::fields<Task>()` (answered), and
  a view type argument (`Key::fields<&Task>()` is `Task`'s family).
- **Two defects found by the lane, filed, not fixed:** B779 (a trait method whose return is
  a mapped tuple over a trait parameter is refused at every impl) and B780 (`for _ in items`
  over a tuple family is refused where a named binder is accepted).

## 4. Representation and encoding

**JS.** A struct is an array in field order, and a scalar view is already a `(base, key)` pair.
- A key is its steps. A total key of field steps reads `s[i0][i1]..`, and `&mut s[k]` is the pair of the parent array and the last index: the existing view shape.
- A partial step tests before it descends: a variant's tag, a list's length, a map's `has`.

**Native.** A struct is a named Rust struct: no offsets, no reflection. Two ways to reach a field by a run-time key:
- **(a) The key carries its access.** `Key<S, F>` is the path (for identity) and two projections, `for<'a> Fn(&'a S) -> &'a F` and its `&mut` twin. Views are Rust references natively, so this is exactly a view projection. A literal `Task.meta.owner` is two non-capturing functions and a static path: no allocation. `then` allocates one `Rc` per composition. A `MaybeKey`'s projections answer `Option<&F>`.
- **(b) Generated per-struct matches**, `TupleKey`'s way: field index to `&dyn Any`, then a downcast. It clones on read, cannot give `&mut`, and is slower.

Recommendation: (a) (Q11). Rev 1's "an offset table; neither backend needs a key-per-field function" does not hold natively.

**On the wire: by index.** As rev 1. Its precondition is already met: since B525 the contract hash writes every struct and enum declared outside std as its name followed by its fields in order, each with its resolved type, recursively. A reordered or retyped field changes the hash. What stays name-only is std's own types and `external` structs.

**Stored data: by name.** As rev 1. Data that outlives a build (SQLite rows, JSON files, `localStorage`, URLs) writes a key by `name()` and reads it back with `parse`.

## 5. What each consumer gets

- **The lens.** `Change::Edit(at, part: str)` carries a `KeyPath`. `slot.edit<F>(key: Key<T, F>, change: |&mut F| void)` hands the closure the FIELD, not the item, so a body cannot change a field it did not name (the integrator's note (b) on B711). `part` and the nested `sequence` take a key, or go through field syntax.
- **The store.** `project(index, read, write)` becomes `at(key)`. `StoreStep { Field(usize), Key(Hash) }` is `KeyPath`'s step. Four generated projections per field become one generic method per handle type.
- **The optic.** `field(name, lend, borrow)` becomes `at(key)`, and `user.address.city` through §3.5. The node table is keyed by `KeyPath`. `some`, `entry` and `at(i)` are `MaybeKey` steps. The spike measured what the hand-written form costs: building a handle is 140 ns at depth 1 and 600 ns at depth 6 on JS, most of it closure allocation that a key literal does not do.
- **The derives.** All six are std macros today, not compiler built-ins (rev 1 said otherwise). With S5 they become generic functions over a struct's fields. The gain is real (one walk, written once, type-checked as code and not as text) and smaller than rev 1 put it, so it is last.

## 6. Stages

| Stage | What | Who can switch |
|---|---|---|
| **S1** | `S.x` and paths; `Key<S, F>`; `s[k]`, `s[k] = v`, `&s[k]`, `&mut s[k]`; `then`; `PartialEq`, `Hashable`, `name`, `starts_with`; `KeyPath`. Both backends | The lens's parts and `Edit`. The optic's fields, written `user.at(User.name)` |
| **S2** | `[field_syntax]` on a library method (§3.5) | The optic and the lens's slots read `user.name`. The store's projections become one method |
| **S3** | `MaybeKey<S, F>`: `Option` and variant steps, list and map steps, `get`/`view`/`change`/`put` | The optic's `some`/`entry`/`at`. The store's `StoreSome` and keyed `at` |
| **S4** | `AnyKey<S>`: `parse`, `all`, `typed<F>`; a key on the wire by index | Mirrors, the lens over the wire |
| **S5** | A struct's fields as a typed family: each field as its own `Key<S, F>` (written `S::fields()` in rev 2; built as `Key::fields<S>()`, the spelling the owner's to rule, §3.8) | `PartialEq`, `Json`, `Wire`, `Hashable`, `Debug` and the store's diff as generic code |

S1 is the compiler work: a new expression form, one arm in subscript resolution, and a key representation in each emitter. S2 is a generalization of an existing analyzer rule. S3 is mostly S1's machinery again with a test before each descent.

## 7. The lab

`proposal/struct-keys-lab/` holds the probes this revision rests on. All were run on 0.56.1, and `b1.vl` again on `next`.

| File | What it shows |
|---|---|
| `a.vl` | `Task.title` today: "`Task` is a type, not a value" |
| `b1.vl` | A function returning a view of a struct-typed field works. One returning a view of a SCALAR field (`&mut str borrows t`) checks clean, then fails: a `TypeError` on JS, rustc E0308 natively. A defect on both backends, filed as B753 |
| `b3.vl` | A closure cannot return a view that is written through; and a closure in a generic struct literal is typed against the unsubstituted parameter ("cannot access field 'meta' on type S", B754) |
| `c1.vl` | `match &mut` gives writable views of a variant's payload slots and an `Option`'s payload, on both backends |

### 7.1 The stand-in (added after the rulings; it changes none of them)

`struct-keys-lab/standin/` is `Key` and `MaybeKey` written as a LIBRARY (steps for identity, two continuations for access, a `[derive(Keys)]` that writes `User::name()`), with the optic ported onto it. Five test files pass on JS and natively. It exists to find what a library cannot do, which is the list of what S1 must.

**What held.**

- `user.at(User::address().then(Address::city()))` and `user.at(User::address()).at(Address::city())` are one node: one watcher wakes for a write through either. Identity by steps is what makes that true (R1).
- Two types read better than one (R2). With one type, a total key's `get` has to answer `Option<F>`; and rev 1's `Key<S, Option<P>>` cannot tell `Doc.title` from `Doc.title::Some`, where `s[k] = None` clears the title for the first and means nothing for the second.
- The continuation form is enough for every partial edit and for the in-place diff (R3).

**A key-based diff against the spike's copy-and-compare.** JS, ns per root write, medians; the machine was busy, so read the ratios:

| Root write | 0 watched (copy / key) | 10 watched | 100 watched |
|---|---|---|---|
| `set`, one leaf differs | 3,000 / 1,400 | 5,350 / 2,750 | 26,200 / 14,950 |
| `set`, nothing differs | 2,300 / 1,050 | 4,750 / 2,350 | 27,000 / 14,450 |
| `set`, every item differs | 2,250 / 1,350 | 7,350 / 6,000 | 55,050 / 45,800 |
| `update` in place | 1,200 / 650 | 2,700 / 1,100 | 15,550 / 4,750 |

A `set` compares the old value in place against the new one and copies nothing. An equal list prunes every element node below it after one comparison. A leaf write costs the same either way (about 600 ns at depth 3). Native timings were taken under load and are not reported.

**What a library could not do, and S1 must.**

| Gap in the stand-in | What it means for S1 |
|---|---|
| A method cannot be overloaded on its parameter type, so composition took three names (`then`, `then_maybe`, `then_key`) and a `.partial()` | One `then`, with the compiler working out total or partial |
| `Key { steps, lend, borrow }` is a struct literal anyone can write, with steps that do not match its closures | No public constructor; `S.x` is the only source (already §3.1) |
| Steps carry a struct's bare NAME, so two `User` structs in two modules would be equal | A field step carries its owner TYPE. `Left.x != Right.x` |
| `User::name()` collides with a user's own associated `name()`, and `fields()` with a field called `fields` | `S.x` is its own namespace |
| The user imports five names and writes a `Differs` bound on every generic struct's impl | Nothing to import; identity needs no bound |
| A path key hides the types of the places it passes through, so a node made from `at(a.then(b))` can compare only from the root, and a covering write below the root copies the root once | Field syntax (S2) makes single steps the common spelling, so each node knows its parent's type. A path passed whole stays the rarer, dearer case; S5's family is what lets a node between two steps compare without a watcher |
| A value step's `Hash` has no type tag: `Id { n = 1 }` and `[1]` make equal entry steps | Sound under R5 as ruled, because a map has one key type and the step's kind is part of it; a table that MIXED key types under one parent would need a tag |

**Finds.** Two programs the checker accepts run wrong on JS and are refused natively: `*` on a value that is not a view (`Some(*cell.read())` aliases the cell, B755), and an argument's type parameter left unbound inside a specialized impl (`self.then(payload())` reads `undefined`, B756). A third is a diagnostic: two tier traits of one name in two modules are reported as "both 'Differs' and 'Differs'" (B757).

## 8. Questions

Each has a recommendation. Q1, Q2, Q3 and Q6 shape the rest.

1. **Identity in S1.** Equality, hash, `name`, `starts_with` and `KeyPath` in the first stage, not with `AnyKey`? **Rec: yes.** No reactive consumer can switch without them (§2.1).
2. **Two key types.** `Key<S, F>` for a place that is always there and `MaybeKey<S, F>` for one that may not be, in place of rev 1's `Key<S, Option<P>>`? **Rec: yes** (§3.4). The name follows std's `MaybeSignal`; `PartialKey` is the alternative.
3. **Reaching a partial place.** Continuation methods only (`get`, `view`, `change`, `put`) in S3, with a view form (`&mut s[k] is Some(let place)`) left as later sugar? **Rec: yes.** The continuation form is what the store, the lens and the optic already hold, and it needs no new view rule.
4. **Variant steps.** `Doc.title::Some`, `Doc.shape::Rect.0`: `::Variant` then a payload position, with the position optional when the payload is one slot? **Rec: yes.** A payload of several slots is reached one slot at a time, which is what views already allow.
5. **Collection steps in S3.** `Doc.tags[i]` and `Doc.scores[key]` as `MaybeKey` steps, identified by `Hash`? **Rec: yes.** Rev 1 left them for later; the store already has them and the optic needs them. A list step is a position, never an item.
6. **The handle door.** `[field_syntax]` on a method taking a `Key<T, _>` (§3.5), replacing the rule keyed on `Store` and `StoreSome`? **Rec: yes.** The alternative, a trait, needs a result type that varies with `F`, which the language cannot write.
7. **The inferred root.** Leave `~.x` and `~::Variant` out of these stages? **Rec: yes** (§3.7).
8. **Generic structs.** `Pair.left` with the arguments inferred from the expected type, and no `Pair<i32>.left`? **Rec: yes.** An ascription covers the case inference cannot.
9. **`S.x` when `S` names both a type and a value** (rev 1 Q1). **Rec: the value wins**, as it does today; no existing program changes meaning, because `Type.x` is an error today.
10. **Tuples** (rev 1 Q2). Should `TupleKey` gain what `Key` has (identity, `t[k]` in place), and should a labelled tuple's `(x: f64, y: f64).x` be a key? **Rec: give `TupleKey` identity and in-place access in S1, since it is the same machinery; leave unifying the two types open.**
11. **Native representation.** The key carries its access (§4 (a)) or generated per-struct matches (b)? **Rec: (a).**
12. **A field holding a closure** (rev 1 Q3). Its key is comparable though its value is not. **Rec: nothing to refuse.**
13. **Steps of a library's own** (a rope's line, a grid's cell) as `MaybeKey` steps built from two continuations and a `Hash`? **Rec: no.** A structure's own addressing is the lens's job, and an open step would put closures back into keys.
14. **Names.** `KeyPath` for the erased identity (Swift uses the word for the typed thing), `MaybeKey`, `[field_syntax]`. **Rec: as written; the owner's to change.**

## 8a. Rulings (2026-11-25)

The owner: "Recommendations accepted for Q1-Q14." Each question's recommendation is the ruling.

| # | Ruling |
|---|---|
| R1 | Identity is in S1: `PartialEq`, `Hashable`, `name`, `starts_with` and the erased `KeyPath` |
| R2 | Two key types: `Key<S, F>` for a place that is always there, `MaybeKey<S, F>` for one that may not be. Rev 1's `Key<S, Option<P>>` is withdrawn |
| R3 | A partial place is reached by continuation in S3 (`get`, `view`, `change`, `put`). A view form is later sugar, not designed here |
| R4 | Variant steps are `::Variant` then a payload position, the position optional for a one-slot payload. A payload of several slots is reached one slot at a time |
| R5 | List and map steps are `MaybeKey` steps in S3, identified by `Hash`. A list step is a position, never an item |
| R6 | The handle door is `[field_syntax]` on a method taking a `Key<T, _>`. It replaces the rule keyed on `Store` and `StoreSome` |
| R7 | No inferred root (`~.x`, `~::Variant`) in these stages |
| R8 | A generic struct's key infers its arguments from the expected type (`Pair.left`). No `Pair<i32>.left` |
| R9 | Where `S` names both a type and a value, the value wins |
| R10 | `TupleKey` gains identity and in-place access in S1. Unifying it with `Key`, and a labelled tuple's key, stay open |
| R11 | Natively a key carries its access (§4 (a)) |
| R12 | A key to a field holding a closure is an ordinary key |
| R13 | No library-defined steps |
| R14 | The names stand: `KeyPath`, `MaybeKey`, `[field_syntax]` |

B711 is ready to queue by stage. B753 (a scalar view returned through `borrows`) was a prerequisite of S1's accessor and is fixed on `next` (2026-11-25). What it left is B758: a GENERIC view return used at a scalar is still wrong on JS, and `fun at<F>(s: &mut S, k: Key<S, F>): &mut F borrows s` is exactly that. B758 goes before S1, or S1 carries it. Update 2026-11-26: B758 is fixed on `next` (local): the scalar-ness of a bare view return is decided at the instance by caller and callee alike, pinned for the accessor's shape on both backends. B760 (native: no lifetime when a view return borrows one of two view parameters) is open and S1 may meet it.

## 8b. Rulings (2026-12-04)

The decisions the stages left open (S2b to S5, forty of them) were put to the owner and ruled. Each stage's list in the tracker item B711 stands as built, with these changes:

| Subject | Ruling |
|---|---|
| The family's spelling | `Key::fields<S>()` stays (§3.8.1's (b)) |
| The derives | Not migrated onto the family yet |
| `print` and `dbg` of a key | Show the key as written, as `debug()` does (to build) |
| `parse` of an entry the map's key type can never make | Refused (overrules S4's "parses and reaches nothing"; to build) |
| A failed decode's placeholder | Stands; JS panics by name where a total one is used, as native does (to build) |
| `Key::` completion and hover on `fields` | To build |
| A written multi-step key past the per-step bound | Kept as the escape hatch, documented as the coarse path |
| An entry step carrying the key's wire encoding | A later stage, on a consumer's need |
| `for` over a concrete family | Not in these stages; wanted soon, as the tuple comprehension's unrolled `for` (B183) |
| `[reactive(name = "..")]` on a struct field | Stays refused |

## 9. Rev 1 against the code

| Rev 1 said | The code says |
|---|---|
| §4: the contract hash "appears to fill each slot with its resolved type NAME", so an index encoding could pair values with the wrong fields | Since B525 the hash covers each non-std struct's fields, in order, with their types, recursively. Only std's types and `external` structs are name-only |
| §3: "`S.x` is hidden wherever `x` is", and `all()` lists only the visible fields | There is no per-field visibility. The one exception is a field std labels `[internal]`, which is not a member outside std; a key to it is refused there the same way |
| §1, §6: keys let `PartialEq`, `Json` and `Wire` "move out of the compiler" | All six derives are std macros already. Keys turn generated text into generic code |
| §4: natively "an offset table"; "neither needs a key-per-field function" | A native struct is a named Rust struct. A key needs to carry its access or the compiler must generate a match per struct |
| §2.2: "`~` is free" | True of the lexer and grammar. The editor already shows `~Type` for a hinted type |
| §2.4: `&mut s[k]` follows "the same rules as field access" | True for a compiler-known place. No library value can do it: closures cannot return views |
| §2.1: `Pair<i32>.left` | `<` after a name is a comparison unless `::` follows |
| §2.5: a path through a variant is `Key<S, Option<P>>` | There is no `Option<P>` at that place to view, and a payload of several fields has no view as a whole |
