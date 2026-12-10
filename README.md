# ManaMule

A small mage food/water trade helper for WoW Forever.

- **Fills the trade.** When a trade window opens on a mage, ManaMule puts your best conjured
  water and/or food in it, based on the other player's class:

  | Class | Water | Food |
  |---|---|---|
  | Priest | 60 | 20 |
  | Mage, Warlock, Druid, Paladin, Shaman | 40 | 20 |
  | Hunter | 20 | 40 |
  | Warrior, Rogue | 0 | 40 |

  It uses the highest rank first and falls back to lower ranks if you run short.
- **Counts what you give.** Conjured water and food you hand over in a trade that completes
  are counted per player (cancelled trades don't count), saved account-wide.
- **Shows it in tooltips.** Hover a player you've fed: `Fed by you:  120 water, 40 food (7 trades)`.
- `/mule` prints your totals and the 10 players you've fed most.

The trade-partner detection and stack placement follow the approach of the
ForeverConsumables addon, without its bars and widgets.
