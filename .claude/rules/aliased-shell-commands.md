# `cp`, `mv`, `rm` and `ls` are aliased in the Bash tool

The shell the Bash tool runs in loads `aliases.zsh`, which defines:

```zsh
alias cp="cp -iv"
alias mv="mv -iv"
alias rm="rm -iv"
alias ls="eza -h --color=auto --icons always"   # also ll, la, l, tree
```

## `cp`, `mv`, `rm` prompt and skip

A bare `rm`, `cp` or `mv` runs with `-i`. With no terminal to answer the prompt, it reads a
non-"y" answer and **skips the file**:

- `rm file` asks about every file and deletes nothing.
- `cp a b` / `mv a b` onto an existing `b` leaves `b` untouched ("not overwritten").

The command still exits cleanly enough to look like it worked. The files say otherwise.

Add `-f` only when overwriting or forcing is actually what you want — it is a separate
decision, not a way to silence the prompt.

## `ls` prints icons

`ls` is eza with `--icons always`, so every entry gets a glyph and a space in front of it,
even when piped. Anything that consumes the names breaks: `$(ls -d …)` yields a path with an
icon prefix ("No such file or directory"), and `ls | grep`, `ls | xargs` and `ls | wc -l` see
mangled names. eza's flags and long-format columns also differ from BSD `ls`.

To find files, prefer the Glob tool or `find`. When the output feeds another command, use
the real `ls`.

## Call the real binary

Prefix with `command` to bypass the alias:

```bash
command rm path/to/file
command cp -R src/ dest/
command mv old new
dir=$(command ls -d ~/some/path/python3*)
```

Only the top level of a Bash call is affected: `xargs`, `find -exec` and scripts you write run
the binary directly.

## Self-check

1. Is there a bare `rm`, `cp`, `mv` or `ls` at the start of a command, after `&&`, `;`, `|`,
   or inside `$(…)`? → write `command rm` / `command cp` / `command mv` / `command ls`.
2. Did `rm`/`cp`/`mv` print `not overwritten`, `remove …?`, or no `->` lines from `-v`? → it
   was skipped; rerun with `command`.
3. Did a path from `ls` come back "No such file or directory" with a stray leading
   character? → that's the eza icon; use `command ls`.
