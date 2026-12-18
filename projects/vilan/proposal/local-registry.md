# A local package registry

Status: RULED 2026-12-18. The owner accepted the six recommendations of tracker
F205 ("Recs accepted for the registry") and added one: a package can be added
from a GitHub URL. They are rulings R1 to R7 in section 9; R8 (the optional `.git` suffix) followed the same day. Nothing is built.
Written from the source as of next @9442da90.

## 0. The answer up front

A registry is a directory on the machine: `~/.vilan/registry`. A package in it
is a library's own tree under `<name>/<version>/`. A manifest names it by
version, `lucide = "0.1"`, and the toolchain resolves that to the directory, after
which it is an ordinary path dependency. There is no server, no index, no
resolver and no lock file.

Packages get into the registry three ways: the toolchain's installers place the
first-party ones, `vilan registry add` copies one from a directory or from a
GitHub URL, and `vilan registry link` points at a directory that stays where it
is.

## 1. The problem

The owner's Windows app takes lucide through the WSL share into a clone of the
compiler:

```toml
[package.dependencies]
lucide = { path = "<the WSL share>/<the clone>/vilan/packages/lucide" }
```

That path is one machine's. Tracker F184 (1) says the same thing from the other
side: nothing in a release ships `vilan/packages`, so a package outside std
reaches nobody outside a clone.

## 2. What exists

- The manifest parses a registry dependency in both spellings, `dep = "1.2"`
  and `{ version, registry }` (`manifest::Dependency`), and refuses it:
  "registry dependency `x` is not yet supported (a dependency is a local `path`
  or a `git` repository today)".
- `path` and `git` dependencies resolve. A git dependency pins a `tag` or a
  `rev`, is fetched once into `~/.vilan/git-deps/<key>/` by shelling to `git`,
  and from there is a path dependency (`git_dep.rs`). The language server never
  fetches.
- `distribution.md` section 5 deferred a real registry until there is demand
  for one. This paper does not reopen that: it gives the manifest's existing
  spelling a meaning on one machine.
- A `[library]` has a `name` and no `version`.

## 3. The model

### 3.1 The directory

```
~/.vilan/registry/
  lucide/
    0.1.0/                 the library's tree: vilan.toml, src/, LICENSE
    0.1.0.source.toml      where it came from (section 5.4)
    .link                  optional: a path to a directory that stands in
```

- The root is `~/.vilan/registry`, under the user profile on Windows, beside the
  toolchain. `VILAN_REGISTRY` names another root. (R1)
- A package directory is the `[library]` name. A version directory is the
  library's `version`, three numbers.
- Nothing else is read. A directory that is not a library with that name and
  that version is reported, not skipped.

### 3.2 A library's version

`[library]` gains `version = "MAJOR.MINOR.PATCH"`: three non-negative integers.
It is required to enter the registry and optional otherwise. lucide takes
`0.1.0`, its own version, not the upstream icon set's (which stays in its
README and its generated header). (R2)

### 3.3 The requirement

`lucide = "0.1"` is a version PREFIX: (R2)

| written | takes |
|---|---|
| `"0.1.3"` | exactly 0.1.3 |
| `"0.1"` | the highest 0.1.x present |
| `"0"` | the highest 0.x.y present |
| `"*"` | the highest present |

Versions compare number by number. There are no ranges, no pre-release tags
and no lock file: with one directory on one machine there is nothing to
resolve against and nothing to lock. When more than one version matched, a
build says which it took, once, on standard error.

The table form `{ version = "0.1" }` means the same. `registry = "name"` stays
parsed and refused: named and remote registries are not this paper.

### 3.4 Resolution

`DependencySource::Registry` resolves where a git dependency does
(`manifest::resolve_dependency_edges`): the registry answers a directory, and
from there the dependency is a path dependency. It is read-only and offline in
every command, the language server included.

A miss is one message that names the root and what to run:

```
dependency `lucide = "0.1"`: no version 0.1.x of `lucide` in the registry at
~/.vilan/registry (it has 0.2.0). Add one with `vilan registry add <directory or URL>`
```

In a workspace a registry dependency is declared like a path one, and
`project = true` inherits it. No new rule. (R6)

### 3.5 Links

`vilan registry link <dir>` writes `<root>/<name>/.link`, a text file holding
the directory's absolute path. It is a pointer the resolver follows, not a
symbolic link: Windows needs a privilege to make those, and the owner's case
points through the WSL share. (R3)

A linked directory is a candidate at the version its own manifest states at the
time of the build. When it matches the requirement it is taken ahead of the
copies, since using it is why it was linked. When it does not match, the copies
are tried and the build says the link was passed over and why. A link whose
directory is gone is an error, not a silent fall back to a copy.

## 4. First-party packages

The release archives carry `vilan/packages/*`, and every installer places them
in the registry: `install.sh`, `install.ps1`, `vilan upgrade`, the npm package,
the Homebrew formula, `install-dev.sh`. `lucide = "0.1"` then works on a fresh
machine with no command. That answers F184 (1). (R4)

An installer writes `<name>/<version>/` and nothing else. It never touches a
link, and it replaces a version directory only when that directory came from an
installer (section 5.4's record says so).

## 5. The commands (R5)

### 5.1 `vilan registry add <directory>`

Copies a library into the registry under the name and version its manifest
gives. Refuses a directory that is not a `[library]`, or has no `version`, and
says which. Refuses to replace a version that is already there with a different
tree, unless that entry came from the same source (section 5.4): adding the same
thing again refreshes it.

The copy lands in a staging sibling and is renamed into place, as a git
dependency's checkout is, so a registry never shows half a package.

### 5.2 `vilan registry add <URL>` (R7)

The owner: "an option to add a package to the registry from a github url like
`https://github.com/vilan-lang/vilan/tree/main/vilan/packages/lucide` would be a
quick and dirty remote package registry system."

Two spellings, one mechanism:

```
vilan registry add https://github.com/<owner>/<repo>/tree/<ref>/<directory>
vilan registry add --git <url> [--tag T | --rev R | --branch B] [--dir D]
```

- The GitHub form is read into the second: the repository, a ref, a directory.
  A ref may contain `/`, so `tree/release/0.58/x` is ambiguous on its face; the
  refs the repository has (`git ls-remote`) decide, longest match first. A URL
  with no `tree/` part is the repository's root at its default branch.
- The ref is resolved to a commit ONCE, at the add. What enters the registry is
  a copy of the directory at that commit. A branch is a moving name, and the
  registry does not move with it: running the same `add` again takes the
  branch's new commit and refreshes the entry.
- It shells to `git`, as git dependencies do (the user's credentials and
  rewrites apply; `GIT_TERMINAL_PROMPT=0`; the same guards against a URL or a
  ref that would read as an option). A shallow fetch of the one commit into a
  staging directory, then section 5.1's checks and copy.
- The `.git` suffix is optional in both spellings. A git dependency already
  reads `.../vilan`, `.../vilan/`, `.../vilan.git` and `.../vilan.git/` as one
  repository (`git_dep::normalize_url`), and the recorded source uses that one
  normalized spelling, so the same repository added with and without the
  suffix is the same source.
- Only `add` reaches the network. Resolution never does.

### 5.3 `link`, `list`, `remove`

- `vilan registry link <directory>`: section 3.5. `vilan registry link --remove
  <name>` takes the pointer away.
- `vilan registry list`: each package, its versions, where each came from, and
  its link if it has one.
- `vilan registry remove <name> [version]`: one version, or the package.

### 5.4 Where an entry came from

Beside each version directory, `<version>.source.toml`:

```toml
kind = "directory"            # or "git", or "toolchain"
directory = "<absolute path>" # kind = "directory"
git = "https://github.com/vilan-lang/vilan"   # kind = "git"
rev = "<the commit it was copied at>"
dir = "vilan/packages/lucide"
toolchain = "0.59.0"          # kind = "toolchain"
```

It is what `list` prints, what lets an `add` of the same source refresh its own
entry and refuse another's, and what tells an installer the entry is its to
replace.

## 6. Trust

A registry package is a dependency like a git one. Its build hooks do not run,
and the build says so in the one dim line a dependency's hooks already get.
A package added from a URL is code from that URL at that commit; the commit is
recorded and printed at the add.

## 7. Slices

- **S1.** `[library] version`; the resolver for `name = "version"` and
  `{ version }` against the directory, links included; `vilan registry add
  <directory>`, `link`, `list`, `remove`; the missing-package message; lucide's
  `version = "0.1.0"`; docs (the guide's packages page, the CLI appendix); the
  diagnostics ledger's rows.
- **S2.** `vilan registry add <URL>` and `--git`.
- **S3.** First-party packages in the archives and the installers; the release
  workflow's smoke builds a program that takes lucide by version.
- **Not now.** Named or remote registries, ranges, a lock file, publishing,
  an index.

## 8. Tests each slice owes

- S1: every row of section 3.3's table, with two and three versions present;
  a miss with nothing, and with only other versions; a directory that is not
  the library its path says; a link that matches, one that does not, one whose
  directory is gone; `VILAN_REGISTRY`; `project = true` inheritance; the
  language server resolving the same manifest; `add` refusing each thing it
  refuses; a second `add` of the same directory refreshing, of a different
  directory refusing; a crash between staging and rename leaving no entry.
- S2: the URL forms, a ref with `/`, a URL with no `tree/`, a directory that is
  not a library, an option-shaped URL or ref refused, a second add taking the
  branch's new commit; all against a local repository, no network in the suite.
- S3: each installer's placement and its refusal to touch a link or a
  non-toolchain entry; the archive smoke.

## 9. Rulings (owner, 2026-12-18)

- **R1.** The root is `~/.vilan/registry`; `VILAN_REGISTRY` overrides it.
- **R2.** A library gains a `version`. A requirement is a prefix, and the
  highest match wins.
- **R3.** A link is a pointer file, not a symbolic link.
- **R4.** The toolchain ships the first-party packages into the registry.
- **R5.** The command is `vilan registry`.
- **R6.** In a workspace a registry dependency is declared like a path one, and
  `project = true` inherits it.
- **R7.** `vilan registry add` takes a GitHub URL (section 5.2).
- **R8.** The `.git` suffix on a repository URL is optional ("Agreed, keep the
  suffix optional"), as for git dependencies today.

## 10. Decided in the paper, the owner may overrule

- A branch ref is resolved once and the entry does not follow it (section 5.2).
- A matching link is taken ahead of the copies (section 3.5).
- An entry's source is recorded beside it, and an `add` replaces only its own
  entry (section 5.4).
- lucide's first version is `0.1.0`.
