# Regenerates lib/shared/widgets/globe/world_outline.dart.
# Input: ne110.geojson = Natural Earth ne_110m_admin_0_countries.geojson (public domain),
# https://github.com/nvkelso/natural-earth-vector (geojson folder). Run beside that file.
import json, math
d=json.load(open('ne110.geojson'))
ARAB={'SAU','YEM','OMN','ARE','QAT','BHR','KWT','IRQ','SYR','JOR','LBN','PSX','PSE','EGY','LBY','TUN','DZA','MAR','SDN','MRT','SOM','SOL','DJI','COM','SAH','ESH'}
ENG={'USA','CAN','GBR','IRL','AUS','NZL'}
def dp(pts,eps):
    if len(pts)<3: return pts
    keep=[False]*len(pts); keep[0]=keep[-1]=True
    st=[(0,len(pts)-1)]
    while st:
        a,b=st.pop()
        ax,ay=pts[a]; bx,by=pts[b]; dx,dy=bx-ax,by-ay; L=math.hypot(dx,dy) or 1e-9
        m=0;mi=-1
        for i in range(a+1,b):
            px,py=pts[i]; dist=abs((px-ax)*dy-(py-ay)*dx)/L if L>1e-6 else math.hypot(px-ax,py-ay)
            if dist>m: m=dist;mi=i
        if m>eps and mi>0:
            keep[mi]=True; st.append((a,mi)); st.append((mi,b))
    return [p for p,k in zip(pts,keep) if k]
def area(r):
    return abs(sum(r[i][0]*r[(i+1)%len(r)][1]-r[(i+1)%len(r)][0]*r[i][1] for i in range(len(r))))/2
out=[];npts=0;nr=0;seen=set()
for f in d['features']:
    p=f['properties']; code=p['ADM0_A3']; seen.add(code)
    g=1 if code in ARAB else 2 if code in ENG else 0
    geom=f['geometry']
    polys=[geom['coordinates']] if geom['type']=='Polygon' else geom['coordinates']
    for poly in polys:
        ring=poly[0]
        if ring[0]==ring[-1]: ring=ring[:-1]
        a=area(ring)
        if g==0 and a<1.2: continue
        if g!=0 and a<0.05: continue
        eps=0.30 if g==0 else 0.12
        r=dp(ring+[ring[0]],eps)[:-1]
        if len(r)<3: continue
        # desert / ice / green tone by centroid
        cy=sum(q[1] for q in r)/len(r); cx=sum(q[0] for q in r)/len(r)
        tone=0
        if code in ('ATA','GRL') : tone=3
        elif abs(cy)>62: tone=2
        elif code in ARAB or code in ('IRN','AFG','PAK','NER','TCD','MLI','NAM','BWA','AUS','TKM','UZB','KAZ','MNG','ISR','ERI'): tone=1
        out+= [g, tone, len(r)]
        for x,y in r: out+=[round(x*100),round(y*100)]
        npts+=len(r); nr+=1
print(nr,'rings',npts,'pts', 'arab found', sorted(ARAB&seen),'eng',sorted(ENG&seen))
lines=[]
for i in range(0,len(out),24): lines.append('  '+','.join(map(str,out[i:i+24]))+',')
open('world_outline.dart','w').write('''// GENERATED — world country outlines for the language globe.
// Source: Natural Earth 1:110m admin-0 countries (public domain), simplified.
// Flat records: group (0 land, 1 Arabic-speaking, 2 English-speaking),
// tone (0 green, 1 arid, 2 tundra, 3 ice), point count, then lon,lat pairs in
// hundredths of a degree.
// ignore_for_file: lines_longer_than_80_chars
const List<int> kWorldOutline = <int>[
'''+'\n'.join(lines)+'\n];\n')
