# 1.2.5 regression checklist

- Open bank with disordered inventory and bank. Compare item totals and IDs separately before and after each automatic sort.
- Right-click an inventory item to deposit, and a bank item to withdraw; only the manually selected item should cross containers.
- Sort bank and bags during concurrent BAG_UPDATE events; verify requests finish serially.
- Reject invalid or overlapping bag IDs before pickup; check /ss status on rejection.
- Close bank during sorting, reopen and test again.
- Verify specialty bags remain excluded and rules unchanged.

Release archive entries and CRCs checked, SHA-256 checked, SmartPath manifest entry unchanged. Lua runtime and live WoW behavior not tested here.
