from pathlib import Path
import math
import random
import struct
import wave

root = Path(__file__).resolve().parents[3]
out = root / 'assets/sprites/environment'
tiles = ['<svg xmlns="http://www.w3.org/2000/svg" width="256" height="32" shape-rendering="crispEdges">']
for row, palette in enumerate([
    ('#535d59','#646f64','#3f4946','#9a9c7c','#343f3f'),
    ('#485f61','#617c79','#354e55','#91afa5','#2c444d'),
]):
    base, light, shade, accent, wall = palette
    for col in range(16):
        tile = [f'<g transform="translate({col*16},{row*16})">']
        if col < 4:
            tile += [f'<path fill="{base}" d="M0 0h16v16H0z"/>',
                     f'<path fill="{shade}" d="M0 {4+col}h5v1H0zM{6+col} 0h1v4h3v1H{6+col}zM8 12h8v1H8zM3 9h2v2H3z"/>',
                     f'<path fill="{light}" d="M1 {3+col}h4v1H1zM{9-col} 8h4v1H{9-col}zM6 14h2v1H6z"/>']
            if row:
                tile += [f'<path fill="#587f80" d="M{col+1} 6h6v1h3v2H{col+2}z"/>', '<path fill="#729d99" d="M3 6h3v1H3z"/>']
        elif col < 10:
            tile += [f'<path fill="{wall}" d="M0 0h16v16H0z"/>',
                     f'<path fill="{shade}" d="M0 3h8v1h4v1h4v1H7V5H0zM2 11h5v1h9v1H5v-1H2z"/>',
                     f'<path fill="{base}" d="M1 1h8v1H1zM11 8h5v1h-5zM1 14h4v1H1z"/>']
            edge = ['M0 10h16v3H0zM0 13h16v2H0z','M0 0h3v16H0zM3 0h2v16H3z',
                    'M0 0h16v2H0zM0 2h16v2H0z','M11 0h3v16h-3zM14 0h2v16h-2z']
            if col < 8:
                tile += [f'<path fill="{light}" d="{edge[col-4]}"/>']
                if col == 4:
                    tile += [f'<path fill="{shade}" d="M0 14h16v2H0zM4 10h1v3H4zM12 10h1v3h-1z"/>']
            if col == 9:
                tile += [f'<path fill="{light}" d="M3 0h2v4h3v3h2v5h4v2h-6V9H6V6H3z"/>', f'<path fill="{wall}" d="M5 0h1v3h3v3h2v4h1v2h-2V8H7V5H5z"/>']
        elif col in (10,11):
            color = '#c3b994' if col == 10 else '#8eafaa'
            tile += [f'<path fill="{color}" d="M3 7h6V4h2v2h2v4h-2v2H9V9H3z"/>',f'<path fill="{shade}" d="M4 9h4v1H4z"/>']
        elif col == 12:
            tile += ['<path fill="#273637" d="M3 0h10v16H3z"/>','<path fill="#7c8070" d="M3 0h2v16H3zM11 0h2v16h-2zM5 2h6v2H5zM5 12h6v2H5z"/>','<path fill="#be9968" d="M5 0h6v1H5zM5 8h6v1H5z"/>']
        elif col == 13:
            tile += ['<path fill="#30555b" d="M2 5h3V3h6v2h3v5h-2v2H4v-1H2z"/>','<path fill="#557f7c" d="M4 5h6v1H4zM7 9h5v1H7z"/>']
        elif col == 14:
            tile += [f'<path fill="{shade}" d="M2 8h5v4H2zM9 4h4v3H9zM10 11h4v2h-4z"/>',f'<path fill="{light}" d="M2 8h5v1H2zM9 4h3v1H9zM10 11h3v1h-3z"/>']
        else:
            tile += [f'<path fill="{accent}" d="M2 5h3v2H2zM7 8h3v2H7zM12 11h2v2h-2z"/>']
        tiles.append(''.join(tile)+'</g>')
tiles.append('</svg>')
(out/'cave_surfaces.svg').write_text('\n'.join(tiles)+'\n',encoding='utf-8')

doors=['<svg xmlns="http://www.w3.org/2000/svg" width="128" height="48" shape-rendering="crispEdges">']
# Quarry and tidal rock mouths: stepped, faceted silhouettes around a real dark passage.
for x, wet in [(0,False),(32,True)]:
    rock='#5b6c69' if wet else '#777b68'
    lit='#879a8d' if wet else '#9b9d7a'
    doors.append(f'<g transform="translate({x},0)"><path fill="#202e30" d="M2 35h28v8H2z"/><path fill="{rock}" d="M0 15h3V9h4V5h6V2h9v4h5v7h3v9h2v17h-8V25h-3v-6H11v5H8v15H0z"/><path fill="{lit}" d="M4 13h4V8h6V5h7v3h5v5h-4v-3H11v5H7v8H4z"/><path fill="#3c4b49" d="M1 25h4v12H1zM26 17h3v18h-3zM14 6h2v7h-2z"/><path fill="#172426" d="M10 24h12v16H10zM12 20h8v4h-8z"/><path fill="#6f7f75" d="M8 39h17v2H8zM11 35h11v2H11z"/><path fill="#bfad7c" d="M3 27h4v2H3zM4 25h2v6H4z"/>')
    if wet:
        doors.append('<path fill="#4a8282" d="M25 9h2v11h-2zM22 39h8v2h-8zM3 40h9v2H3z"/><path fill="#79a6a0" d="M26 11h1v5h-1zM23 40h5v1h-5z"/>')
    doors.append('</g>')
# Hatch and inside steps: floor level objects; separate from the roof and furniture artwork.
doors.append('<g transform="translate(64,0)"><path fill="#253c3d" d="M1 19h30v25H1z"/><path fill="#80958c" d="M1 19h30v3H1zM1 22h3v22H1zM28 22h3v22h-3zM1 42h30v2H1z"/><path fill="#172426" d="M5 23h22v18H5z"/><path fill="#5f7771" d="M6 25h20v2H6zM7 29h18v2H7zM8 33h16v2H8zM9 37h14v2H9z"/><path fill="#c1b583" d="M4 21h3v2H4zM25 21h3v2h-3zM4 39h3v2H4zM25 39h3v2h-3z"/><path fill="#5a7774" d="M21 4h9v13h-9z"/><path fill="#a1aaa0" d="M22 5h7v2h-7zM22 9h7v2h-7zM22 13h7v2h-7z"/></g>')
doors.append('<g transform="translate(96,0)"><path fill="#1c2d30" d="M3 9h26v33H3z"/><path fill="#70847d" d="M3 9h26v3H3zM3 12h3v30H3zM26 12h3v30h-3z"/><path fill="#a7b6a3" d="M7 30h18v3H7zM9 24h14v3H9zM11 18h10v3H11zM13 12h6v3h-6z"/><path fill="#556a66" d="M5 40h22v3H5zM8 33h16v2H8zM10 27h12v2H10zM12 21h8v2h-8z"/><path fill="#d2c290" d="M3 10h3v3H3zM26 10h3v3h-3z"/></g></svg>')
(out/'cave_entrances.svg').write_text('\n'.join(doors)+'\n',encoding='utf-8')

audio=root/'assets/audio'
rate=22050
for name, tide in [('cave_resonance',False),('cave_tidal',True)]:
    samples=[]
    rng=random.Random(20261108+int(tide))
    noise=0.0
    duration=8
    for i in range(rate*duration):
        t=i/rate
        noise=noise*0.996+rng.uniform(-1,1)*0.004
        breath=0.52+0.17*math.sin(2*math.pi*t/8)+0.09*math.sin(2*math.pi*t/4)
        low=math.sin(2*math.pi*48*t)*0.28+math.sin(2*math.pi*71*t)*0.12
        value=breath*low+noise*(0.8 if tide else 0.3)
        for start in ([0.8,3.1,6.4] if tide else [2.1,5.3]):
            age=t-start
            if 0 <= age < 0.8:
                value+=math.sin(2*math.pi*(398 if tide else 173)*age)*math.exp(-age*13)*0.07
        fade=min(1,t/0.15,(duration-t)/0.15)
        samples.append(struct.pack('<h',int(max(-1,min(1,value))*fade*10000)))
    with wave.open(str(audio/(name+'.wav')),'wb') as stream:
        stream.setnchannels(1)
        stream.setsampwidth(2)
        stream.setframerate(rate)
        stream.writeframes(b''.join(samples))
