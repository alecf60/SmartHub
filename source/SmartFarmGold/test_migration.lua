local SF={}
SmartFarmDB={characters={P={farms={{id=7}},nextID=8,position={x=5,y=6,w=420,h=360}}},postCounts={['Item-1']=4}}
SmartFarmSaleDB={example=1}
UnitGUID=function() return 'P' end
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
assert(SF.init().farms[1].id==7)
assert(SmartFarmGoldDB.postCounts['Item-1']==4 and SmartFarmGoldSaleDB.example==1)
SF.db.farms[1].id=8
assert(SmartFarmDB.characters.P.farms[1].id==7)
assert(SF.init().farms[1].id==8)
print('Legacy farm settings, post counts and one-time independent migration passed')
