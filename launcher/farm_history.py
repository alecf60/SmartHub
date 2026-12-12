"""Persistent market observations. Asking prices and listing exits are not sales.
One observation per item per distinct hourly source bucket, retained 31 days.
No credentials, player identities, or auction-owner information are stored.
"""
import math, sqlite3, statistics, datetime
DAY=86400
HOUR=3600

def median(values):
    return statistics.median(values) if values else None

def adjust(root,data):
    stamp=int(data['timestamp'])
    bucket=stamp//HOUR*HOUR
    path=root/'SmartFarm'/'market-history.sqlite3'
    path.parent.mkdir(parents=True,exist_ok=True)
    con=sqlite3.connect(str(path),timeout=30)
    try:
        con.execute('PRAGMA journal_mode=WAL')
        con.execute('CREATE TABLE IF NOT EXISTS snapshots (house INTEGER, bucket INTEGER, stamp INTEGER, PRIMARY KEY(house,bucket))')
        con.execute('CREATE TABLE IF NOT EXISTS prices (house INTEGER, item INTEGER, bucket INTEGER, price REAL, units INTEGER, listings INTEGER, PRIMARY KEY(house,item,bucket))')
        con.execute('CREATE INDEX IF NOT EXISTS price_age ON prices(house,bucket)')
        con.execute('CREATE TABLE IF NOT EXISTS latest (house INTEGER, auction TEXT, item INTEGER, qty INTEGER, price REAL, PRIMARY KEY(house,auction))')
        con.execute('CREATE TABLE IF NOT EXISTS exits (house INTEGER, item INTEGER, bucket INTEGER, units INTEGER, PRIMARY KEY(house,item,bucket))')
        house=int(data['house_id'])
        prices=data['prices']
        previous=con.execute('SELECT MAX(stamp) FROM snapshots WHERE house=?',(house,)).fetchone()[0]
        if previous is not None and stamp<previous:
            raise ValueError('Out-of-order market snapshot')
        existing=con.execute('SELECT stamp FROM snapshots WHERE house=? AND bucket=?',(house,bucket)).fetchone()
        # Never count a manual refresh of the same market feed twice.
        if existing is None:
            con.execute('INSERT INTO snapshots VALUES (?,?,?)',(house,bucket,stamp))
            con.executemany('INSERT INTO prices VALUES (?,?,?,?,?,?)',((house,int(k),bucket,float(p['unit_copper']),int(p.get('nearby_units',0)),int(p.get('nearby_listings',0))) for k,p in prices.items() if p['unit_copper']>0))
            if previous is not None and 0<stamp-previous<=3*HOUR:
                # Disappearances may be sales, cancellations, expiry or relisting.
                # Use only as an upper bound on turnover, never confirmed purchases.
                now=data.get('auction_observations',{})
                removed={}
                for auction,item,qty,price in con.execute('SELECT auction,item,qty,price FROM latest WHERE house=?',(house,)):
                    cur=now.get(auction)
                    if cur is None: delta=qty
                    elif int(cur[0])==item: delta=max(0,qty-int(cur[1]))
                    else: delta=0
                    if delta and price<=prices.get(str(item),{}).get('unit_copper',0)*1.5:
                        removed[item]=removed.get(item,0)+delta
                con.executemany('INSERT INTO exits VALUES (?,?,?,?)',((house,k,bucket,v) for k,v in removed.items()))
            con.execute('DELETE FROM latest WHERE house=?',(house,))
            con.executemany('INSERT INTO latest VALUES (?,?,?,?,?)',((house,k,int(v[0]),int(v[1]),float(v[2])) for k,v in data.get('auction_observations',{}).items()))
        cutoff=bucket-31*DAY
        for table in ('prices','snapshots','exits'):
            con.execute('DELETE FROM '+table+' WHERE house=? AND bucket<?',(house,cutoff))
        con.commit()
        periods=con.execute('SELECT bucket FROM snapshots WHERE house=? AND bucket>=? ORDER BY bucket',(house,bucket-30*DAY)).fetchall()
        times=[v[0] for v in periods]
        week_count=sum(t>=bucket-7*DAY for t in times)
        recent_count=sum(t>=bucket-DAY for t in times)
        # Fetch history once, in item order, without per-item SQL queries.
        rows=con.execute('SELECT item,bucket,price,units,listings FROM prices WHERE house=? AND bucket>=? ORDER BY item,bucket',(house,bucket-30*DAY))
        from itertools import groupby
        for item,group in groupby(rows,key=lambda r:r[0]):
            p=prices.get(str(item))
            if p is None: continue
            samples=list(group)
            supported=[r for r in samples if r[3]>=10 and r[4]>=3]
            d=[r[2] for r in supported if r[1]>=bucket-DAY]
            w=[r[2] for r in supported if r[1]>=bucket-7*DAY]
            m=[r[2] for r in supported]
            md,mw,mm=median(d),median(w),median(m)
            p['median24h']=md or 0;p['median7d']=mw or 0;p['median30d']=mm or 0
            p['history_samples']=len(m)
            p['availability7d']=len(w)/max(1,week_count)
            p['confidence']=min(1,len(w)/24)*p['availability7d']
            current=p['unit_copper']
            # Price declines pass through immediately. Spikes require sustained support.
            anchors=[]
            if len(d)>=6: anchors.append(md*1.15)
            if len(w)>=12: anchors.append(mw*1.25)
            if len(m)>=24: anchors.append(mm*1.5)
            # Weekly market pattern: comparable UTC weekday and hour (within 2h).
            now=datetime.datetime.fromtimestamp(bucket,datetime.timezone.utc)
            slot=[]
            for r in supported:
                if r[1]>=bucket-DAY: continue
                t=datetime.datetime.fromtimestamp(r[1],datetime.timezone.utc)
                if t.weekday()==now.weekday() and abs(t.hour-now.hour)<=2: slot.append(r[2])
            if len(slot)>=6: p['seasonal_median']=median(slot)
            # Seasonal data is descriptive only; cannot override anti-spike safeguards.
            if anchors: p['unit_copper']=min(current,*anchors)
            if week_count>=12 and p['availability7d']<.25:
                p['nearby_listings']=0
        for item,units in con.execute('SELECT item,SUM(units) FROM exits WHERE house=? AND bucket>=? GROUP BY item',(house,bucket-DAY)):
            p=prices.get(str(item))
            if p is not None: p['observed_exit_units24h']=units
        # No sold24h field: exits cannot establish realized demand.
        data['history_days']=round((bucket-min(times))/DAY,2) if times else 0
        data['history_snapshots']=len(times)
        return data
    finally:
        con.close()
