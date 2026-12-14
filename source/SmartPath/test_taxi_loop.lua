local ns={}
assert(loadfile('source/SmartPath/Engine/Adapter.lua'))('SmartPath',ns)
local filter=ns.SmartPathEngine.FilterTaxiPaths
local paths={{from=1,to=2},{from=2,to=1},{from=2,to=3},{from=3,to=2},{from=3,to=4}}
assert(filter(paths,{})==paths)
local first=filter(paths,{[1]=true})
assert(#first==4)
for _,edge in ipairs(first) do assert(edge.to~=1) end
local second=filter(paths,{[1]=true,[2]=true})
assert(#second==2)
for _,edge in ipairs(second) do assert(edge.to~=1 and edge.to~=2) end
assert(#paths==5)
print('SmartPath taxi loop regression passed')
