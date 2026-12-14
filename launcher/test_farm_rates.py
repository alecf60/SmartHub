import sys,types,unittest
sys.modules.setdefault('hub_update',types.ModuleType('hub_update'))
from farm_universe import reliable_rate,rate_info,lower_rate,catalog
class RateTests(unittest.TestCase):
    def test_single_kill_guarantee_excluded(self):
        self.assertIsNone(reliable_rate({'seen':{'c1':{'2':[1,1]}}},'drop','1','2',10000))
    def test_wowhead_exact(self):
        self.assertAlmostEqual(reliable_rate({},'drop','1821','14227',2000),496/4007)
        self.assertAlmostEqual(reliable_rate({},'drop','1824','14227',1000),650/4223)
    def test_reference_not_verified(self):
        self.assertFalse(rate_info({},'drop','1','2',200)[2])
    def test_skin_not_verified(self):
        self.assertFalse(rate_info({'seen':{'c1':{'2':[100,100]}}},'skin','1','2',2000)[2])
    def test_observed_bound(self):
        self.assertLess(reliable_rate({'seen':{'c1':{'2':[5,100]}}},'drop','1','2',500),.05)
    def test_disagreeing_observation_caps_reference(self):
        self.assertLess(reliable_rate({'seen':{'c1':{'2':[5,100]}}},'drop','1','2',2000),.05)
    def test_guarantee_bound(self):
        self.assertTrue(.97<reliable_rate({'seen':{'c1':{'2':[100,100]}}},'drop','1','2',10000)<1)
    def test_unknown(self):
        self.assertIsNone(reliable_rate({},'drop','1','2',0))
    def test_zero_observed(self):
        self.assertEqual(reliable_rate({'seen':{'c1':{'2':[0,100]}}},'drop','1','2',2000),0)

class SharedCountTests(unittest.TestCase):
    def test_solo_denominator_and_quantity(self):
        from farm_universe import observed_channels
        shared={'mobs':{'1':{'buckets':{'1':{'kills':200,'lootable':160,'opened':100,'items':{'2':{'drops':25,'qty':50}}},'2':{'kills':100,'lootable':100,'opened':100,'items':{'2':{'drops':90,'qty':90}}}}}}}
        row=list(observed_channels(shared))[0]
        self.assertAlmostEqual(row[3],.2)
        self.assertEqual(row[4],2)
    def test_skin_separate(self):
        from farm_universe import observed_channels
        row=list(observed_channels({'mobs':{'1':{'skins':{'skinned':200,'items':{'2':{'drops':100,'qty':150}}}}}}))[0]
        self.assertEqual(row[2],'skin')
        self.assertEqual(row[3],.5)
        self.assertEqual(row[4],1.5)
    def test_bad_denominator(self):
        from farm_universe import observed_channels
        self.assertEqual(list(observed_channels({'mobs':{'1':{'buckets':{'1':{'kills':20,'lootable':10,'opened':30,'items':{'2':{'drops':20,'qty':20}}}}}}})),[])
