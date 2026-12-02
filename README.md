# zettelkasten

A very small system for managing notes (zets), written in Zig.

## Build

```sh
zig build                       # debug build into zig-out/bin/zettelkasten
zig build -Doptimize=ReleaseSafe
zig build test
```

## Configuration

Both variables are required:

- `ZET_DIR` — directory holding the notes.
- `EDITOR` — editor used by `add` and `edit`.

```sh
export ZET_DIR=~/notes
export EDITOR=vim
```

## Layout

Zets live at `$ZET_DIR/{yy}/{yymmddhhmm}.md`, where the name is the local time
the note was created and doubles as its id:

```
$ZET_DIR/26/2609070841.md
```

`2609070841` is the `zet_id`: year `26`, month `09`, day `07`, hour `08`,
minute `41`.

A new zet starts from this template, with the title and body as placeholders
to replace in the editor:

```markdown
# 2609070841 TITLE

tags: #tag1 #tag2 #tag3

BODY
```

## Commands

| Command | Shortcut | Description |
| --- | --- | --- |
| `zettelkasten` | | list the supported operations |
| `zettelkasten add` | `a` | create a zet for the current minute and open it in `$EDITOR` |
| `zettelkasten ls` | `l` | list every zet by its first line |
| `zettelkasten view <zet_id>` | `v` | print a zet to stdout |
| `zettelkasten edit <zet_id>` | `e` | open a zet in `$EDITOR` |
| `zettelkasten delete <zet_id>` | `d` | delete a zet, without confirming |
| `zettelkasten grep <regexp>` | `g` | print every zet matching an extended regexp |

Every command can also be invoked by its first letter: `zettelkasten a` is the
same as `zettelkasten add`, and so on. The first letter is unique for every
command, so a shortcut is never ambiguous.

### Notes on behaviour

- `add` removes the file again if the editor exits without saving, fails, or
  leaves the template untouched, so no empty zets accumulate. Running `add`
  twice in the same minute reopens the existing note.
- `ls` and `grep` print zets oldest first and ignore files that are not named
  like a zet, so other `.md` files under `$ZET_DIR` stay out of the way.
- `grep` matches with `grep -r -l -E`, so the regexp dialect is exactly
  `grep -E`'s, and prints each matching file once in full.
- `delete` does not ask for confirmation, since `$ZET_DIR` is expected to be
  under source control.

## Example

```sh
$ zettelkasten add
26/2612012219.md

$ zettelkasten ls
# 2505091449 ZFS Concepts
# 2505212142 How to run transfer-serv

$ zettelkasten grep 'zpool|vdev'
# 2505091449 ZFS Concepts

tags: #zfs #storage

A zpool is made of vdevs.
```
