import unittest,time
from farm_rank import sustainable_rate,rank
class RebuildTests(unittest.TestCase):
    def test_rates(self):
        self.assertEqual(sustainable_rate(270,5,60,300),270)
        self.assertEqual(sustainable_rate(270,23,300,300),270)
        self.assertEqual(sustainable_rate(270,3,300,300),36)
    def test_income(self):
        f=dict(open_world=True,min_level=50,max_level=55,x=.5,y=.5,spawns=23,respawn_seconds=300,seconds_per_action=12,coin_copper=100,zone='Felwood',mob='Fixture',map_id=1,source='Fixture',loot=[dict(item_id=1,name='Living Essence',chance=.05,mean_quantity=1,vendor_copper=0,tradable=True,source='Fixture')])
        d=dict(market='US PvP Alliance',price_source='blizzard',timestamp=time.time(),prices={'1':dict(unit_copper=40000)},farms=[f])
        self.assertAlmostEqual(rank(d)[0]['gph'],54)
