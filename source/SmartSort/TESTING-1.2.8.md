Offline regression tests (texlua):
- test_attach.lua: account-wide saved preferences and alternate-character login with unavailable equipment set API; late/high-numbered Bagnon inventory; API-provided bank without [0]; inventory and bank sort scopes; settings click; no duplicate buttons; cached views read-only; provider replacement; default backpack and bank; native window reuse; delayed creation during combat.
- test_bank.lua: bank ownership isolation.
- Lua syntax checked; archive integrity and SHA-256 checked.
Live Forever test pending: login on Druid and Paladin, open/close bags and bank, click both sort buttons, verify auto toggle, then repeat after /reload. Stock panel button placement is a fallback.
