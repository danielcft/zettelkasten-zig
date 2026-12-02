This project is called Zettelkasten and is a very small system for managing
notes.

Goals:
- Code should be simple and easy to understand.
- Follow Unix philosophy principles

# Functionalities 

# Zets 
$ZETDIR is an environment variable that sets the location of the notes (zets)
If `$ZET_DIR` is not set, show an error message. 

`$EDITOR` is the editor to open when editing zets
If `$EDITOR` is not set, show an error message.

Zets are stored in `$ZETDIR/{YEAR}/{yymmddhhmm}.md`

The date is the time the zettelkasten was created (or rather, when zettelkasten
add was called). 

Example:
`$ZET_DIR/26/2609070841.md`

where:
26 is the year (2026).
09 is the month
07 is the day
08 is the hour
41 is the minute.

2609070841 is the `zet_id`

## Zet template

````
# {yymmddhhmm} {TITLE}

tags: #tag1 #tag2 #tag3

{BODY}
```
````

## `zettelkasten`
When invoked without parameters it should list the supported operations.

### Shortcuts
Every command can also be invoked by its first letter, so `a` means `add`,
`v` means `view`, and so on:

| Command | Shortcut |
| --- | --- |
| `add` | `a` |
| `ls` | `l` |
| `view` | `v` |
| `edit` | `e` |
| `delete` | `d` |
| `grep` | `g` |

The first letter is unique for every command, so a shortcut is never ambiguous.

## `zettelkasten add`
Open the zet file with $EDITOR.
zet file path is determined based on date and time, see zets section.

The file should be already pre-filled with the zet template.
Title are and body are just placeholders (need to be manually changed).


If editor closes without saving, no file is created.

## `zettelkasten view {zet_id}`
Given a zet name , ie: `2504011406`, print zet content to stdout.

## `zettelkasten edit {zet_id}`
Open zet in $EDITOR

## `zettelkasten ls` 
List zettelkastens.
The list should contain all zetellkastens first line, example:

```
# 2505091449 ZFS Concepts
# 2505212142 How to run transfer-serv
...
```

## `zettelkasten delete {zet_id}`
delete the zettelkasten. No need to ask for confirmation since `$ZET_DIR` is under
source control

## `zettelkasten grep regexp`
Do a grep to try to find matches on a regexp.
If a match is found, print the whole file.
Only print the file once.
By grep, it is meant really to invoke the grep command (with -E flag), or
emulate it somehow. 
It can also be implemented without the external call to grep. As long as the
regexp engine is compatible with grep -E.

