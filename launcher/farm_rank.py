"""SmartFarm ranking core. Input must be normalized, sourced data; no invented prices."""
import json, math, os, sys, tempfile, time
from pathlib import Path

def number(x):
    if isinstance(x,bool) or not isinstance(x,(float,int)) or not math.isfinite(x) or x<0: raise ValueError('Invalid nonnegative number')
    return x

def sustainable_rate(kills, spawns, respawn, action_cap):
    return min(kills, action_cap, spawns*3600/max(1,respawn))

def rank(data, level=60, skills=(), kills=270):
    if data['market']!='US PvP Alliance' or data['price_source']!='blizzard': raise ValueError('Wrong market or price source')
    stamp=number(data['timestamp']); prices=data['prices']; results=[]
    if stamp>time.time()+300: raise ValueError('Future snapshot')
    for farm in data['farms']:
        if not farm['open_world'] or farm['max_level']>level or not set(farm.get('requires',[])).issubset(skills): continue
        if not 0<farm['x']<1 or not 0<farm['y']<1: continue
        rate=sustainable_rate(kills,number(farm['spawns']),number(farm['respawn_seconds']),3600/max(1,number(farm['seconds_per_action'])))
        total=rate*number(farm.get('coin_copper',0)); target=None; seen=set(); breakdown=[]; loot_values=[]
        for loot in farm['loot']:
            id=str(loot['item_id']); chance=number(loot['chance']); units=number(loot['mean_quantity']); vendor=number(loot.get('vendor_copper',0))
            if chance>1 or id in seen: raise ValueError('Invalid or duplicate loot entry')
            seen.add(id)
            if not set(loot.get('requires',[])).issubset(skills): continue
            p=prices.get(id,{}); price=number(p.get('unit_copper',0)); sold=p.get('sold24h'); hourly=rate*chance*units
            # Estimated sales are a conservative cap, not a guaranteed sell-through probability.
            # A farm target must contribute meaningful repeatable auction revenue.
            # Incidental rare drops still have vendor value but cannot label a farm.
            eligible=bool(loot.get('tradable',False) and price*.95>vendor)
            auction_units=(min(hourly,number(sold)) if sold is not None else hourly) if eligible else 0
            loot_values.append(dict(id=int(id),name=loot['name'],chance=chance,quantity=units,vendor=vendor,price=price,auction=eligible,source=loot['source'],**({'sold':sold} if sold is not None else {})))
            value=auction_units*price*.95+(hourly-auction_units)*vendor
            total+=value
            if value>0: breakdown.append(dict(name=loot['name'],gph=value/10000,source=loot['source']))
            if auction_units>0 and (target is None or auction_units*(price*.95-vendor)>target['uplift']):
                target=dict(item_id=int(id),name=loot['name'],price=price,chance=chance,contribution=value,uplift=auction_units*(price*.95-vendor),source=loot['source'])
        if target:
            results.append(dict(target,npc_id=farm.get('npc_id',0),zone=farm['zone'],mob=farm['mob'],min_level=farm['min_level'],max_level=farm['max_level'],map_id=farm['map_id'],x=farm['x'],y=farm['y'],spawns=farm['spawns'],respawn=farm['respawn_seconds'],rate=rate,gph=total/10000,location_source=farm['source'],partial=farm.get('partial',False),throughput_assumed=farm.get('throughput_assumed',False),seconds_per_action=farm['seconds_per_action'],loot_values=loot_values,coin_per_kill=farm.get('coin_copper',0),breakdown=sorted(breakdown,key=lambda x:-x['gph'])[:6],no_drop=(1-target['chance'])**int(rate)))
    return sorted(results,key=lambda r:(-r['gph'],r['item_id'],r['zone']))

def lua(v):
    if isinstance(v,str): return '"'+''.join('\\%03d'%b for b in v.encode('utf-8'))+'"'
    if isinstance(v,bool): return 'true' if v else 'false'
    if isinstance(v,(float,int)): return str(number(v))
    if isinstance(v,list): return '{'+','.join(map(lua,v))+'}'
    if isinstance(v,dict): return '{'+','.join('['+lua(k)+']='+lua(x) for k,x in v.items())+'}'
    raise ValueError('Unsupported data')

def write(data,output,level,skills):
    payload={'timestamp':data['timestamp'],'rows':rank(data,level,skills)}
    dest=Path(output); dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w',encoding='ascii',dir=dest.parent,delete=False) as f:
        f.write('SmartFarmData = '+lua(payload)+'\n'); tmp=f.name
    os.replace(tmp,dest)

if __name__=='__main__':
    import argparse
    p=argparse.ArgumentParser(); p.add_argument('snapshot');p.add_argument('output');p.add_argument('--level',type=int,default=60);p.add_argument('--skill',action='append',default=[]);a=p.parse_args()
    write(json.loads(Path(a.snapshot).read_text(encoding='utf8')),a.output,a.level,a.skill)
