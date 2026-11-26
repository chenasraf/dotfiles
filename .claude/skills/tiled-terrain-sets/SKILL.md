---
name: tiled-terrain-sets
description:
  Copy a hand-marked Tiled terrain (Wang) set onto other blocks of a tileset that share its layout,
  find those blocks, and set terrain colours from the tile art. This skill should be used when the
  user has marked one terrain set in a .tsx and wants the same marking on other colour variants
  ("mark the rest of the grass", "do the same for the snow block below"), asks which blocks of a
  sheet share a layout, or wants terrain colours matched, tinted or darkened to the tiles.
argument-hint: <tsx> <source set> [what to mark]
---

# Tiled terrain sets

Sheets such as Puny World or most RPG-style packs repeat one terrain layout per colour: every
grass shade, snow, sand and so on is the same 4×4 or 47-tile block in a different place. The user
marks one block by hand in Tiled, and `scripts/tiled_terrain.py` stamps that marking onto the
others. It needs `python3` and ImageMagick (`magick`).

```bash
T=~/.claude/skills/tiled-terrain-sets/scripts/tiled_terrain.py
python3 $T list    sheet.tsx                          # sets, types, tile counts, colours
python3 $T find    sheet.tsx "Grass 1"                # every shift whose transparency matches
python3 $T match   sheet.tsx "Grass 1" --down 8       # check one shift
python3 $T clone   sheet.tsx "Grass 1" --down 8 --name "Grass 3" [--terrain Grass] [--color auto|#hex]
                   [--skip-filled] [--cols A-B --type edge] [--force]
python3 $T recolor sheet.tsx ["Grass 3" ...] [--darken 0.6 | --exact]
python3 $T sort    sheet.tsx [--slack 4]              # order sets as they sit on the sheet
```

`sort` reads the sheet column by column, left to right, and each column top to bottom. A set joins
a column when its leftmost tile is within `--slack` columns of a set already in it, so layouts
without fill tiles and blocks packed side by side stay together. Run it after adding sets, and
diff the sorted `<wangtile>`/`<wangcolor>` lines against a copy to show only the order changed.

`--down`/`--right` are the shift from the source set's tiles. When the user gives a target's
top-left tile id, shift by `target - source_top_left`: rows `÷ columns`, columns `mod columns`.

## Workflow

1. **`list`** to see what the user has marked. Use their best-marked set as the source. When two
   sets are already marked, check that one reproduces the other: clone it under a scratch name in
   a copy of the tsx and diff the `<wangtile>` lines.
2. **`find`** the targets, even when the user names them. It lists every shift where all of the
   source's tiles have identical transparency, and notes shifts whose tiles are already in a set.
   It often turns up blocks the user didn't mention, so tell them about those rather than marking
   them unasked.
3. **Look at each target** before cloning: crop it out and view it, e.g.
   `magick sheet.png -crop 256x64+0+320 +repage -background magenta -flatten -scale 200% out.png`.
   A transparency match proves the shape, not the meaning. A block of water edges can share a
   grass block's outline.
4. **`clone`** each block. It refuses a shift whose transparency differs (`--force` overrides; only
   use it when the user has confirmed the art matches). It rejects a duplicate set name, shifts the
   display tile along with the tiles, and adds the set after the last one.
5. **Colours**: `--color auto` on clone, or `recolor` afterwards, samples the display tile's average
   opaque colour and multiplies it by `--darken` (0.6 by default). Near-white art gets a grey-blue
   tint instead, since darkening it only gives grey. `--exact` uses the raw colour, which makes the
   markings hard to see over the art in the tileset editor, so warn about that.
6. `xmllint --noout` the tsx, then tell the user to **reload the tileset in Tiled before saving
   there**. Saving a tileset Tiled already has open writes its in-memory copy over these edits.

## Blocks `find` can't see

`find` needs identical transparency, which only holds for art with transparent edges. Many sheets
draw the same layout with **shadowed or wall-face edges** instead (floors, roofs, carpets), so
the alpha differs while the tile positions don't. For those:

- Locate them by structure instead. Scan for blocks where every layout tile has art and the
  source's empty tiles (blob holes) are empty in the target too, and accept that some sets draw
  art into a hole. Then render a contact sheet of the candidates and judge each one by eye.
  `magick` here has no fonts, so `-annotate` fails: keep labels in the order you stacked them.
- Render the whole sheet with every already-marked tile dimmed to spot what is left:
  `magick sheet.png -fill '#000000c0' -draw "rectangle …"` per marked tile.
- Clone the confirmed ones with `--force`; say in the report that they were checked by eye.

Shapes that differ from the source:

- **No fill tiles** (the layout without its plain squares, or their columns hold another set's
  tiles): `--skip-filled` leaves out the all-terrain tiles and picks a layout tile for display.
  Check the far side of the layout too: some sheets put the plain fill block to the right.
- **Strip-only blocks** (a 4×4 of one vertical strip, a 3×3 with holes where strips meet, a
  horizontal strip and a lone tile): the source's matching strip block marks edges only, so copy
  just its columns as an **edge set**, `--cols A-B --type edge`. Its brush paints paths and
  junctions and never tries to fill an area. `--type` refuses tiles that use slots the type lacks.
- **Outline layouts** (frames with transparent insides) have the full layout shape but empty
  interior tiles, so a "every tile has art" scan misses them. Clone them like a full layout.
- **Shapes no part of the source covers** (e.g. a one-wide strip beside a solid 3×3): write one
  colour's `<wangtile>` lines by hand from what each tile shows, as their own set, then `clone`
  that set onto its colour variants and `recolor` them.
- **Animation frames** (a block repeated a few rows down with identical shape and only the
  edges changed) are not terrains. Leave them out of every set; they belong in tile animations.

## What is not copied

- Per-tile `probability` and other `<tile>` properties live outside the terrain set. Point out
  any the source has, and ask before copying them. When asked, `weights TSX SOURCE TARGET...`
  copies the source's fill-tile probabilities by position in the fill block, and skips targets
  whose fill tiles are laid out differently.
- Weights only suit fills whose tiles join in any order (grass, sand, snow, cobbles). Pattern
  fills (bricks, shingles) carry each tile into the next, so the brush scrambles them whatever the
  weights. Before weighting, score each fill: compare the edge-pixel difference over every tile
  pair with the drawn neighbours' difference. About 1.5× or less means random order is fine.
  Patterns score around 2×, and their first tile doesn't even join itself. Leave patterns
  unweighted and suggest painting their interiors with the Shape Fill tool, which lays a
  multi-tile stamp out in order.
- Tiles nobody can mark, such as a lone island tile (all eight `wangid` slots 0 means "no
  terrain"), stay unmarked in the source and the copy alike.

## Reading a wangid

`wangid` lists eight slots clockwise from the top: **top, top-right, right, bottom-right, bottom,
bottom-left, left, top-left**. Edge sets use the even slots, corner sets the odd ones, and mixed
sets use all eight. `0` means no terrain, and `n` means the set's nth `<wangcolor>`.

## Limits

- Grid tilesets only. Image-collection tilesets have no grid to shift along, and the script stops
  on one.
- `recolor` samples a multi-terrain set only for terrains that have their own `tile` attribute.
  It skips the others and says so.
- The script edits the tsx as text, so the rest of the file stays as Tiled wrote it.
  Hand-written XML with unusual attribute layout may not match its patterns. When a command finds
  nothing it should have, read the file.
