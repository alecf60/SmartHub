"""Direct Blizzard Forever market adapter. Credentials never persisted by this module."""
import argparse, base64, collections, datetime, email.utils, getpass, gzip, json, os, time
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.parse import urlencode
from farm_rank import write
BASE='https://us.api.blizzard.com/data/wow/ruleset/1/auctions/'
NAMESPACE='dynamic-forever-us'

def fetch(url, headers, data=None):
    with urlopen(Request(url,headers=headers,data=data),timeout=90) as r:
        raw=r.read(); return json.loads(gzip.decompress(raw) if r.headers.get('Content-Encoding','').lower()=='gzip' else raw), r.headers

def token(client, secret):
    auth=base64.b64encode(f'{client}:{secret}'.encode()).decode()
    obj,_=fetch('https://oauth.battle.net/token',{'Authorization':'Basic '+auth,'Content-Type':'application/x-www-form-urlencoded'},urlencode({'grant_type':'client_credentials'}).encode())
    return obj['access_token']

def price_book(*pages, observations=None):
    book=collections.defaultdict(list); seen=set()
    for page in pages:
        if not isinstance(page.get('auctions'),list): raise ValueError('Missing auction records')
        for a in page['auctions']:
            key=a['id']; q=a['quantity']; item=a['item']['id']
            if key in seen: continue
            seen.add(key)
            if not isinstance(q,int) or q<=0: continue
            p=a.get('unit_price') or (a.get('buyout',0)/q)
            if p>0:
                book[str(item)].append((p,q))
                if observations is not None: observations[str(key)]=(item,q,p)
    if not book: raise ValueError('Empty market; keeping previous snapshot')
    result={}
    for item, listings in book.items():
        listings.sort(); supply=sum(q for _,q in listings)
        # Use the actual lowest buyout, never an inflated volume-weighted quote.
        # Multiple nearby listings and units are evidence of market depth, not sales.
        floor=listings[0][0]
        nearby=[(p,q) for p,q in listings if p<=floor*1.5]
        result[item]={'unit_copper':floor,'listed_units':supply,'floor_copper':floor,'floor_units':sum(q for value,q in listings if value==floor),'nearby_listings':len(nearby),'nearby_units':sum(q for _,q in nearby)}
    return result

def snapshot(client,secret,house=110):
    if not isinstance(house,int) or house not in (110,111,112,119,123): raise ValueError("Invalid Alliance auction house ID")
    headers={'Authorization':'Bearer '+token(client,secret),'Accept':'application/json','Accept-Encoding':'gzip'}
    pages=[]; dates=[]
    for suffix in ('','/commodities'):
        obj,h=fetch(BASE+str(house)+suffix+'?'+urlencode({'namespace':NAMESPACE,'locale':'en_US'}),headers)
        if not h.get('Last-Modified'): raise ValueError('No source snapshot timestamp')
        dates.append(email.utils.parsedate_to_datetime(h['Last-Modified']).timestamp()); pages.append(obj)
    if max(dates)-min(dates)>7200: raise ValueError('Auction and commodity feeds too far apart')
    observations={}
    prices=price_book(*pages,observations=observations)
    return {'market':'US PvP Alliance','house_id':house,'price_source':'blizzard','timestamp':min(dates),'prices':prices,'auction_observations':observations}

def main():
    p=argparse.ArgumentParser(); p.add_argument('farms',type=Path);p.add_argument('output',type=Path);p.add_argument('--level',type=int,default=60);p.add_argument('--skill',action='append',default=[]);p.add_argument('--hourly',action='store_true');a=p.parse_args()
    client=os.environ.get('SMARTFARM_CLIENT_ID') or input('Blizzard Client ID: ')
    secret=os.environ.get('SMARTFARM_CLIENT_SECRET') or getpass.getpass('Blizzard Client Secret: ')
    while True:
        try:
            data=snapshot(client,secret); data['farms']=json.loads(a.farms.read_text(encoding='utf-8'))
            if not data['farms']: raise ValueError('No sourced farm records; keeping previous data')
            write(data,a.output,a.level,a.skill);print('Updated Blizzard snapshot',datetime.datetime.fromtimestamp(data['timestamp']).isoformat(),flush=True)
        except Exception as e:
            # Do not print HTTP response bodies or credentials.
            print('Refresh failed:',type(e).__name__,flush=True)
            if not a.hourly: raise SystemExit(1)
        if not a.hourly: break
        time.sleep(3600)
if __name__=='__main__': main()
