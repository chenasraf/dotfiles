# `cp`, `mv` and `rm` are interactive in the Bash tool

The shell the Bash tool runs in loads `aliases.zsh`, which defines:

```zsh
alias cp="cp -iv"
alias mv="mv -iv"
alias rm="rm -iv"
```

So a bare `rm`, `cp` or `mv` in a Bash call runs with `-i`. With no terminal to answer the
prompt, it reads a non-"y" answer and **skips the file**:

- `rm file` asks about every file and deletes nothing.
- `cp a b` / `mv a b` onto an existing `b` leaves `b` untouched ("not overwritten").

The command still exits cleanly enough to look like it worked. The files say otherwise.

## Call the real binary

Prefix with `command` to bypass the alias:

```bash
command rm path/to/file
command cp -R src/ dest/
command mv old new
```

Add `-f` only when overwriting or forcing is actually what you want — it is a separate
decision, not a way to silence the prompt. The same applies inside `xargs`, `find -exec`
and scripts you write: those run the binary directly and are unaffected, so `command` is
only needed at the top level of a Bash call.

## Self-check

1. Is there a bare `rm`, `cp` or `mv` at the start of a command or after `&&`, `;`, `|`?
   → write `command rm` / `command cp` / `command mv`.
2. Did one of them print `not overwritten`, `remove …?`, or nothing at all when you
   expected `->` lines from `-v`? → it was skipped; rerun with `command`.
