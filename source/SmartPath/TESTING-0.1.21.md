# SmartPath 0.1.21 regression checklist

- In Winterspring, land from a flight, move a few hundred yards, place a local pin. A personal teleport must beat a terrain-verified direct route; a slower or unverifiable shortcut must not displace it.
- While a route calculation is pending, move at least 100 yards and request the same pin: the old calculation must not be reused.
- With an available Stormwind hearthstone, route from Winterspring to Stormwind: the hearthstone remains eligible.
- Verify druid Moonglade and mage teleport/portal shortcuts remain eligible for faster cross-zone travel.
- Check an obstructed local destination: if direct terrain cannot be verified, normal route search remains available.

Manifest hashes checked against the preceding 0.1.20 source; in-game routing and installation tests require the WoW client and SmartHub launcher. Patch-only release requires installed 0.1.20.
