# ManaMule

## Game client
- I play WoW Forever. Its client uses the modern 12.x (Midnight) addon API, TOC `## Interface: 16001`
  (the TOC also lists 50504 for other clients).
- Combat-log events are blocked, and some values are "secret": check `issecretvalue` before using them.
- A new file in a TOC needs a full game restart; `/reload` doesn't load it.

## Where things are
- Installed by copying `ManaMule.toc` and `ManaMule.lua` (not `.git`, not this file or the README)
  to `Interface\AddOns\ManaMule` in the game folder.
- `ManaMule.lua` is the whole addon:
  - Trade fill: on `TRADE_SHOW` (mages only) it finds the partner's class from the trade units,
    party/raid, guild roster, friends list or saved records (retrying for ~3 s), then splits conjured
    stacks into the trade with `C_Container.SplitContainerItem` + `ClickTradeButton`. Class amounts
    are `CLASS_RULES` (ForeverConsumables' defaults).
  - Counting: my trade slots are snapshotted on `TRADE_PLAYER_ITEM_CHANGED`/`TRADE_ACCEPT_UPDATE`
    (frozen from the moment I click Trade, via an `AcceptTrade` hook) and saved only on the "Trade complete" `UI_INFO_MESSAGE`.
  - `ManaMuleDB.players[key]`: key is the `Player-...` GUID, or `name:<lowercase name>` when the GUID
    wasn't visible (merged into the GUID record later).
  - Tooltip line via `TooltipDataProcessor`, added immediately (not deferred: player tooltips rebuild
    constantly and a one-frame delay made them flicker; Questie adds nothing to player tooltips).
    Raid-frame hovers first build the tooltip with a secret unit, then rebuild it for `mouseover`;
    for the first build the player is found by the data GUID or the name on line 1.
- No automated tests; changes are verified in game.

## Related
- TooltipCursor and ForeverLedger: my other addons (clone next to this one).
