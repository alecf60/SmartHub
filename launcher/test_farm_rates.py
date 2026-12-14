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
