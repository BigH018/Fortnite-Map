# Fortnite Map — Pillars

A custom Fortnite Creative experience built entirely in **Verse**, Epic's scripting language for UEFN (Unreal Editor for Fortnite). Pillars is a fast-paced, team-based combat mode where players vote on a special middle item, pick their team, and then fight for survival while their loadouts continuously rotate every few seconds.

---

## Gameplay Overview

1. **Vote Phase (10s)** — At the start of each round, all players are shown a UI panel with 3 randomly selected special items. Everyone votes for their preferred middle item. The item with the most votes is spawned in the center of the map.

2. **Team Selection Phase (10s)** — Players choose their team using Class Selectors (Red, Blue, etc.). Any player who doesn't pick a team before the timer ends is automatically assigned to a non-full team and teleported to the correct pillar.

3. **Combat Phase (loops every 6s)** — Players fight from their pillars. Every 6 seconds, each player independently receives a random item from a pool of configured item granters, forcing constant adaptation and preventing stale loadouts.

4. **End Game** — Win conditions are configurable: last team standing, last player alive, or last participant (including bots). When a winner is detected, all winning players are respawned at celebration props, a cinematic plays, and the round ends.

---

## File Structure

```
fortnite code/
├── voting_system.verse           # Item voting UI, vote tracking, and winner spawner
├── random_item_cycle.verse       # Periodic random item grants during combat
├── countdown_hud_system.verse    # Phase-based HUD countdown (Phases 1–3)
├── afk_team_assignment_system.verse  # Auto-assigns AFK players to teams after selection timer
└── end_game_system.verse         # Win detection, victory cinematic, and match end
```

---

## System Breakdown

### `voting_system.verse`

The voting system handles the opening phase of each round.

- Randomly selects **3 items** from the full pool configured on the device.
- Builds a **per-player UI canvas** showing each item with its image (from a `GunImages` asset module) and a vote count.
- Players click a button to cast or change their vote. Vote totals update in real time for all players.
- After the voting timer ends (`TimeToVote`, default 10s), the item with the most votes is declared the winner, all other spawners are disabled, and the winning item's spawner is enabled and activated.
- If no votes were cast, a random fallback is chosen.

**Configurable properties:**
| Property | Description | Default |
|---|---|---|
| `ItemOptions` | Full pool of votable items (each with a name and linked `item_spawner_device`) | — |
| `TimeToVote` | Voting window duration in seconds | `10.0` |
| `InfoHud` | HUD device used to announce the winning item | — |
| `VoteTimer` | Timer device that ends the voting phase | — |

**Supported items:** Boomerang, Gauntlets, Gloves, Grapple, Hammer, JetPack, Minigun, Oni, PlasmaCannon, Raygun, Rocket, Blade

---

### `random_item_cycle.verse`

Powers the core combat gimmick — constantly rotating player loadouts.

- Waits for an `InitialDelay` (default 10s) after game start to allow the vote and team selection phases to complete.
- Then loops forever: picks a **random item granter** independently for each player and calls `GrantItem` every `IntervalBetweenGrants` seconds.
- Different players can receive different item types on the same tick, creating chaotic and varied combat.

**Configurable properties:**
| Property | Description | Default |
|---|---|---|
| `ItemGranters` | Array of `item_granter_device` references (weapons, builds, utility, etc.) | — |
| `InitialDelay` | Seconds to wait before the first grant | `10.0` |
| `IntervalBetweenGrants` | Seconds between each grant cycle | `6.0` |

> **Important:** `IntervalBetweenGrants` should match `Phase3Duration` in `countdown_hud_system` so the HUD countdown stays in sync with actual item drops.

---

### `countdown_hud_system.verse`

A pure presentation layer that drives phase-based messaging on the HUD. It does **not** own any game logic.

**Three phases:**

| Phase | HUD Text | Synced With |
|---|---|---|
| Phase 1 | `"Vote For The Middle Item!... X"` | `voting_system.TimeToVote` |
| Phase 2 | `"Pick Your Team!... X"` | Team selection timer / `afk_team_assignment_system` |
| Phase 3 | `"Next Item In!... X"` (loops) | `random_item_cycle.IntervalBetweenGrants` |

- Uses a single reusable `hud_message_device` so text position is configured once in the editor.
- Phase 3 loops indefinitely until the match ends.

**Configurable properties:**
| Property | Description | Default |
|---|---|---|
| `PhaseHud` | The HUD device used for all phase messages | — |
| `Phase1Duration` | Voting phase length (seconds) | `10` |
| `Phase2Duration` | Team selection phase length (seconds) | `10` |
| `Phase3Duration` | Combat item cycle length (seconds) | `6` |

---

### `afk_team_assignment_system.verse`

Automatically handles players who fail to pick a team before the selection timer ends.

- Subscribes to both `SuccessEvent` and `FailureEvent` of the team selection timer to ensure it always fires.
- After the timer ends, identifies all players still on **holding teams** (teams 1 and 2 by default — the lobby/waiting teams).
- Iterates through the configured **active teams** (3–10 by default) and assigns each AFK player to the first team with available capacity.
- Teleports the assigned player to the corresponding team teleporter.

**Configurable properties:**
| Property | Description | Default |
|---|---|---|
| `SelectionTimer` | The `timer_device` that ends team selection | — |
| `HoldingTeamIndices` | Team indices considered "AFK" (lobby teams) | `[1, 2]` |
| `ActiveTeamIndices` | Playable team indices to assign AFK players to | `[3..10]` |
| `ActiveTeamTeleporters` | Teleporters corresponding to each active team (index-aligned) | — |
| `TeamCapacity` | Max players per active team | `2` |

---

### `end_game_system.verse`

Monitors the match for a win condition and triggers the end-game sequence.

- Waits for a `PreGameDelay` (default 22s = 10s vote + 10s team select + 2s buffer) before checking for a winner.
- Polls 5 times per second for the configured win condition.

**Three win condition modes (select one):**

| Mode | Trigger |
|---|---|
| `CheckTeams` | Last team standing among `TeamsUsedInGame` |
| `CheckOnePlayerLeft` | Last player alive |
| `CheckNPC` | Last participant (player or bot) alive |

**End-game sequence:**
1. If a DBNO device is set, force-revives any downed winners so they don't appear prone in the cinematic.
2. Respawns all winning agents at the configured `TeleportTeamProps` (shuffled for variety), or at `TeleportProp` for solo wins.
3. Puts all winning agents in stasis with emotes enabled for the victory dance.
4. Plays the `EndGameAnimation` cinematic sequence.
5. Waits `CinematicDuration` seconds, then calls `EndGameDevice.Activate()` to end the round.

**Configurable properties:**
| Property | Description | Default |
|---|---|---|
| `EndGameAnimation` | `cinematic_sequence_device` for the victory scene | — |
| `EndGameDevice` | `end_game_device` that closes the match | — |
| `TeleportProp` | Single prop target for solo winners / NPC mode | — |
| `TeleportTeamProps` | Array of props for team winners (one per player) | — |
| `CinematicDuration` | Seconds to show the cinematic before ending | `5.0` |
| `PreGameDelay` | Seconds to wait before win checks begin | `22.0` |
| `DBNODevice` | Optional DBNO device to revive downed winners | — |
| `CheckTeams` | Enable last-team-standing mode | `false` |
| `CheckOnePlayerLeft` | Enable last-player-alive mode | `false` |
| `CheckNPC` | Enable last-participant mode | `false` |
| `TeamsUsedInGame` | 1-based team indices active in combat | — |

---

## Phase Timing Reference

```
 t=0s        t=10s       t=20s         t=26s     t=32s ...
  |---Phase1---|---Phase2---|---Phase3----|---Phase3----|
  Vote        Team         Item Grant    Item Grant ...
  (10s)       (10s)        (6s loop)
```

All durations should be kept in sync across the four systems:

```
Phase1Duration (HUD)      == TimeToVote (voting_system)
Phase2Duration (HUD)      == SelectionTimer duration == AFK assignment window
Phase3Duration (HUD)      == IntervalBetweenGrants (random_item_cycle)
PreGameDelay (end_game)   == Phase1Duration + Phase2Duration + 2s buffer
InitialDelay (item_cycle) == Phase1Duration + Phase2Duration
```

---

## Setup Checklist

- [ ] Place all `.verse` files in your UEFN project's Verse folder and compile.
- [ ] Wire up all `@editable` device references in the UEFN editor for each script.
- [ ] Ensure `GunImages` asset module is present and contains all referenced textures.
- [ ] Set `Phase3Duration` == `IntervalBetweenGrants` == `InitialDelay - Phase1Duration - Phase2Duration` so timers align.
- [ ] Configure `TeamsUsedInGame` in `end_game_system` to match your actual combat team indices.
- [ ] Match `HoldingTeamIndices` in `afk_team_assignment_system` to your lobby/waiting team numbers.
- [ ] Add one `TeleportTeamProps` prop per expected winning team member for the victory cinematic.
- [ ] Select exactly **one** of `CheckTeams`, `CheckOnePlayerLeft`, or `CheckNPC` in `end_game_data`.

---

## Tech Stack

- **Language:** Verse (UEFN)
- **Platform:** Fortnite Creative / Unreal Editor for Fortnite (UEFN)
- **Tested on:** Fortnite Creative 2.0

---

## License

This project is open source. Feel free to use, modify, and build on it for your own Fortnite Creative maps.
