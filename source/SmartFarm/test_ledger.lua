local SF={}
assert(loadfile('source/SmartFarm/Core.lua'))('SmartFarm',SF)
local db={farms={},nextID=1}
local s={map=1,x=.2,y=.3,zone='Test',kills=100,coin=10000,items={['5']=20},mobs={['12']={count=100,name='Mob'}}}
assert(SF.finish(s,899,db)==nil and #db.farms==0)
assert(SF.finish(s,900,db) and #db.farms==1)
assert(SF.finish(s,1800,db) and #db.farms==1)
assert(db.farms[1].kills==200 and db.farms[1].items['5']==40 and db.farms[1].seconds==2700)
assert(db.farms[1].x==.2 and db.farms[1].y==.3)
C_Item={GetItemInfo=function() return 'Material','',1,1,1,'','',20,'',1,100,7,0,0 end}
local a=SF.rank(db,{prices={['5']={price=1000}},house='faction'})[1]
local b=SF.rank(db,{prices={['5']={price=2000}},house='faction'})[1]
assert(math.abs(a.gph-(20000+40*950)*3600/2700)<.001)
assert(b.gph>a.gph)
s.x=.5;assert(SF.finish(s,900,db) and #db.farms==2)
print('15-minute cutoff, farm merge, start coordinates, repricing passed')

assert(SF.item(5).bind==0 and SF.item(5).quality==1)
