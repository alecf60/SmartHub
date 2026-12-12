import tempfile, unittest
from pathlib import Path
from farm_history import adjust
class HistoryTests(unittest.TestCase):
    def test_history_spike_and_restart(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            start=1800000000
            def feed(i,p):
                return adjust(root,dict(timestamp=start+i*3600,house_id=110,prices={'1':dict(unit_copper=p,nearby_units=20,nearby_listings=4)},auction_observations={'1':(1,20,p)}))
            for i in range(24): feed(i,100)
            x=feed(24,100000)
            self.assertLessEqual(x['prices']['1']['unit_copper'],125)
            self.assertEqual(x['history_snapshots'],25)
            self.assertEqual(feed(24,100000)['history_snapshots'],25)
            self.assertEqual(feed(25,50)['prices']['1']['unit_copper'],50)
            self.assertNotIn('sold24h',x['prices']['1'])
