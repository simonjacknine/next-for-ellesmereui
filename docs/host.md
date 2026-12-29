# EllesmereUI quest tracker contract

NextEllesmere supplies `tracker:ellesmere` to NextConnectAPI 1.0. Connect handles login, settings, enablement and late loading of `EllesmereUIQuestTracker`. Core owns all protected buttons and actions.

**Client preview** · WoW Forever, Retail. The [manifest](../tools/product.json) pins the tested interface numbers. Verify the host in game before release.

The QuestTracker module lists 120107 and 16001. Enable the custom tracker and check moving and recycled rows on both clients.

## Host reference

Reviewed [EllesmereGaming/EllesmereUI v10.2.3](https://github.com/EllesmereGaming/EllesmereUI/tree/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a) at `c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a`. The [module TOC](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EllesmereUIQuestTracker/EllesmereUIQuestTracker.toc#L1-L7) includes 16001. Other versions need the same API and frame layout.

| Host behavior | Adapter behavior |
| --- | --- |
| [Public row API](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/PLUGINS_API.md#L291-L327) | Probe `EllesmereUI.RegisterQuestTrackerRow`. Register the addon folder name, a callback and a width of 26. Only the Custom Quest Tracker emits quest title slots. |
| [Registration and refresh](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EllesmereUIQuestTracker/EllesmereUIQuestTracker_Custom.lua#L2193-L2209) | A successful registration is permanent. A relay accepts assignments only for the current host and registration. Re-enabling requests a fresh redraw through `RefreshQuestTrackerRows()` when available. Without it, the next host redraw supplies the rows. |
| [Pooled titles](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EllesmereUIQuestTracker/EllesmereUIQuestTracker_Custom.lua#L308-L383) and [slot assignment](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EllesmereUIQuestTracker/EllesmereUIQuestTracker_Custom.lua#L1648-L1669) | Each slot has a stable key within the activation. Recheck the parent title's `kind` and `id` when exposed. Show, hide, resize, position, scale and assignment changes request immediate synchronization. |
| [Scroll area](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EllesmereUIQuestTracker/EllesmereUIQuestTracker_Custom.lua#L2960-L3000) and [objective folds](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EllesmereUIQuestTracker/EllesmereUIQuestTracker_Custom.lua#L1852-L1889) | Follow the title through its scroll child to the viewport. Observe vertical scrolling and the moving fold anchor. An already observed scroll child must remain attached. |
| [Unlock Mode](https://github.com/EllesmereGaming/EllesmereUI/blob/c31cfb9c0ef6f61a4b99bcc5a0878ab799f6d37a/EUI_UnlockMode_Movers.lua#L1900-L1930) | Observe point and scale changes on `EUI_CustomQuestTracker`, including base methods. Native moving or sizing temporarily enables a plugin-owned frame's update script. Release, stop, hide, combat and disable end sampling. |

## Rows and clicks

The adapter preserves the 22-unit compass. In UIParent units its center is `((slotX + offset) * scale, slotY * scale)`, with the ratio of slot to UIParent effective scale. The signed offset defaults to 0 and ranges from −240 to 240. Positive values move the compass right. The slot supplies the strata and level. Core adds the overlay level.

Each read measures viewport bounds once and adds only scroll displacement missing from the measured child position. The whole square must fit vertically in the view and on screen. Up to 32 eligible visible quest rows are returned. The callback supplies no turn-in flag, so the adapter checks `HasTarget(questID, false)`. A click rechecks the live assignment, eligibility, visibility, settings and geometry. Combat invalidates published identities. Assignments received during combat are measured again when Connect resumes.

## Verification

Run `python -m pytest -q tests/test_adapter.py` with pytest and Lupa's Lua 5.1 runtime. During development, isolated upstream registration, row dispatch, scrolling and frame placement functions also ran with simulated frames. The title fields, parent chain and fold anchor are version-specific implementation details.

Before release, check a real Forever client with the Custom Quest Tracker enabled. Drag and resize in Unlock Mode, change UI scale and offset, reverse the scrollbar, fold objectives and zones, then repeat across combat and a plugin toggle. Verify clicks, hover and focus on recycled rows and inspect the taint log. The offline checks cannot establish live frame timing or taint safety.
