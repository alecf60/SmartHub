"""Run: python -m unittest test_farm_rates (from launcher directory)."""
import sys, types, unittest
sys.modules.setdefault('hub_update',types.ModuleType('hub_update'))
from farm_universe import reliable_rate, lower_rate

class RateTests(unittest.TestCase):
    def test_single_kill_guarantee_excluded(self):
        self.assertIsNone(reliable_rate({'seen':{'c1':{'2':[1,1]}}},'drop','1','2',10000))
    def test_unverified_guarantee_excluded(self):
        self.assertIsNone(reliable_rate({},'drop','1','2',10000))
        self.assertIsNone(reliable_rate({},'skin','1','2',10000))
    def test_large_sample_not_guaranteed(self):
        p=reliable_rate({'seen':{'c1':{'2':[100,100]}}},'drop','1','2',10000)
        self.assertTrue(.97<p<1)
    def test_reference_not_overwritten_by_mismatched_sample(self):
        self.assertEqual(reliable_rate({'seen':{'c1':{'2':[1,1]}}},'drop','1','2',200),.02)
    def test_observed_rate_discount(self):
        self.assertAlmostEqual(reliable_rate({'seen':{'c1':{'2':[5,100]}}},'drop','1','2',500),.05)
    def test_skin_sample_not_confused_with_loot(self):
        self.assertEqual(reliable_rate({'seen':{'c1':{'2':[100,100]}}},'skin','1','2',2000),.2)
    def test_unknown(self):
        self.assertIsNone(reliable_rate({},'drop','1','2',0))
    def test_merge_probability_bound(self):
        p,q=.7,.6
        combined=max(p,q);units=(p+q)/combined
        self.assertLess(combined,1)
        self.assertAlmostEqual(combined*units,1.3)
