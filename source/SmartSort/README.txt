SmartSort 1.2.0 - WoW Forever
/ss opens settings. /ss sort forces a sort. /ss status reports state. /ss stop halts.
Keep and Sell lists remember explicit preferences; dropping an item returns it to its original slot and immediately requests reclassification.
Default order: auction items, vendor junk, empty slots, keep items. Each section groups by item class/subclass and name.
Grey items with a vendor value are junk; tradable equipment, trade goods and recipes default to auction; consumables, quest items, bound gear, saved equipment, bags and miscellaneous items default to keep. Explicit Sell for bound items with a vendor price goes into vendor section. SmartSort never sells anything and does not read or alter your junk seller's rules. IMPORTANT: marking grey loot Keep here does not stop your separate junk seller from selling it; configure that addon's own exception list too.
Automatic placement responds to bag updates and uses a persistent metadata cache plus an in-memory inventory index; only dirty general bags are rescanned. Identical partial stacks are consolidated first. Specialty bags, reagent bags and keyring are excluded for compatibility. Uses Bagnon reverseBags/reverseSlots settings when available; /ss reverse overrides traversal.
The native Bagnon menu layout includes a SmartSort icon via GetExtraButtons; left click sorts, right click opens settings. No labeled bag sections, no changes to Bagnon files.
Combat, cursor, merchant, trade and auction interactions defer moves. Mailbox loot triggers sorting while the mailbox remains open. Character bank sorts independently when open; /ss bank forces bank sorting. No movement between inventory and bank. A rejected move halts rather than retrying indefinitely; /ss sort resumes. An empty middle gap requires available slots. Client/server locking may delay or prohibit automatic moves; live Forever validation required. If metadata is not loaded, conservative placement is reconsidered when the item data arrives. Settings are shared with the previous SmartSort version.

1.2.0: quest items always form the final keep group; repeated item IDs are grouped before variant links. Physical swaps still require client acknowledgement, so a large first sort is visible. Mail sorting is active; bank sorting is separate and only runs while the bank is open. /ss reversebank reverses the bank traversal if needed.
1.2.1: quest API compatibility, quest-start/bind flags and cached tooltip fallback; uses displayed Bagnon slot order when available. /ss inspect prints per-slot diagnostics. New compact sort-arrow toolbar icon.

1.2.2: restores 1.2.0 physical traversal, protects quest API calls, adds inventory toolbar auto-placement checkbox and detailed /ss status and /ss layout diagnostics.

1.2.3: numbered quest items share a family sort key; move verification checks both slot item IDs and counts (and item GUIDs for swaps where available), waits for locks, and replans when links change. /ss move reports failed transaction details. Settings and toolbar unchanged.

1.2.4: bank-only category grouping (junk, storage by item type, quest items, empty slots), bank slot enum discovery, delayed bank initialization and explicit bank button targeting. /ss bankstatus reports bank slot counts and last result. Inventory sorting policy is unchanged.

1.2.5: strict inventory/bank container isolation at discovery, planning and pickup; queued sort scopes finish separately. Native right-click transfers settle before automatic sorting. Existing rules and UI unchanged.

1.2.6: Silent sorting option (default on). Temporarily mutes inventory pickup/drop files only during SmartSort cursor moves; no global sound setting changes. Disable in /ss if the client does not support immediate sound restoration or another sound addon conflicts.

1.2.8: Account-wide settings retained. Discover the current Bagnon inventory/bank frames on each character, including lazy, pooled and alternate frame names. Reattach after open/profile changes, fall back to stock backpack/bank panels when Bagnon is inactive, and avoid sorting from cached character views. Commands and button initialization no longer depend on initial bag metadata.
