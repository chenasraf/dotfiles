#!/usr/bin/env python3
"""Clone and recolour terrain (Wang) sets in a Tiled .tsx tileset.

Commands:
  list     TSX                                   show each terrain set: type, tile count, colours
  find     TSX SET                               list every shift where the transparency matches
  match    TSX SET --down R [--right C]          check the shifted block has the same transparency
  clone    TSX SET --down R [--right C] --name N [--terrain T] [--color HEX|auto] [--force]
  recolor  TSX [SET ...] [--darken F] [--exact]  set terrain colours from the tile art
  sort     TSX [--slack N]                       order sets by sheet position, column by column
  weights  TSX SET TARGET...                     copy SET's fill-tile probabilities to TARGETs

The tsx is edited as text so the rest of the file stays byte-for-byte as Tiled wrote it.
Needs ImageMagick (`magick`) to read the tileset image.
"""

import argparse
import os
import re
import subprocess
import sys

WANGSET_RE = re.compile(r'( *)<wangset\b([^>]*)>(.*?)</wangset>\n', re.S)
WANGTILE_RE = re.compile(r'<wangtile tileid="(\d+)" wangid="([^"]*)"/>')
WANGCOLOR_RE = re.compile(r'<wangcolor\b[^>]*/>')


def attr(text, name):
    m = re.search(r'\b%s="([^"]*)"' % name, text)
    return m.group(1) if m else None


def set_attr(tag, name, value):
    return re.sub(r'\b%s="[^"]*"' % name, '%s="%s"' % (name, value), tag, count=1)


def fail(msg):
    sys.exit('error: ' + msg)


class Tileset:
    def __init__(self, path):
        self.path = path
        with open(path, encoding='utf-8') as f:
            self.text = f.read()
        head = re.search(r'<tileset\b[^>]*>', self.text).group(0)
        self.tw = int(attr(head, 'tilewidth'))
        self.th = int(attr(head, 'tileheight'))
        self.count = int(attr(head, 'tilecount'))
        self.columns = int(attr(head, 'columns'))
        self.spacing = int(attr(head, 'spacing') or 0)
        self.margin = int(attr(head, 'margin') or 0)
        if self.columns == 0:
            fail('image-collection tilesets have no grid to shift along')
        image = re.search(r'<image\b[^>]*/>', self.text).group(0)
        self.image = os.path.join(os.path.dirname(os.path.abspath(path)), attr(image, 'source'))
        self._pixels = None

    def wangsets(self):
        for m in WANGSET_RE.finditer(self.text):
            yield {
                'match': m,
                'name': attr(m.group(2), 'name'),
                'type': attr(m.group(2), 'type'),
                'tile': int(attr(m.group(2), 'tile') or -1),
                'tiles': [(int(i), w) for i, w in WANGTILE_RE.findall(m.group(3))],
                'colors': WANGCOLOR_RE.findall(m.group(3)),
            }

    def wangset(self, name):
        for ws in self.wangsets():
            if ws['name'] == name:
                return ws
        fail('no terrain set named %r (have: %s)' % (name, ', '.join(w['name'] for w in self.wangsets())))

    def pixels(self):
        if self._pixels is None:
            out = subprocess.run(['magick', self.image, '-format', '%w %h', 'info:'],
                                 capture_output=True, text=True, check=True).stdout.split()
            self.iw, self.ih = int(out[0]), int(out[1])
            self._pixels = subprocess.run(['magick', self.image, '-depth', '8', 'rgba:-'],
                                          capture_output=True, check=True).stdout
        return self._pixels

    def tile_rgba(self, tile):
        data = self.pixels()
        col, row = tile % self.columns, tile // self.columns
        x0 = self.margin + col * (self.tw + self.spacing)
        y0 = self.margin + row * (self.th + self.spacing)
        rows = []
        for y in range(y0, y0 + self.th):
            start = (y * self.iw + x0) * 4
            rows.append(data[start:start + self.tw * 4])
        return rows

    def tile_alpha(self, tile):
        return b''.join(r[3::4] for r in self.tile_rgba(tile))

    def tile_average(self, tile):
        total = [0, 0, 0]
        n = 0
        for r in self.tile_rgba(tile):
            for i in range(0, len(r), 4):
                if r[i + 3]:
                    for c in range(3):
                        total[c] += r[i + c]
                    n += 1
        if n == 0:
            return None
        return tuple(round(t / n) for t in total)

    def save(self):
        with open(self.path, 'w', encoding='utf-8') as f:
            f.write(self.text)


def shift(ts, args):
    return args.down * ts.columns + args.right


def check_match(ts, ws, offset):
    """Returns the source tiles whose shifted twin differs in transparency."""
    bad = []
    for tile, _ in ws['tiles']:
        target = tile + offset
        if not 0 <= target < ts.count:
            fail('tile %d shifted by %d is outside the tileset (%d tiles)' % (tile, offset, ts.count))
        if ts.tile_alpha(tile) != ts.tile_alpha(target):
            bad.append((tile, target))
    return bad


def color_for(ts, tile, darken, exact):
    avg = ts.tile_average(tile)
    if avg is None:
        return None
    if exact:
        rgb = avg
    else:
        luma = (0.299 * avg[0] + 0.587 * avg[1] + 0.114 * avg[2]) / 255
        if luma > 0.85:
            # Near-white art: darkening alone gives a flat grey, so tint it toward blue.
            rgb = (round(avg[0] * 0.52), round(avg[1] * 0.61), round(avg[2] * 0.71))
        else:
            rgb = tuple(round(c * darken) for c in avg)
    return '#%02x%02x%02x' % rgb


def cmd_list(ts, args):
    for ws in ts.wangsets():
        colors = ', '.join('%s %s' % (attr(c, 'name') or '(unnamed)', attr(c, 'color')) for c in ws['colors'])
        print('%-20s %-7s tiles=%-4d display=%-6d %s' % (ws['name'], ws['type'], len(ws['tiles']), ws['tile'], colors))


def cmd_find(ts, args):
    ws = ts.wangset(args.set)
    tiles = [t for t, _ in ws['tiles']]
    alpha = {}

    def a(t):
        if t not in alpha:
            alpha[t] = ts.tile_alpha(t)
        return alpha[t]

    src = [(t, a(t)) for t in tiles]
    cols = [t % ts.columns for t in tiles]
    rows = [t // ts.columns for t in tiles]
    nrows = ts.count // ts.columns
    taken = {t for w in ts.wangsets() for t, _ in w['tiles']}
    hits = 0
    for dr in range(-min(rows), nrows - max(rows)):
        for dc in range(-min(cols), ts.columns - max(cols)):
            if dr == 0 and dc == 0:
                continue
            offset = dr * ts.columns + dc
            if all(a(t + offset) == al for t, al in src):
                used = sum(1 for t in tiles if t + offset in taken)
                note = '' if not used else '  (%d tiles already in a set)' % used
                print('--down %d --right %d  (offset %+d, display tile %d)%s'
                      % (dr, dc, offset, ws['tile'] + offset, note))
                hits += 1
    if not hits:
        print('no other block matches the transparency of %r' % ws['name'])


def cmd_match(ts, args):
    ws = ts.wangset(args.set)
    offset = shift(ts, args)
    bad = check_match(ts, ws, offset)
    if bad:
        print('MISMATCH: %d of %d tiles differ in transparency' % (len(bad), len(ws['tiles'])))
        for s, t in bad[:20]:
            print('  %d -> %d' % (s, t))
        sys.exit(1)
    print('match: all %d tiles of %r line up with their twins %+d ids away' % (len(ws['tiles']), ws['name'], offset))


def cmd_clone(ts, args):
    ws = ts.wangset(args.set)
    if any(w['name'] == args.name for w in ts.wangsets()):
        fail('a terrain set named %r already exists' % args.name)
    if len(ws['colors']) != 1 and args.terrain:
        fail('--terrain only applies to single-terrain sets')
    offset = shift(ts, args)
    if args.skip_filled:
        ws = dict(ws, tiles=[(t, w) for t, w in ws['tiles'] if set(w.split(',')) != {'1'}])
    if args.cols:
        lo, hi = (int(v) for v in args.cols.split('-'))
        ws = dict(ws, tiles=[(t, w) for t, w in ws['tiles'] if lo <= t % ts.columns <= hi])
    if args.type:
        slots = {'edge': range(1, 8, 2), 'corner': range(0, 8, 2)}.get(args.type, ())
        used = [t for t, w in ws['tiles'] if any(w.split(',')[i] != '0' for i in slots)]
        if used:
            fail('tile %d marks %s slots a %s set has no room for' % (
                used[0], 'corner' if args.type == 'edge' else 'edge', args.type))
    if not ws['tiles']:
        fail('no source tiles left to copy')
    bad = check_match(ts, ws, offset)
    if bad and not args.force:
        fail('%d of %d tiles differ in transparency after shifting by %+d (first: %d -> %d); '
             'pass --force to clone anyway' % (len(bad), len(ws['tiles']), offset, *bad[0]))
    taken = {t for w in ts.wangsets() for t, _ in w['tiles']}
    overlap = [t + offset for t, _ in ws['tiles'] if t + offset in taken]
    if overlap:
        print('warning: %d target tiles already belong to another set (first: %d)' % (len(overlap), overlap[0]))

    m = ws['match']
    indent = m.group(1)
    head = m.group(2)
    head = set_attr(head, 'name', args.name)
    kept = {t for t, _ in ws['tiles']}
    display = ws['tile'] + offset if ws['tile'] >= 0 else -1
    if ws['tile'] not in kept and kept:
        # The display tile was a skipped fill tile: use the kept tile that is most nearly filled.
        display = max(ws['tiles'], key=lambda tw: tw[1].count('1'))[0] + offset
    head = set_attr(head, 'tile', str(display))
    if args.type:
        head = set_attr(head, 'type', args.type)
    body = m.group(3)
    body = re.sub(r'\n *<wangtile tileid="(\d+)"[^>]*/>',
                  lambda t: t.group(0) if int(t.group(1)) in kept else '', body)
    body = WANGTILE_RE.sub(lambda t: '<wangtile tileid="%d" wangid="%s"/>' % (int(t.group(1)) + offset, t.group(2)), body)

    def fix_color(c):
        tag = c.group(0)
        if args.terrain:
            tag = set_attr(tag, 'name', args.terrain)
        if attr(tag, 'tile') not in (None, '-1'):
            tag = set_attr(tag, 'tile', str(int(attr(tag, 'tile')) + offset))
        if args.color:
            hexc = args.color
            if hexc == 'auto':
                src = int(attr(tag, 'tile')) if attr(tag, 'tile') not in (None, '-1') else display
                hexc = color_for(ts, src, args.darken, False) or attr(tag, 'color')
            tag = set_attr(tag, 'color', hexc)
        return tag

    body = WANGCOLOR_RE.sub(fix_color, body)
    block = '%s<wangset%s>%s</wangset>\n' % (indent, head, body)

    last = list(ts.wangsets())[-1]['match']
    ts.text = ts.text[:last.end()] + block + ts.text[last.end():]
    ts.save()
    print('cloned %r -> %r: %d tiles shifted %+d, display tile %d%s' % (
        ws['name'], args.name, len(kept), offset, display,
        '' if not bad else ' (FORCED past %d mismatches)' % len(bad)))


def cmd_recolor(ts, args):
    names = set(args.sets)
    changes = []
    for ws in ts.wangsets():
        if names and ws['name'] not in names:
            continue
        for tag in ws['colors']:
            src = attr(tag, 'tile')
            src = int(src) if src not in (None, '-1') else ws['tile']
            if src < 0:
                print('skip %r / %r: no display tile to sample' % (ws['name'], attr(tag, 'name')))
                continue
            if len(ws['colors']) > 1 and attr(tag, 'tile') in (None, '-1'):
                print('skip %r / %r: multi-terrain set, give the terrain its own tile to sample'
                      % (ws['name'], attr(tag, 'name')))
                continue
            new = color_for(ts, src, args.darken, args.exact)
            if new:
                changes.append((ws['match'].start(), ws['match'].end(), tag, set_attr(tag, 'color', new), ws['name']))
    missing = names - {w['name'] for w in ts.wangsets()}
    if missing:
        fail('no terrain set named %s' % ', '.join(sorted(missing)))
    for start, end, old, new, name in sorted(changes, reverse=True):
        segment = ts.text[start:end].replace(old, new, 1)
        ts.text = ts.text[:start] + segment + ts.text[end:]
        print('%-20s %s -> %s' % (name, attr(old, 'color'), attr(new, 'color')))
    ts.save()


TILE_RE = re.compile(r' *<tile id="(\d+)"[^>]*?(?:/>|>.*?</tile>)\n', re.S)


def fill_tiles(ws):
    """Tiles marked with one terrain on every slot their set's type uses."""
    slots = {'edge': range(0, 8, 2), 'corner': range(1, 8, 2)}.get(ws['type'], range(8))
    out = []
    for t, w in ws['tiles']:
        vals = {w.split(',')[i] for i in slots}
        if len(vals) == 1 and vals != {'0'}:
            out.append(t)
    return sorted(out)


def cmd_weights(ts, args):
    head_end = ts.text.index('<wangsets>')
    image_end = re.search(r'<image\b[^>]*/>\n', ts.text).end()
    region = ts.text[image_end:head_end]
    elems = {int(m.group(1)): m.group(0) for m in TILE_RE.finditer(region)}
    if ''.join(elems.values()).strip() != region.strip():
        fail('unexpected content between <image> and <wangsets>; edit the weights by hand')

    def prob(t):
        e = elems.get(t)
        p = e and attr(e.split('>')[0], 'probability')
        return float(p) if p else 1.0

    src = ts.wangset(args.set)
    sfill = fill_tiles(src)
    if not sfill:
        fail('%r has no fill tiles' % src['name'])
    origin = (min(t // ts.columns for t in sfill), min(t % ts.columns for t in sfill))
    pattern = {(t // ts.columns - origin[0], t % ts.columns - origin[1]): prob(t) for t in sfill}

    for name in args.targets:
        ws = ts.wangset(name)
        fill = fill_tiles(ws)
        if not fill:
            print('skip %r: no fill tiles' % name)
            continue
        o = (min(t // ts.columns for t in fill), min(t % ts.columns for t in fill))
        pos = {(t // ts.columns - o[0], t % ts.columns - o[1]): t for t in fill}
        if set(pos) != set(pattern):
            print('skip %r: its fill tiles are laid out differently from %r' % (name, src['name']))
            continue
        for rc, t in pos.items():
            p = pattern[rc]
            e = elems.get(t)
            if e is None:
                if p != 1.0:
                    elems[t] = ' <tile id="%d" probability="%g"/>\n' % (t, p)
                continue
            open_tag = e.split('>')[0]
            stripped = re.sub(r' probability="[^"]*"', '', open_tag)
            new_open = stripped if p == 1.0 else stripped.replace('<tile id="%d"' % t, '<tile id="%d" probability="%g"' % (t, p), 1)
            if new_open.rstrip('/').strip() == '<tile id="%d"' % t and e.rstrip().endswith('/>'):
                del elems[t]
            else:
                elems[t] = new_open + e[len(open_tag):]
        print('%-20s weights from %r on %d fill tiles' % (name, src['name'], len(pos)))

    ts.text = ts.text[:image_end] + ''.join(elems[t] for t in sorted(elems)) + ' ' + ts.text[head_end:]
    ts.save()


def cmd_sort(ts, args):
    sets = list(ts.wangsets())
    if not sets:
        return
    for ws in sets:
        tiles = [t for t, _ in ws['tiles']] or [max(ws['tile'], 0)]
        ws['col'] = min(t % ts.columns for t in tiles)
        ws['row'] = min(t // ts.columns for t in tiles)
    # A set whose leftmost column sits within `slack` of a set already in a column joins it, so a
    # layout drawn without its fill tiles, or blocks packed side by side, read as one sheet column.
    bands = []
    for ws in sorted(sets, key=lambda w: w['col']):
        if bands and ws['col'] <= bands[-1][1][-1]['col'] + args.slack:
            bands[-1][1].append(ws)
        else:
            bands.append((ws['col'], [ws]))
    order = [ws for _, members in bands for ws in sorted(members, key=lambda w: (w['row'], w['col'], w['name']))]

    start, end = sets[0]['match'].start(), sets[-1]['match'].end()
    if ''.join(ws['match'].group(0) for ws in sets) != ts.text[start:end]:
        fail('something other than terrain sets sits between them; sort by hand')
    ts.text = ts.text[:start] + ''.join(ws['match'].group(0) for ws in order) + ts.text[end:]
    ts.save()
    for col, members in bands:
        print('column %3d: %s' % (col, ', '.join(w['name'] for w in sorted(members, key=lambda w: (w['row'], w['col'], w['name'])))))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='cmd', required=True)

    s = sub.add_parser('list')
    s.add_argument('tsx')

    s = sub.add_parser('find')
    s.add_argument('tsx')
    s.add_argument('set', help='name of the hand-marked source set')

    for name in ('match', 'clone'):
        s = sub.add_parser(name)
        s.add_argument('tsx')
        s.add_argument('set', help='name of the hand-marked source set')
        s.add_argument('--down', type=int, default=0, help='rows to shift (negative = up)')
        s.add_argument('--right', type=int, default=0, help='columns to shift (negative = left)')
        if name == 'clone':
            s.add_argument('--name', required=True, help='name of the new set')
            s.add_argument('--terrain', help='rename the terrain inside the new set')
            s.add_argument('--color', help='#rrggbb, or "auto" to sample the art')
            s.add_argument('--darken', type=float, default=0.6)
            s.add_argument('--force', action='store_true', help='clone even if transparency differs')
            s.add_argument('--skip-filled', action='store_true',
                           help='leave out tiles with the terrain on all eight slots, for blocks '
                                'drawn without their own fill tiles')
            s.add_argument('--cols', metavar='A-B',
                           help='copy only source tiles in sheet columns A..B (inclusive), e.g. a '
                                'layout\'s strip block')
            s.add_argument('--type', choices=('edge', 'corner', 'mixed'),
                           help='type of the new set; refused when the copied tiles use slots it lacks')

    s = sub.add_parser('weights')
    s.add_argument('tsx')
    s.add_argument('set', help='set whose fill tiles carry the weights to copy')
    s.add_argument('targets', nargs='+', help='sets to give the same weights, by fill-block position')

    s = sub.add_parser('sort')
    s.add_argument('tsx')
    s.add_argument('--slack', type=int, default=4,
                   help='columns right of a sheet column\'s first set that still count as that column')

    s = sub.add_parser('recolor')
    s.add_argument('tsx')
    s.add_argument('sets', nargs='*', help='set names (default: all)')
    s.add_argument('--darken', type=float, default=0.6, help='multiplier on the sampled colour')
    s.add_argument('--exact', action='store_true', help='use the sampled colour unchanged')

    args = p.parse_args()
    ts = Tileset(args.tsx)
    if args.cmd in ('match', 'clone') and args.right:
        # A column shift past the sheet's edge would wrap onto the next row instead of failing.
        cols = [t % ts.columns for t, _ in ts.wangset(args.set)['tiles']]
        if getattr(args, 'cols', None):
            lo, hi = (int(v) for v in args.cols.split('-'))
            cols = [c for c in cols if lo <= c <= hi]
        cols = [c + args.right for c in cols]
        if min(cols) < 0 or max(cols) >= ts.columns:
            fail('shifting %d columns pushes tiles off the edge of the sheet' % args.right)
    {'list': cmd_list, 'find': cmd_find, 'match': cmd_match, 'sort': cmd_sort, 'weights': cmd_weights, 'clone': cmd_clone, 'recolor': cmd_recolor}[args.cmd](ts, args)


if __name__ == '__main__':
    main()
