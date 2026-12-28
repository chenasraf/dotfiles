# Nextcloud Deck dates: `done` goes in UTC

Applies to every Deck board, in every project, whenever a card date is set through the
Nextcloud MCP tools: `done`, `duedate` and `startdate` on `deck_create_card` /
`deck_update_card`.

## Finishing a card sets `done`

Moving a card to the Done stack does not mark it done. Finishing a card means both:

1. move it to the Done stack (`deck_reorder_card(..., target_stack_id=<done stack>)`), and
2. set its done time (`deck_update_card(..., done="<timestamp>")`).

## `done` is the current time in UTC, with `Z`

Deck mishandles timestamps with a non-UTC offset: it keeps the wall-clock time and drops the
offset, so `11:50:38+02:00` is stored as `11:50:38` UTC and the card shows done two hours in
the future. The MCP server converts `duedate` and `startdate` to UTC before sending them, but
passes `done` through untouched, so `done` must already be UTC.

Run this right before the call and pass its output verbatim:

```bash
date -u +%Y-%m-%dT%H:%M:%SZ
```

Never write the timestamp yourself — you don't know the current time:

- `date -Iseconds` output (`…+02:00`) → shifted by the local offset.
- A date with no time (`2026-12-28`) or an invented time (`T00:00:00`) → wrong.
- A value with no offset or `Z` → read as UTC, so local time lands hours off.

## `duedate` / `startdate`

The server normalizes these to UTC, so a value with the local offset is correct. For a time
the user gives ("due Friday at 5"), build it with the offset from `date +%z`, e.g.
`2027-01-01T17:00:00+02:00`. Never attach `Z` to a local wall-clock time.

## Self-check

1. Moved a card to Done? → did you also set `done`?
2. Is `done` the literal output of `date -u +%Y-%m-%dT%H:%M:%SZ` run this turn? → if not, run
   it and use that.
3. Does `done` end in `+HH:MM`? → wrong; Deck will shift it. Use the UTC command.
