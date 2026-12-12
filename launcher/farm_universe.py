"""Market-wide open-world mob evaluation; independent of curated routes.
Data: https://github.com/foreverfraddons/forever-db (GPL-3.0 data, upstream credits).
The upstream database is downloaded directly, not bundled or redistributed.
"""
import collections, gzip, json, math, time
from pathlib import Path
from urllib.request import Request, urlopen
import hub_update

URL='https://github.com/foreverfraddons/forever-db/releases/download/latest/forever.json.gz'
DAY=86400
MAX_DOWNLOAD=80*1024*1024
MAX_JSON=350*1024*1024

def pairs(rows):
    if not isinstance(rows,list): return
    if rows and not isinstance(rows[0],list):
        rows=list(zip(rows[::2],rows[1::2]))
    for row in rows:
        if isinstance(row,(list,tuple)) and len(row)>=2:
            yield str(row[0]),row[1]

def load_bytes(raw):
    import io
    with gzip.GzipFile(fileobj=io.BytesIO(raw)) as f:
        data=f.read(MAX_JSON+1)
    if len(data)>MAX_JSON: raise ValueError('Database too large')
    obj=json.loads(data)
    if any(not isinstance(obj.get(k),dict) or not obj[k] for k in ('npc','item','drop','spw')):
        raise ValueError('Unexpected ForeverDB schema')
    return obj

def database(root):
    path=root/'SmartFarm'/'forever.json.gz'
    cached=None
    try:
        if time.time()-path.stat().st_mtime<DAY:
            return load_bytes(path.read_bytes())
        cached=path.read_bytes()
    except (OSError,ValueError): pass
    try:
        with urlopen(Request(URL,headers={'User-Agent':'SmartHub/1.1.2'}),timeout=120) as response:
            raw=response.read(MAX_DOWNLOAD+1)
        if len(raw)>MAX_DOWNLOAD: raise ValueError('Database download too large')
        data=load_bytes(raw)
        hub_update.atomic(path,raw)
        return data
    except Exception:
        if cached: return load_bytes(cached)
        raise

def map_index(db):
    result=collections.defaultdict(list)
    for row in db.get('umaa',{}).values():
        if not isinstance(row,list) or len(row)<12: continue
        ui,continent=row[:2]
        # UiMap type 3 is a zone; exclude cities, instances and continent maps.
        meta=db.get('umap',{}).get(str(ui),[])
        if not isinstance(meta,list) or len(meta)<3 or meta[2]!=3: continue
        x0,y0,x1,y1=row[7],row[8],row[10],row[11]
        if not all(isinstance(v,(int,float)) for v in (x0,y0,x1,y1)) or x1<=x0 or y1<=y0: continue
        if continent not in (0,1): continue
        result[continent].append(((x1-x0)*(y1-y0),row))
    for rows in result.values(): rows.sort(key=lambda a:a[0])
    return result

def world_point(index,continent,x,y):
    for _,r in index.get(continent,()):
        x0,y0,x1,y1=r[7],r[8],r[10],r[11]
        if x0<=x<=x1 and y0<=y<=y1:
            fx0,fy0,fx1,fy1=r[3:7]
            return str(r[0]),(fx0+(y1-y)/(y1-y0)*(fx1-fx0)),(fy0+(x1-x)/(x1-x0)*(fy1-fy0))
    return None

def locations(db,key,index):
    groups=collections.defaultdict(list)
    for table in ('spz','spm'):
        for ui,flat in (db.get(table,{}).get(key) or {}).items():
            meta=db.get('umap',{}).get(str(ui),[])
            if not isinstance(meta,list) or len(meta)<3 or meta[2]!=3: continue
            for x,y in zip(flat[::2],flat[1::2]):
                if 0<x<1000 and 0<y<1000: groups[str(ui)].append((x/1000,y/1000))
    for row in db.get('spw',{}).get(key,[]):
        if not row: continue
        for x,y in zip(row[1::2],row[2::2]):
            point=world_point(index,row[0],x,y)
            if point:
                ui,u,v=point
                if 0<u<1 and 0<v<1: groups[ui].append((u,v))
    # Compare local camps rather than counting the entire zone as one pull.
    for ui,pts in groups.items():
        unique={}
        for x,y in pts: unique.setdefault((round(x*250),round(y*250)),(x,y))
        cells=collections.defaultdict(list)
        for x,y in unique.values(): cells[(int(x*12),int(y*12))].append((x,y))
        for a,b in sorted(cells):
            nearby=[p for i in range(a-1,a+2) for j in range(b-1,b+2) for p in cells.get((i,j),())]
            if len(nearby)<3: continue
            cx=sum(p[0] for p in nearby)/len(nearby);cy=sum(p[1] for p in nearby)/len(nearby)
            anchor=min(nearby,key=lambda p:(p[0]-cx)**2+(p[1]-cy)**2)
            yield ui,anchor[0],anchor[1],len(nearby)

# A reported 100% can be a single observed kill, not a guaranteed drop.
# Use a one-sided 95% Wilson lower estimate for uncertain observed rates.
# This is a conservative ranking estimate, not an assertion of the true rate.
def lower_rate(hits, trials):
    z=1.6448536269514722
    p=hits/trials
    return max(0,(p+z*z/(2*trials)-z*math.sqrt(p*(1-p)/trials+z*z/(4*trials*trials)))/(1+z*z/trials))

def reliable_rate(db,table,npc,item,ch):
    if isinstance(ch,bool) or not isinstance(ch,(int,float)) or not math.isfinite(ch) or not 0<ch<=10000:
        return None
    p=ch/10000
    sample=db.get('seen',{}).get('c'+npc,{}).get(item) if table=='drop' else None
    if isinstance(sample,list) and len(sample)>=2:
        hits,trials=sample[:2]
        if all(isinstance(x,(int,float)) and not isinstance(x,bool) and math.isfinite(x) for x in (hits,trials)) and trials>0 and 0<=hits<=trials:
            observed=hits/trials
            # A tiny third-party sample may not have replaced a reference rate.
            # Only use matching observations or audit an otherwise suspicious guarantee.
            if abs(observed-p)<=max(.0001,.51/trials) or p>=.99:
                if trials<20 and p>=.99: return None
                if hits<=0: return None
                return min(p,lower_rate(hits,trials))
    # No sample denominator for skinning in this upstream release.
    # Do not monetize near-guaranteed rates that cannot be verified.
    if p>=.99: return None
    return p

def market_eligible(meta,info,price):
    # Item class is the client ItemClass ID (index 4), quality is index 1.
    # Poor-quality junk is vendor-only, irrespective of posted prices.
    if len(meta)<5 or meta[1] not in (1,2,3,4,5,6,7,8): return False
    if isinstance(info,list) and info and info[0] in (1,4,5): return False
    # Repeatable consumables, reagents, gems and trade goods have priority.
    # Do not project auction revenue for equipment, recipes or miscellaneous
    # collectibles without actual sales evidence (the current feed has none).
    if meta[4] not in (0,3,5,7): return False
    # No single-listing or single-stack price is sufficient evidence.
    if price.get('nearby_listings',0)<3 or price.get('nearby_units',0)<10: return False
    return price.get('unit_copper',0)>0

def catalog(db,prices,level,skills):
    loot=collections.defaultdict(dict); eligible=set()
    for table,required in (('drop',[]),('skin',['Skinning'])):
        if not set(required).issubset(skills): continue
        for item,rows in db.get(table,{}).items():
            meta=db['item'].get(item)
            if not isinstance(meta,list) or not meta or not meta[0]: continue
            vendor=db.get('iprice',{}).get(item,[0,0])
            vendor=vendor[1] if isinstance(vendor,list) and len(vendor)>1 else 0
            info=db.get('iinfo',{}).get(item,[])
            tradable=market_eligible(meta,info,prices.get(item,{}))
            # Repeated records for the same NPC in one loot channel are not extra drops.
            channels={}
            for npc,ch in pairs(rows):
                if isinstance(ch,(int,float)) and not isinstance(ch,bool) and math.isfinite(ch) and 0<ch<=10000:
                    channels[npc]=min(ch,channels.get(npc,ch))
            for npc,ch in channels.items():
                p=reliable_rate(db,table,npc,item,ch)
                if p is None or p<=0: continue
                # Ordinary loot and skinning are separate opportunities. With
                # unknown correlation use the larger probability as a conservative
                # bound, while preserving the sum of expected item quantities.
                entry=loot[npc].get(item)
                if entry:
                    total=entry['chance']*entry['mean_quantity']+p
                    entry['chance']=max(entry['chance'],p)
                    entry['mean_quantity']=total/entry['chance']
                else:
                    loot[npc][item]=dict(item_id=int(item),name=meta[0],chance=p,mean_quantity=1,vendor_copper=max(0,vendor or 0),tradable=tradable,source='ForeverDB conservative drop estimate',requires=[])
                if tradable and prices.get(item,{}).get('unit_copper',0)*.95>max(0,vendor or 0): eligible.add(npc)
    index=map_index(db)
    for npc in sorted(eligible):
        meta=db['npc'].get(npc);key='c'+npc
        if not isinstance(meta,list) or len(meta)<5: continue
        name,_,lo,hi,rank=meta[:5]
        if not isinstance(lo,int) or not isinstance(hi,int) or not 1<=lo<=hi<=level or rank!=0: continue
        if db.get('nfac',{}).get(npc) in ('A','AH') or db.get('nevent',{}).get(npc) or db.get('nsvc',{}).get(npc): continue
        if db.get('ind',{}).get(key): continue
        resp=db.get('resp',{}).get(key,300)
        if not isinstance(resp,(int,float)) or not 10<=resp<=3600: resp=300
        gold=db.get('gold',{}).get(npc,[0]);coin=gold[0] if isinstance(gold,list) and gold else 0
        # Select densest local camp per zone. All mobs and all qualifying zones compete.
        best={}
        for ui,x,y,count in locations(db,key,index):
            if ui not in best or count>best[ui][2]: best[ui]=(x,y,count)
        for ui,(x,y,count) in best.items():
            # Base 80 kills/hour including movement, adjusted for level and sparse spawns.
            seconds=45+max(0,hi-level+5)*3
            yield dict(npc_id=int(npc),mob=name,zone=db['umap'][ui][0],map_id=int(ui),x=x,y=y,min_level=lo,max_level=hi,spawns=count,respawn_seconds=resp,seconds_per_action=seconds,coin_copper=max(0,coin or 0),open_world=True,source='ForeverDB',partial=True,throughput_assumed=True,loot=list(loot[npc].values()))
