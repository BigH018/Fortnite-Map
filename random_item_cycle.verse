using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /Verse.org/Random }

# ------------------------------------------------------------------------------
# RANDOM ITEM CYCLE
#
# ROLE IN "PILLARS":
# - Powers the core combat gimmick: every X seconds, each player receives a
#   new item/grant from one of several configured item granters.
# - This forces players to constantly adapt and prevents static loadouts.
#
# INTERACTIONS:
# - Phase 3 of `countdown_hud_system` ("Next Item In!...") is expected to use
#   the same seconds value as IntervalBetweenGrants so the HUD countdown stays
#   perfectly in sync with item drops.
# - Item granters should be configured to give weapons, builds, or utility,
#   matching the design of the Pillars experience.
# ------------------------------------------------------------------------------

random_item_cycle := class(creative_device):

    # A set of item granters that we will randomly choose from whenever we
    # give items to players. These can represent e.g.:
    # - GunsGranterA
    # - GunsGranterB
    # - BuildsGranter
    #
    # The script assumes at least one entry; if empty, nothing happens.
    @editable
    ItemGranters : []item_granter_device = array{}

    # Delay before starting the random item loop.
    # This gives time for:
    # - Item voting (Phase 1)
    # - Team selection (Phase 2)
    # - Teleporting players to pillars
    #
    # so nobody gets combat items while still in the staging area.
    @editable
    InitialDelay : float = 10.0

    # Time between item grants. Should normally match Phase3Duration in
    # `countdown_hud_system` so that:
    #   "Next Item In!... X"
    # aligns with this actual grant interval.
    @editable
    IntervalBetweenGrants : float = 6.0

    OnBegin<override>()<suspends>:void =
        # Wait for voting and team selection to complete, as well as any
        # teleports to initial pillar positions.
        Sleep(InitialDelay)

        # Once combat is live, repeatedly grant random items to everyone.
        loop:
            GrantRandomToAllPlayers()
            Sleep(IntervalBetweenGrants)


    # Picks a random item granter for each player and grants items.
    # Every player makes an independent random roll, so different players
    # may receive different types of items at the same time.
    GrantRandomToAllPlayers()<suspends>:void =
        ItemCount := ItemGranters.Length
        if(ItemCount = 0):
            # If no granters are configured, gracefully do nothing.
            return

        LastIndex := ItemCount - 1

        # For every player currently in the playspace, pick a random granter
        # and call GrantItem on it.
        for(Ag : GetPlayspace().GetPlayers()):
            RandomIndex := GetRandomInt(0, LastIndex)
            if(ChosenGranter := ItemGranters[RandomIndex]):
                ChosenGranter.GrantItem(Ag)