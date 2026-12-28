# Nextcloud Deck dates: real local time, with offset

Applies to every Deck board, in every project, whenever a card date is set through the
Nextcloud MCP tools: `done`, `duedate` and `startdate` on `deck_create_card` /
`deck_update_card`.

## Finishing a card sets `done`

Moving a card to the Done stack does not mark it done. Finishing a card means both:

1. move it to the Done stack (`deck_reorder_card(..., target_stack_id=<done stack>)`), and
2. set its done time (`deck_update_card(..., done="<timestamp>")`).

## The timestamp comes from `date -Iseconds`

Run `date -Iseconds` in Bash right before the call and pass its output verbatim, e.g.
`2026-12-28T11:50:38+02:00`.

Never write the timestamp yourself. You don't know the current time or the machine's
timezone, and a guessed value lands on the card hours off:

- `2026-12-28` (date only) becomes midnight UTC, the wrong time and often the wrong day.
- `2026-12-28T11:50:38Z` or a value with no offset is read as UTC, shifted by the local
  offset.
- A time made up from context (`T00:00:00`, `T12:00:00`) is simply wrong.

For a `duedate` or `startdate` the user gives ("due Friday at 5"), keep the local offset
from `date +%z` on the value you build, never `Z`.

## Self-check

1. Moved a card to Done? → did you also set `done`?
2. Is the date value the literal output of a `date -Iseconds` call made this turn? → if
   not, run it and use that.
3. Does the value end in `Z`, or have no time or offset? → wrong; rebuild it with the local
   offset.
