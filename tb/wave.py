"""Render sampled signals directly from the controller testbench."""
from pathlib import Path

rows = [list(map(int, line.split())) for line in Path("build/events.csv").read_text().splitlines()]
start = next(i for i,r in enumerate(rows) if r[4]) - 4
rows = rows[start:start+20]
assert len(rows)==20 and rows[4][6] and rows[12][5] and rows[16][3]
art = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1140 455" font-family="DejaVu Sans,sans-serif" fill="#e4eff9">',
       '<rect width="1140" height="455" rx="14" fill="#102236"/>']
def label(x,y,s,size=15):
    art.append(f'<text x="{x}" y="{y}" font-size="{size}">{s}</text>')

label(30,38,"Memory patrol   /   Correction and persistent double-bit fault",22)
label(30,80,"Cycle offset")
for i,row in enumerate(rows):
    x = 178+i*46
    assert row[0] == rows[0][0]+i
    if i in (4,12,16):
        color = "#56dbc1" if i==4 else "#ffa45b"
        art.append(f'<rect x="{x}" y="90" width="46" height="272" fill="{color}" opacity=".13"/>')
    art.append(f'<path d="M{x} 90v272" stroke="#32475d"/>')
    label(x+12,80,i)
for k,(field,name) in enumerate([(1,"rsp_valid"),(6,"scrub_done"),(4,"event_ce"),(5,"event_ue"),(3,"rsp_ue"),(8,"ce_count"),(9,"ue_count")]):
    y=100+38*k
    label(30,y+17,name)
    prev=0
    for i,row in enumerate(rows):
        x=178+i*46
        v=row[field]
        if field>=8:
            label(x+16,y+17,v)
        else:
            color="#ffb477" if field in (3,5) else "#50d7c0"
            art.append(f'<path d="M{x} {y+21-20*prev} V{y+21-20*v}h46" stroke="{color}" fill="none" stroke-width="2.5"/>')
            prev=v
label(30,399,"+4   Repair word 0                 +12   Flag word 1, preserve its bits                 +16   Host reads word 1 again",16)
label(30,430,f"Offset 0 = cycle {rows[0][0]}    /    CE = corrected error    /    UE = uncorrectable error")
Path("build/scrub.svg").write_text("\n".join(art+["</svg>"])+"\n")
