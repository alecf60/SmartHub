"""SmartHub-managed SmartFarm refresh. No secrets in files or log messages."""
import json, re, threading, time
from pathlib import Path
from urllib.error import HTTPError
import hub_update
import farm_blizzard
import farm_rank
import farm_universe
import farm_history
SERVICE='SmartHub-SmartFarm'
HOUSE=110
LOCK=threading.RLock()
INTERVAL=3600
RETRY=300

def vault():
    from keyring.backends.Windows import WinVaultKeyring
    return WinVaultKeyring()

def credentials():
    raw=vault().get_password(SERVICE,'blizzard')
    if not raw: return None
    value=json.loads(raw)
    return value['id'],value['secret']

def store(client,secret):
    if not client or not secret: raise ValueError('Both credentials required')
    vault().set_password(SERVICE,'blizzard',json.dumps({'id':client,'secret':secret}))

def forget():
    if credentials(): vault().delete_password(SERVICE,'blizzard')

def cache_path(root): return root/'SmartFarm'/'Data.lua'

def stamp(path):
    try:
        b=path.read_bytes()
        if len(b)>10_000_000 or not b.startswith(b'SmartFarmData = ') or br'["\114\111\119\115"]={{' not in b: return 0
        m=re.search(rb'\["\\116\\105\\109\\101\\115\\116\\097\\109\\112"\]=([1-9][0-9]+(?:\.[0-9]+)?)',b)
        return float(m.group(1)) if m else 0
    except OSError: return 0

def valid(path): return stamp(path)>0

def preserve(root,target,stage):
    # Called under LOCK before folder swap; never downgrade a valid cached snapshot.
    live=target/'Data.lua'; cache=cache_path(root)
    if stamp(live)>stamp(cache): hub_update.atomic(cache,live.read_bytes())
    if valid(cache): hub_update.atomic(stage/'Data.lua',cache.read_bytes())

def restore(root,addon):
    cache=cache_path(root); live=addon/'Data.lua'; c,l=stamp(cache),stamp(live)
    if l>c: hub_update.atomic(cache,live.read_bytes())
    elif c>l: hub_update.atomic(live,cache.read_bytes())
    return max(c,l)>0

class Service:
    def __init__(self,root,notify):
        self.root=root; self.notify=notify; self.busy=False; self.next=0; self.status='Not configured'; self.generation=0
    def configured(self):
        try: return bool(credentials())
        except Exception: return False
    def reset(self):
        self.generation+=1; self.next=0
    def refresh(self,addon,level,skills,force=False):
        if self.busy or not (addon/'SmartFarm.toc').is_file(): return
        try: auth=credentials()
        except Exception:
            self.status='Windows Credential Manager unavailable'; return
        if not auth: self.status='Not configured'; return
        try:
            with LOCK:
                if not (addon/'SmartFarm.toc').is_file(): return
                restore(self.root,addon)
        except OSError:
            self.status='Could not restore cached market data'; return
        if not force and time.monotonic()<self.next: return
        self.busy=True; self.status='Refreshing market'; generation=self.generation
        def worker():
            try:
                data=farm_history.adjust(self.root,farm_blizzard.snapshot(*auth,HOUSE))
                data['farms']=list(farm_universe.catalog(farm_universe.database(self.root),data['prices'],level,skills,farm_universe.shared_counts(self.root)))
                rows=farm_rank.rank(data,level,skills)
                # Retain competing sources and secondary loot for local exclusions.
                # Bound the transmitted snapshot while keeping diverse candidates.
                chosen=[]; counts={}
                for row in rows:
                    key=row['item_id']; n=counts.get(key,0)
                    if n<5:
                        chosen.append(row); counts[key]=n+1
                    if len(chosen)>=500: break
                rows=chosen
                if not rows: raise ValueError('No eligible priced farms')
                payload=('SmartFarmData = '+farm_rank.lua({'timestamp':data['timestamp'],'rows':rows,'rate_model':5,'target_model':6,'market_model':4,'history_days':data['history_days'],'history_snapshots':data['history_snapshots']})+'\n').encode('ascii')
                with LOCK:
                    if generation!=self.generation or not (addon/'SmartFarm.toc').is_file(): return
                    # Reject older source snapshots rather than overwriting fresher rankings.
                    # Equal timestamps are allowed: profile changes may change rankings.
                    if data['timestamp']<max(stamp(cache_path(self.root)),stamp(addon/'Data.lua')):
                        raise ValueError('Older snapshot')
                    hub_update.atomic(cache_path(self.root),payload)
                    hub_update.atomic(addon/'Data.lua',payload)
                self.status='Evaluated '+str(len(data['farms']))+' farms | '+str(data['history_snapshots'])+' market snapshots | /reload in WoW'
                self.next=time.monotonic()+INTERVAL
            except HTTPError as e:
                self.status=f'Market refresh failed (HTTP {e.code}); retained previous data'; self.next=time.monotonic()+RETRY
            except Exception as e:
                self.status='Market refresh failed ('+type(e).__name__+'); retained previous data'; self.next=time.monotonic()+RETRY
            finally:
                self.busy=False; self.notify(self.status)
        threading.Thread(target=worker,daemon=True).start()
