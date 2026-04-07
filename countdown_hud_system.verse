using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# ------------------------------------------------------------------------------
# COUNTDOWN HUD SYSTEM
#
# ROLE IN "PILLARS":
# - Drives the global phase-based HUD messaging:
#     Phase 1: "Vote For The Middle Item!..."  (item voting window)
#     Phase 2: "Pick Your Team!..."            (team selection window)
#     Phase 3: "Next Item In!..."              (repeats during combat)
#
# - This is purely PRESENTATION; it doesn't own game rules. The actual logic
#   for item voting, team picking, random item grants, and win conditions lives
#   in other Verse scripts:
#     - `voting_system.verse`        → item voting & winner spawner
#     - `afk_team_assignment_system` → auto team assignment for AFK players
#     - `random_item_cycle.verse`    → periodic item grants
#     - `end_game_system.verse`      → win detection & cinematic
#
# - However, designers are expected to keep the phase durations in sync with
#   the functional systems:
#     Phase1Duration ~ TimeToVote (voting_system)
#     Phase2Duration ~ team-selection timer (and AFK assignment SelectionTimer)
#     Phase3Duration ~ IntervalBetweenGrants (random_item_cycle)
# ------------------------------------------------------------------------------

# Local helper for THIS script only (no conflict with other files)
# Used to convert a string into a localized `message` type for the HUD.
CD_StringToMessage<localizes>(Str:string):message = "{Str}"

countdown_hud_system := class(creative_device):

    # Single HUD device reused across all phases.
    # This allows us to control where the text is drawn just once in the editor
    # (e.g. top-center of the screen) and then update the message text here.
    @editable
    PhaseHud : hud_message_device = hud_message_device{}

    # Duration of Phase 1 – the item voting window.
    # This is when the `voting_system` shows its custom UI canvas and players
    # vote on the "middle item" / special option.
    @editable
    Phase1Duration : int = 10      # "Vote For The Middle Item!..."

    # Duration of Phase 2 – the team selection window.
    # While this phase runs:
    # - Players use Class Selectors to choose Red/Blue/etc (teams 3–10).
    # - `afk_team_assignment_system` is waiting for the same timer to end so
    #   it can move AFK players onto teams.
    @editable
    Phase2Duration : int = 10      # "Pick Your Team!..."

    # Duration of Phase 3 – the interval between random item grants.
    # This phase loops forever until the match ends. It should match the
    # IntervalBetweenGrants in `random_item_cycle` to keep UI in sync with
    # actual item-grant timing.
    @editable
    Phase3Duration : int = 6       # "Next Item In!..."

    OnBegin<override>()<suspends>:void =
        # RunPhases is spawned as its own task so this device doesn't block
        # other scripts at game start.
        spawn:
            RunPhases()


    # Drives the global phase sequencing.
    # The actual match logic doesn't depend on this, but players rely on it
    # as the visual indicator of which "stage" of Pillars they're in.
    RunPhases()<suspends>:void =
        # Phase 1 – item voting
        Countdown(Phase1Duration, "Vote For The Middle Item!...")

        # Phase 2 – team selection
        Countdown(Phase2Duration, "Pick Your Team!...")

        # Phase 3 – combat loop, synced with random item cycle
        loop:
            Countdown(Phase3Duration, "Next Item In!...")


    # Generic countdown routine used by all phases.
    # - Duration: total seconds to count down from.
    # - Label: a static prefix describing the current phase.
    #
    # Results in HUD messages like:
    #   "Vote For The Middle Item!... 10"
    #   "Pick Your Team!... 3"
    #   "Next Item In!... 1"
    Countdown(Duration:int, Label:string)<suspends>:void =
        var t : int = Duration

        loop:
            if(t < 0):
                # Safety exit, though t should never go below 0 in normal use.
                break

            if(t = 0):
                # Show the final "0" but DO NOT sleep after it.
                # This ensures the phase boundary feels sharp and doesn't
                # add a phantom extra second.
                MsgTextZero := "{Label} 0"
                PhaseHud.SetText(CD_StringToMessage(MsgTextZero))
                PhaseHud.Show()
                break

            # Show current value (e.g. "Pick Your Team!... 7")
            MsgText := "{Label} {t}"
            PhaseHud.SetText(CD_StringToMessage(MsgText))
            PhaseHud.Show()

            # One-second tick between updates
            Sleep(1.0)
            set t -= 1