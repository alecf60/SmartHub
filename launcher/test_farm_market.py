"""Regression fixtures: manipulated asking prices are not accepted as revenue."""
import sys,types,unittest
sys.modules.setdefault('hub_update',types.ModuleType('hub_update'))
from farm_universe import market_eligible
from farm_blizzard import price_book
def listing(i,p,q=1,item=1):
    return dict(id=i,item=dict(id=item),quantity=q,buyout=p*q)
class MarketTests(unittest.TestCase):
    def test_cheap_floor_not_high_stack(self):
        b=price_book({'auctions':[listing(1,400),listing(2,40000000,100)]})['1']
        self.assertEqual(b['unit_copper'],400)
        self.assertEqual(b['nearby_listings'],1)
    def test_junk_is_vendor_only(self):
        self.assertFalse(market_eligible(['Broken Lock',0,1,1,15],[],dict(unit_copper=90000000,nearby_listings=99,nearby_units=999)))
    def test_recipe_is_vendor_only(self):
        self.assertFalse(market_eligible(['Plans',2,1,1,9],[],dict(unit_copper=90000000,nearby_listings=99,nearby_units=999)))
    def test_green_equipment_vendor_only(self):
        self.assertFalse(market_eligible(['Gloves',2,1,1,4],[],dict(unit_copper=4000,nearby_listings=20,nearby_units=20)))
    def test_single_expensive_material_rejected(self):
        self.assertFalse(market_eligible(['Cloth',1,1,1,7],[],dict(unit_copper=90000000,nearby_listings=1,nearby_units=20)))
    def test_supported_material(self):
        self.assertTrue(market_eligible(['Leather',1,1,1,7],[],dict(unit_copper=4000,nearby_listings=3,nearby_units=30)))
