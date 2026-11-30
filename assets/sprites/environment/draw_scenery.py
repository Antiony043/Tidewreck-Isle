"""Original integer-grid environmental atlases; no third-party assets or libraries."""
from pathlib import Path
import random

OUT = Path(__file__).parent
# grass, sand, path, rock, shallow, deep; all align with the survivor field-kit palette.
PALETTES = [
    ['#61714c', '#c8b781', '#a19470', '#637166', '#447f83', '#244c5c'],
    ['#46634c', '#b2a47a', '#8b805e', '#54675b', '#447774', '#254c55'],
    ['#6d7653', '#bdaf85', '#a0987b', '#747a6b', '#4b7a7d', '#2a505d'],
    ['#57745b', '#a2a37d', '#808164', '#627369', '#467372', '#2a5359'],
    ['#74764f', '#bdad7e', '#a48a65', '#8b775f', '#527c7a', '#304f5b'],
    ['#627764', '#b6b391', '#8d927e', '#758379', '#4b7b80', '#2c4f5e'],
    ['#70775c', '#b8b18e', '#a5a089', '#818a80', '#527c7e', '#304f59'],
    ['#506e61', '#9fa58d', '#858b77', '#60776e', '#3f6c77', '#264b58'],
]

def rgb(hex_color):
    return tuple(int(hex_color[i:i+2], 16) for i in [1, 3, 5])

def shade(color, delta):
    return '#' + ''.join(f'{max(0, min(255, v+delta)):02x}' for v in rgb(color))

def rect(x, y, w, h, c, opacity=1):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{c}" opacity="{opacity}"/>'

def path(d, c, opacity=1):
    return f'<path d="{d}" fill="{c}" opacity="{opacity}"/>'

def svg(width, height, groups):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" shape-rendering="crispEdges">\n' + '\n'.join(groups) + '\n</svg>\n'

# Four irregular, low-contrast variations of each surface for each of eight biomes.
groups = []
for biome, palette in enumerate(PALETTES):
    for kind, color in enumerate([palette[5], palette[4], palette[1], palette[0], palette[2], palette[3]]):
        for variant in range(4):
            rng = random.Random(biome * 83 + kind * 13 + variant)
            tile_color = shade(color, -16 if variant == 3 else -7) if kind == 2 and variant >= 2 else color
            pixels = rect(0, 0, 16, 16, tile_color)
            for k in range(7 if kind in [2, 3, 4, 5] else 3):
                x, y = rng.randrange(1, 15), rng.randrange(1, 15)
                pixels += rect(x, y, rng.choice([1, 2, 3]), 1, shade(color, rng.choice([-9, -5, 5, 9])))
            if kind == 3 and variant in [1, 3]:
                pixels += path('M3 11h2V9h1v3h2v1H3Z', shade(color, -11))
            elif kind <= 1:
                pixels += path('M2 5h5V4h5v1h2v1H8v1H3Z', shade(color, 9), .65)
            elif kind == 5:
                pixels += path('M1 3h8V2h4v3h2v2H8V6H2Z', shade(color, 14))
                pixels += path('M2 11h11v2h-2v2H4v-1H2Z', shade(color, -11))
            groups.append(f'<g transform="translate({(kind*4+variant)*16},{biome*16})">{pixels}</g>')
for biome, palette in enumerate(PALETTES):
    for mask in range(16):
        pixels = rect(0,0,16,16,palette[2])
        pixels += rect(4,5,3,1,shade(palette[2],-8)) + rect(11,12,2,1,shade(palette[2],7))
        for bit, fringe in [
            (1, 'M0 0h16v2h-3v1h-4V2H4v2H0Z'),
            (2, 'M16 0v16h-2v-3h-1v-4h1V4h-2V0Z'),
            (4, 'M0 16h16v-2h-3v-1H9v1H4v-2H0Z'),
            (8, 'M0 0v16h2v-3h1V9H2V4h2V0Z'),
        ]:
            if not mask & bit:
                pixels += path(fringe,palette[0])
        groups.append(f'<g transform="translate({(24+mask)*16},{biome*16})">{pixels}</g>')
(OUT / 'ground_surfaces.svg').write_text(svg(640, 128, groups), encoding='utf-8')

DARK, SHADE, GREEN, LIME, DRY = '#253d38', '#344e3e', '#567650', '#879263', '#b2a273'
WOOD, WOOD_LIGHT, ROCK, ROCK_LIGHT, MUD = '#71664c', '#a59a72', '#788276', '#9da28b', '#4c5b45'

def tuft(x, y, dry=False):
    c = DRY if dry else GREEN
    return path(f'M{x-8} {y+2}h17v3h-17Z', SHADE, .55) + path(f'M{x-6} {y+1}v-5h2v3h2v-9h2v6h2v-3h2v7h2v-4h2v7Z', c) + rect(x-1, y-6, 1, 7, LIME)

def fern(x, y):
    s = path(f'M{x-10} {y+1}h20v3h-20Z', DARK, .28)
    s += path(f'M{x-1} {y+3}h2v-22h-2Z', '#8d9c68')
    for direction in [-1, 1]:
        for length, rise, base in [(9, 12, y-9), (13, 9, y-3), (12, 4, y+1)]:
            for step in range(length):
                xx = x + direction * step
                yy = round(base - step * rise / length)
                s += rect(xx, yy, 2, 2, GREEN)
                if step % 3 == 1:
                    s += rect(xx + direction, yy-2, 2, 2, '#849360')
                    s += rect(xx - direction, yy+2, 2, 2, '#6b8455')
    return s

def stones(x, y):
    return path(f'M{x-11} {y}l5-5h9l5 4v5h-18Z', SHADE, .45) + path(f'M{x-10} {y-1}l5-5h8l5 4-4 4h-13Z', ROCK) + path(f'M{x-5} {y-6}h7l4 3h-9Z', ROCK_LIGHT)

art = []
# 0 wrack: flattened dark seaweed, empty shells and damp drift splinters.
art.append(path('M5 42h23v4h19v5H25v3H11Z', '#607063', .5) + path('M9 40h13v2h-7v3h11v2H8v-2h4v-2H6Z M29 48h20v2H36v3h-5Z', '#596d50') + path('M17 27h26v3H19Z M23 31h18v2H24Z', WOOD) + rect(10, 51, 3, 2, DRY) + rect(45, 38, 4, 2, '#ccc29b'))
# 1 salt grass; 2 ferns; 3 low bramble/scrub, no berries or collectible flowers.
art.append(tuft(15, 25, True) + tuft(39, 43, True) + tuft(51, 21, True) + tuft(18, 55, True))
art.append(fern(19, 33) + fern(46, 49) + tuft(49, 19) + tuft(12, 56))
bush = path('M5 38h50v11H5Z', DARK, .25)
for bx, by in [(17, 30), (30, 28), (43, 34), (24, 40), (46, 43)]:
    bush += path(f'M{bx-8} {by-2}h4v-3h9v3h4v7h-4v3h-9v-3h-4Z', '#38583f')
    bush += path(f'M{bx-6} {by-2}h5v-2h6v3h5v4h-6v3h-7v-3h-3Z', '#5f7c51')
    bush += rect(bx-3, by-3, 5, 1, '#8a9564') + rect(bx+2, by, 5, 1, '#748b59')
art.append(bush + tuft(10, 54))
# 4 ground gravel; 5 flat fallen wood, bark and small shoots.
art.append(stones(15, 39) + stones(43, 24) + rect(41, 47, 5, 2, ROCK) + rect(9, 13, 3, 2, ROCK_LIGHT))
art.append(path('M5 32l8-4 8 3 27-3 8 3 6 1v8l-9 4-24-2-18 2-7-5Z', DARK, .3) + path('M5 28l8-3 8 3 27-4 5 4 7-1 1 5-5 6-18 2-19-3-11 3-4-5Z', WOOD) + path('M13 27l8 3 28-4 6 4-7 1-23 1-13-2Z M21 34l19 1 9-3v2l-10 3-17-1Z', WOOD_LIGHT) + path('M20 29l-6-12h3l8 14Z M42 27l4-11h3l-3 13Z', WOOD) + path('M7 30h4v7H7Z', '#c0b48b') + rect(8, 32, 2, 3, WOOD) + tuft(51, 49))
# 6 mud/boot wear, no obstacle. 7 wreck ribs, flat broken boat timbers.
art.append(path('M6 27h11v-5h19v5h16v6h7v14H47v8H26v-4H8v-8H4Z', MUD, .48) + path('M17 28h6v8h-6Z M28 38h6v8h-6Z M39 23h6v8h-6Z', '#8a8c68', .7) + rect(18, 39, 4, 2, '#394d3d'))
art.append(path('M7 19h7v32H7Z M23 15h6v39h-6Z M42 23h6v32h-6Z M3 30h53v5H3Z M9 44h49v4H9Z', WOOD) + path('M8 19h2v30H8Z M24 15h2v37h-2Z M43 23h2v30h-2Z M4 30h49v1H4Z', WOOD_LIGHT) + rect(8, 34, 3, 3, '#4d5547') + rect(25, 34, 3, 3, '#4d5547'))
# 8 old frayed line and torn sail cloth, deliberately muted and flat.
art.append(path('M12 30h26v3H15v12h16v-7H21v-2h14v12H11Z', DRY) + path('M38 35h14v9h6v7H42v-8h-5Z', '#aaa88b') + rect(13, 53, 26, 3, WOOD) + rect(18, 51, 17, 2, WOOD_LIGHT))
# 9 reeds; 10 shallow muddy puddles.
art.append(path('M4 46h19v5H4Z M31 55h28v4H31Z', DARK, .4) + ''.join(path(f'M{x} {y}h2v-{h}h-2Z', '#8d936a') + rect(x-1, y-h-5, 4, 7, WOOD) for x,y,h in [(8,44,20),(15,46,29),(21,45,15),(37,54,18),(47,56,25),(54,54,14)]) + tuft(31, 42))
art.append(path('M4 28h13v-7h24v5h16v18H42v8H16v-6H4Z', MUD, .4) + path('M10 30h10v-6h18v7h13v9H37v7H20v-5H10Z', '#607b6f', .8) + rect(17, 32, 18, 1, '#8d9f86') + rect(31, 39, 13, 1, '#829585'))
# 11 cracked paving; 12 flat corroded metal; 13 shale sheets.
art.append(path('M5 13h20v17H5Z M29 18h23v19H29Z M14 36h23v18H14Z', '#858c7b') + path('M7 15h16v2H7Z M31 20h19v2H31Z M16 38h19v2H16Z', '#a4aa94') + path('M14 13v9h5v8h-2v-6h-5V13Z M40 18v10h6v9h-2v-7h-6V18Z', '#515e50') + tuft(49, 53))
art.append(path('M8 19h24v11h-5v14H9Z M38 36h18v17H35v-8h3Z', '#7d6b50') + path('M10 20h18v2H12v18h-2Z M41 38h12v2H41Z', '#a28c63') + rect(17, 28, 6, 7, '#4a594c') + rect(43, 44, 5, 5, '#4a594c'))
art.append(path('M3 23l24-9 15 7-4 10-23 6Z M25 43l22-12 15 8-9 11-20 5Z', '#786e5b') + path('M4 23l22-7 10 4-24 10Z M27 43l20-10 10 4-22 12Z', '#a19b7b') + path('M13 33l23-7v3l-20 7Z', '#565a49'))
# 14/15 broken foam bands. Drawn along actual coast adjacency, not every ocean cell.
art.append(path('M2 29h9v-2h17v3h13v-3h18v2h4v2H48v2H31v-2H16v1H3Z', '#bdd0ba', .7) + path('M7 37h14v1H7Z M40 36h17v1H40Z', '#8eb7a5', .6))
art.append(path('M29 2v9h-2v17h3v13h-3v18h2v4h2V48h2V31h-2V16h1V3Z', '#bdd0ba', .7) + path('M37 7v14h1V7Z M36 40v17h1V40Z', '#8eb7a5', .6))
(OUT / 'ground_details.svg').write_text(svg(1024, 64, [f'<g id="detail_{i}" transform="translate({i*64},0)">{s}</g>' for i,s in enumerate(art)]), encoding='utf-8')
print('8 biomes x 6 surfaces x 4 variants; 16 ground-detail compositions')


# Existing real palm entities: large crown and ground shadow, plus depleted stump.
shadow = path('M9 65h9v-3h29v3h10v7h-9v4H20v-3H9Z', '#203d36', .34)
trunk = path('M27 72l4-17-1-17 6-17 5 3-4 16 1 16-4 17Z', '#504b37')
trunk += path('M30 69l4-16-1-16 5-13 2 1-5 16 2 13-4 15Z', '#a38b5c')
trunk += path('M29 72l-7 3 3-6 5-2 6 3 6 4-8-1Z', '#786a49')
for yy, xx in [(37,33), (44,33), (51,34), (58,32), (65,30)]:
    trunk += rect(xx, yy, 5, 2, '#66583e') + rect(xx+1, yy-1, 4, 1, '#b5a276')
fronds = [
    ('M35 24Q20 4 3 12l9 3-3 3 12-1-2 6 13 3Z', '#3c6243'),
    ('M35 23Q29 6 38 1l1 10 4-5-3 13-2 6Z', '#789454'),
    ('M35 23Q48 4 63 11l-7 4 7 3-14 1 4 4-13 5Z', '#50794a'),
    ('M34 24Q12 16 1 37l11-8-2 9 13-11-3 9 13-8Z', '#69894e'),
    ('M36 23Q60 20 64 45l-8-12 1 11-10-14 1 10-9-11Z', '#6e8d51'),
    ('M35 24Q41 44 26 53l5-13-9 6 8-16-8 6 10-12Z', '#8a9c5e'),
]
crown = ''.join(path(d,c) for d,c in fronds)
crown += path('M33 24L9 13l18 8Z M36 23l20-10-15 10Z M33 26L7 33l19-7Z M37 25l22 15-17-16Z M34 27l-6 19 8-15Z', '#a2ae72')
crown += path('M29 22h8v7h-8Z M34 27h6v4h-6Z', '#3f5134') + rect(31,24,4,4,'#86754b') + rect(36,25,3,3,'#b09a60')
stump = shadow + path('M25 70l3-12h9l3 14-6 3h-8Z', '#6d6045') + path('M28 58h9l2 4-6 4-7-3Z', '#b3a077') + rect(30,60,5,2,'#6d6045')
(OUT / 'palm_canopy.svg').write_text(svg(128,80,[f'<g>{shadow+trunk}</g>', f'<g transform="translate(64,0)">{stump}</g>']),encoding='utf-8')
(OUT / 'palm_crown.svg').write_text(svg(64,80,[crown]),encoding='utf-8')

# Actual coast POIs: open broken hulls, rather than a generic camp/tent glyph.
hull = path('M8 28l10-8 64-9 34 21-5 36-32 20-50-9L7 58Z', '#354940', .35)
hull += path('M10 25l15-9 55-7 35 23-6 31-29 20-47-8-23-22Z', '#4e5140')
hull += path('M17 29l13-7 48-7 29 21-5 23-25 17-39-6-21-20Z', '#796e50')
hull += path('M24 32l11-5 40-6 23 17-4 16-20 14-32-5-18-16Z', '#343f34')
for xx, yy in [(27,29),(47,25),(68,22),(88,30)]:
    hull += path(f'M{xx} {yy}h5l3 29-5 9h-4l3-11Z', '#b19b6c')
    hull += rect(xx+1, yy+2, 2, 23, '#d0b986')
hull += path('M12 24l17-8 52-8 34 23-2 7-33-23-49 8-19 7Z', '#a89568')
hull += path('M34 73l45 8 29-20-1 7-28 20-46-8Z', '#8a7653')
hull += path('M18 44l11 4-7 11-8-9Z M94 52l14-2-1 8-10 3Z', '#6c6650')
hull += rect(73,38,8,5,'#8a7651') + rect(75,39,4,2,'#b7a073')
raft = path('M5 29l17-7 24 3 14 13-4 26-21 12-23-8-9-19Z', '#354b40', .3)
raft += path('M5 25l18-8 21 5 16 13-6 24-19 13-24-9-7-18Z', '#756c4e')
raft += path('M11 28l14-6 16 5 11 11-5 18-15 8-16-7-6-15Z', '#3c493a')
raft += path('M5 25l18-8 22 5 15 13-2 6-18-14-16-3-18 7Z', '#b9a16f')
raft += path('M12 59l20 7 20-11-2 7-17 11-22-8Z', '#aa9368')
for xx, yy in [(17,28),(31,30),(44,36)]:
    raft += path(f'M{xx} {yy}h4v24h-4Z', '#af9c72') + rect(xx+1,yy,1,24,'#d0bb88')
raft += path('M55 43l13-9 3 3-13 11Z M36 74l20 3-1 3-23-2Z', '#9c8c62')
raft += path('M8 26h15v4H9Z M6 42h8v4H6Z', '#a0a28a')
(OUT / 'coast_wrecks.svg').write_text(svg(256,96,[f'<g>{hull}</g>',f'<g transform="translate(128,0)">{raft}</g>']),encoding='utf-8')
marker = path('M14 42h13v4H7v-3h7Z', '#31483d', .4) + rect(15,7,4,37,'#6c6046') + rect(15,7,1,35,'#b5a174')
marker += path('M2 10l8-5h20v10H10Z', '#9c8b62') + path('M3 22h20l8 5-8 5H3Z', '#8d825f')
marker += path('M7 10l5-3v6Z M24 24l4 3-4 3Z', '#3b5140') + rect(14,8,9,1,'#c1ad7b') + rect(8,25,13,1,'#b6a37a')
(OUT / 'coast_marker.svg').write_text(svg(32,48,[marker]),encoding='utf-8')
# Existing indoor forage stays collectible, with an appropriate stored-plant appearance.
stored = path('M5 16l4-4h15l4 6v9l-7 3H8l-5-5Z','#a09262') + path('M7 16h17v2H7Z M5 22h22v2H5Z M9 27h15v1H9Z','#cebc86') + rect(10,14,3,15,'#e0d4a4') + rect(21,14,3,14,'#ddd0a0') + rect(6,19,3,1,'#6d694d')
herbs = rect(36,10,23,20,'#786b4e') + rect(34,8,27,4,'#a59165') + path('M40 14h7v9h-2v4h-3v-4h-3Z M51 14h6v10h-2v4h-3v-5h-2Z','#8b8b61') + rect(40,14,7,3,'#d4c895') + rect(50,14,8,3,'#d4c895') + rect(39,28,16,1,'#af9d72')
(OUT / 'stored_forage.svg').write_text(svg(64,32,[stored,herbs]),encoding='utf-8')
