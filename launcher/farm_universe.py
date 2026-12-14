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

# Live open-data source includes Everloot, EG Link and Drop Tables submissions.
# Forever Drop Tables contributors, https://github.com/valcheffnet/DropTables
# Data CC BY-SA 4.0; cached original JSON retains all import notices and credits.
DROP_URL='https://raw.githubusercontent.com/valcheffnet/DropTables/main/data/shared.json'

def shared_counts(root):
    path=root/'SmartFarm'/'drop-tables-shared.json'
    def decode(raw):
        obj=json.loads(raw)
        if not isinstance(obj.get('mobs'),dict) or not obj['mobs']:
            raise ValueError('Invalid Drop Tables corpus')
        return obj
    try:
        if time.time()-path.stat().st_mtime<DAY:
            return decode(path.read_bytes())
    except (OSError,ValueError): pass
    try:
        with urlopen(Request(DROP_URL,headers={'User-Agent':'SmartHub/1.2.2'}),timeout=90) as response:
            raw=response.read(MAX_DOWNLOAD+1)
        if len(raw)>MAX_DOWNLOAD: raise ValueError('Drop Tables corpus too large')
        obj=decode(raw)
        hub_update.atomic(path,raw)
        return obj
    except Exception:
        try: return decode(path.read_bytes())
        except (OSError,ValueError): return {}

def observed_channels(shared):
    """Yield item, NPC, channel, chance, stack size, source.
    Solo only; never combine overlapping corpora or treat opened corpses as kills.
    Counts are weighted by upstream, not independent raw trials.
    """
    def n(x):
        return isinstance(x,(int,float)) and not isinstance(x,bool) and math.isfinite(x) and x>=0
    for npc,mob in shared.get('mobs',{}).items():
        if not isinstance(mob,dict) or not str(npc).isdigit(): continue
        for channel,b in (('drop',mob.get('buckets',{}).get('1',{})),('skin',mob.get('skins',{}))):
            if not isinstance(b,dict): continue
            kills=b.get('kills',0) if channel=='drop' else b.get('skinned',0)
            opened=b.get('opened',0) if channel=='drop' else kills
            lootable=b.get('lootable',0) if channel=='drop' else kills
            if not all(n(v) for v in (kills,opened,lootable)) or not 20<=opened<=lootable<=kills: continue
            for item,v in b.get('items',{}).items():
                if not isinstance(v,dict) or not str(item).isdigit(): continue
                hits,qty=v.get('drops',0),v.get('qty',0)
                if not all(n(x) for x in (hits,qty)) or not 0<hits<=opened or not hits<=qty: continue
                # Conditional corpse chance times the fraction of kills with loot.
                # Small samples use a conservative bound; larger samples use the
                # documented observed rate, not a Classic estimate.
                p=(hits/opened if opened>=100 and hits<opened else lower_rate(hits,opened))*lootable/kills
                source='Forever Drop Tables (incl. Everloot/EG Link): %g/%g opened; %g/%g lootable; %s'%(hits,opened,lootable,kills,channel)
                yield str(item),str(npc),channel,p,qty/hits,source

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
    # Prefer actual world coordinates; alternate map records are not extra mobs.
    world=db.get('spw',{}).get(key,[])
    for table in (() if world else ('spm',) if db.get('spm',{}).get(key) else ('spz',)):
        for ui,flat in (db.get(table,{}).get(key) or {}).items():
            meta=db.get('umap',{}).get(str(ui),[])
            if not isinstance(meta,list) or len(meta)<3 or meta[2]!=3: continue
            for x,y in zip(flat[::2],flat[1::2]):
                if 0<x<1000 and 0<y<1000: groups[str(ui)].append((x/1000,y/1000))
    for row in world:
        if not row: continue
        for x,y in zip(row[1::2],row[2::2]):
            point=world_point(index,row[0],x,y)
            if point:
                ui,u,v=point
                if 0<u<1 and 0<v<1: groups[ui].append((u,v))
    # Recorded sightings can be roaming positions, not simultaneous spawns.
    # Cluster at roughly 1% of a zone and require a compact repeatable camp.
    for ui,pts in groups.items():
        unique=[]
        for x,y in sorted(set(pts)):
            if all((x-u)**2+(y-v)**2>=.012**2 for u,v in unique):
                unique.append((x,y))
        if len(unique)<4: continue
        cells=collections.defaultdict(list)
        for x,y in unique: cells[(int(x*25),int(y*25))].append((x,y))
        for (a,b),points in sorted(cells.items()):
            nearby=[p for i in range(a-1,a+2) for j in range(b-1,b+2) for p in cells.get((i,j),())]
            for x,y in points:
                local=[p for p in nearby if (p[0]-x)**2+(p[1]-y)**2<=.075**2]
                if len(local)<4: continue
                # Keep a reserve for roaming, shared spawns and other players.
                count=max(1,int(len(local)*.8))
                if count>=3: yield ui,x,y,count

# A reported 100% can be a single observed kill, not a guaranteed drop.
# Use a one-sided 95% Wilson lower estimate for uncertain observed rates.
# This is a conservative ranking estimate, not an assertion of the true rate.
def lower_rate(hits, trials):
    z=1.6448536269514722
    p=hits/trials
    return max(0,(p+z*z/(2*trials)-z*math.sqrt(p*(1-p)/trials+z*z/(4*trials*trials)))/(1+z*z/trials))

# Individually checked Forever rows, not Classic Era fallback rows.
# NPC ID, item ID, observed drops, observed kills. Checked 2026-12-14.
WOWHEAD_FOREVER={
    ('1821','14227'):(496,4007),
    ('1824','14227'):(650,4223),
}

def rate_info(db,table,npc,item,ch):
    if isinstance(ch,bool) or not isinstance(ch,(int,float)) or not math.isfinite(ch) or not 0<=ch<=10000:
        return None
    p=ch/10000
    verified=WOWHEAD_FOREVER.get((npc,item)) if table=='drop' else None
    if verified:
        hits,trials=verified
        return hits/trials,'Wowhead Forever: %d/%d (2026-12-14)'%(hits,trials),True
    sample=db.get('seen',{}).get('c'+npc,{}).get(item) if table=='drop' else None
    if isinstance(sample,list) and len(sample)>=2:
        hits,trials=sample[:2]
        if all(isinstance(x,(int,float)) and not isinstance(x,bool) and math.isfinite(x) for x in (hits,trials)) and trials>0 and 0<=hits<=trials:
            if trials>=20:
                # Even when the merged rate disagrees, never exceed the observed estimate.
                observed=lower_rate(hits,trials)
                return min(p,observed) if p>0 else observed,'ForeverDB observations: %g/%g; conservative 95%% bound'%(hits,trials),True
            if p>=.25: return None
    if not 0<p<.99: return None
    # No trustworthy denominator: retain the reference as information only.
    return p,'Unverified reference / skinning rate',False

def reliable_rate(db,table,npc,item,ch):
    info=rate_info(db,table,npc,item,ch)
    return info[0] if info else None

def market_eligible(meta,info,price):
    # Item class is the client ItemClass ID (index 4), quality is index 1.
    # Poor-quality junk is vendor-only, irrespective of posted prices.
    if len(meta)<5 or meta[1] not in (1,2,3,4,5,6,7,8): return False
    if isinstance(info,list) and info and info[0] in (1,4,5): return False
    # Repeatable consumables, reagents, gems and trade goods have priority.
    # Do not project auction revenue for equipment, recipes or miscellaneous
    # collectibles without actual sales evidence (the current feed has none).
    if meta[4] not in (0,2,3,4,5,7,9): return False
    if meta[4] in (2,4,9) and (price.get('history_samples',0)<24 or price.get('confidence',0)<.5): return False
    # No single-listing or single-stack price is sufficient evidence.
    if price.get('nearby_listings',0)<2 or price.get('nearby_units',0)<(2 if meta[4] in (2,4,9) else 5): return False
    return price.get('unit_copper',0)>0

def catalog(db,prices,level,skills,shared=None):
    loot=collections.defaultdict(dict); eligible=set()
    observed={(channel,npc,item):(p,qty,source) for item,npc,channel,p,qty,source in observed_channels(shared or {})}
    by_channel=collections.defaultdict(lambda:collections.defaultdict(dict))
    for (channel,npc,item),v in observed.items(): by_channel[channel][item][npc]=v
    for table,required in (('drop',[]),('skin',['Skinning'])):
        if not set(required).issubset(skills): continue
        for item in set(db.get(table,{}))|set(by_channel[table]):
            rows=db.get(table,{}).get(item,[])
            meta=db['item'].get(item)
            if not isinstance(meta,list) or not meta or not meta[0]: continue
            vendor=db.get('iprice',{}).get(item,[0,0])
            vendor=vendor[1] if isinstance(vendor,list) and len(vendor)>1 else 0
            info=db.get('iinfo',{}).get(item,[])
            tradable=market_eligible(meta,info,prices.get(item,{}))
            # Repeated records for the same NPC in one loot channel are not extra drops.
            channels={}
            for npc,ch in pairs(rows):
                if isinstance(ch,(int,float)) and not isinstance(ch,bool) and math.isfinite(ch) and 0<=ch<=10000:
                    channels[npc]=min(ch,channels.get(npc,ch))
            for npc in set(channels)|set(by_channel[table].get(item,{})):
                ch=channels.get(npc,0)
                direct=observed.get((table,npc,item))
                qty=1
                if direct and not (table=='drop' and (npc,item) in WOWHEAD_FOREVER):
                    p,qty,source=direct; verified=True
                else:
                    info=rate_info(db,table,npc,item,ch)
                    if not info: continue
                    p,source,verified=info
                # No unverified chance contributes to any ranked income, including vendor loot.
                if not verified or p<=0: continue
                # Ordinary loot and skinning are separate opportunities. With
                # unknown correlation use the larger probability as a conservative
                # bound, while preserving the sum of expected item quantities.
                entry=loot[npc].get(item)
                if entry:
                    total=entry['chance']*entry['mean_quantity']+p*qty
                    entry['chance']=max(entry['chance'],p)
                    entry['mean_quantity']=total/entry['chance']
                    entry['source']+=' + '+source
                else:
                    loot[npc][item]=dict(item_id=int(item),name=meta[0],chance=p,mean_quantity=qty,vendor_copper=max(0,vendor or 0),tradable=tradable,source=source,requires=[])
                if tradable and prices.get(item,{}).get('unit_copper',0)*.95>max(0,vendor or 0): eligible.add(npc)
    index=map_index(db)
    for npc in sorted(eligible):
        meta=db['npc'].get(npc);key='c'+npc
        if not isinstance(meta,list) or len(meta)<5: continue
        name,_,lo,hi,rank=meta[:5]
        if not isinstance(lo,int) or not isinstance(hi,int) or not 1<=lo<=hi<=level or rank!=0: continue
        if str(name).strip().casefold() in ('barnabus','deadmire'): continue # known singleton, not a repeatable camp
        if db.get('nfac',{}).get(npc) in ('A','AH') or db.get('nevent',{}).get(npc) or db.get('nsvc',{}).get(npc): continue
        if db.get('ind',{}).get(key): continue
        resp=db.get('resp',{}).get(key,300)
        if not isinstance(resp,(int,float)) or not 10<=resp<=3600: resp=300
        # Conservative full cycle includes reacquisition and movement; the Lua
        # slider uses this same effective replenishment ceiling.
        resp=resp
        gold=db.get('gold',{}).get(npc,[0]);coin=gold[0] if isinstance(gold,list) and gold else 0
        # Select densest local camp per zone. All mobs and all qualifying zones compete.
        best={}
        for ui,x,y,count in locations(db,key,index):
            if ui not in best or count>best[ui][2]: best[ui]=(x,y,count)
        for ui,(x,y,count) in best.items():
            # Base 80 kills/hour including movement, adjusted for level and sparse spawns.
            seconds=12+max(0,hi-level)*1.5
            if count*3600/resp<10: continue
            yield dict(npc_id=int(npc),mob=name,zone=db['umap'][ui][0],map_id=int(ui),x=x,y=y,min_level=lo,max_level=hi,spawns=count,respawn_seconds=resp,seconds_per_action=seconds,coin_copper=max(0,coin or 0),open_world=True,source='ForeverDB',partial=True,throughput_assumed=True,loot=list(loot[npc].values()))
