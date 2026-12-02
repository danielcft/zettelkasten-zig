# Implementation Notes

Zettelkasten implemented in Zig 0.17.1 following [`SPEC.md`](SPEC.md).

## Files

- **`src/zet.zig`** (126 lines) — the core vocabulary: zet ids, path layout, the
  template, and the local-time clock. Has unit tests.
- **`src/main.zig`** (341 lines) — the CLI: one small function per command.
- **`build.zig`**, **`build.zig.zon`**, **`README.md`**.

## All spec commands work

`add`, `ls`, `view`, `edit`, `delete`, `grep`, plus bare `zettelkasten` printing
the operations. Missing `ZET_DIR` or `EDITOR` produce clear errors and exit 1.
Every command also accepts a single-letter shortcut (its first letter): `a` for
`add`, `l` for `ls`, and so on. The first letters are unique, so dispatch stays
unambiguous.

## Notable decisions

**Timestamps use `localtime_r`.** Zig's std only does UTC date math, but a notes
tool should name files in your local time, so the build links libc for this one
call.

**Commands are matched by `isCommand`.** It accepts the full name or its
single-letter shortcut, relying on every command's first letter being unique.
A full word therefore keeps working exactly as before.

**`grep` shells out to `grep -r -l -E`.** Recursing from the directory (rather
than passing every path as an argument) means the regexp dialect is exactly
grep's, `-l` gives the "print each file only once" rule for free, and there is
no `ARG_MAX` ceiling — verified at ~5,900 notes in 0.6s.

**Two things in the spec were ambiguous**, and were resolved toward safety:

- *"If editor closes without saving, no file is created."* The saved contents
  are compared against the template rather than the mtime, which also handles
  coarse filesystem timestamps and editors that save without changes. `add`
  likewise cleans up if the editor fails or cannot be found, so failed attempts
  never leave stray files.
- Running `add` twice in the same minute reopens the existing note instead of
  overwriting it.

## Testing

Beyond the unit tests (`zig build test`), the binary was exercised end to end
with fake editors covering save / no-save / failure / missing-binary, and the
following were checked: cross-year sorting, empty and no-trailing-newline files,
invalid ids, relative `ZET_DIR`, and ERE constructs (`|`, `[0-9]`, `^`, `\.`,
`()`, `+`, `{2,}`, leading-dash patterns, invalid regexps).

Two bugs surfaced and were fixed during that testing:

1. `yearOf` returned a slice into a by-value parameter (dangling pointer, caused
   a `BadPathName` on the very first `add`).
2. A failing editor originally left the template file behind.

## Open question

`ls` and `grep` deliberately ignore `.md` files that are not named like a zet
(e.g. a `README.md` in `$ZET_DIR`). The spec does not mention this case; they
could be included instead.
