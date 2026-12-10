# SmartSort 1.1.0 validation

Executed offline with a mocked WoW container API, event dispatch, cursor, stack operations, and timers:
- Initial ordering, grouping, stack consolidation, item-count preservation, saved equipment and specialty bag protection.
- Keep/Sell reassignment, removal, quest protection, auto-off manual sorting.
- Cached loot handling with no repeated metadata query and no idle scans.
- Merchant/combat pause and automatic resumption.
- Delayed metadata reclassification.
- Bagnon bag/slot reversal and manual reversal.
- Rejected pickup halts safely and manual retry recovers.
- 1,000 randomized permutation-planner tests.
- Settings creation, item drop, switch/remove, and Bagnon extra-button registration with mock UI.
- Lua syntax checks for both shipped files; packaged source hashes verified against tested files.

Live Forever login, server permission/locking behavior, end-to-end loot latency, and visual rendering in the installed Bagnon version are not testable offline. No vendor actions are performed. The separate junk seller maintains its own exception list. Specialty/reagent/keyring bags are excluded. There is no promise of instant physical swaps when the client locks items.

