using { /Fortnite.com/Devices }
using { /Fortnite.com/Teams }
using { /Verse.org/Simulation }

afk_team_assignment_system := class(creative_device):

    # The timer that represents your 10-second "Pick Your Team" window.
    # This should be the same timer that ends team selection.
    @editable
    SelectionTimer : timer_device = timer_device{}

    # Teams that represent "holding" / global teams (AFK if still here when timer ends).
    @editable
    HoldingTeamIndices : []type {X:int where 1 <= X, X <= 100} = array{1, 2}

    # Actual playable teams. We'll try to assign AFK players to these.
    @editable
    ActiveTeamIndices : []type {X:int where 1 <= X, X <= 100} = array{3, 4, 5, 6, 7, 8, 9, 10}

    # Teleporter devices corresponding to ActiveTeamIndices.
    # Example:
    #   ActiveTeamIndices        = [3,4,5,6,7,8,9,10]
    #   ActiveTeamTeleporters[0] = teleporter for Team 3 (Red)
    #   ActiveTeamTeleporters[1] = teleporter for Team 4 (Blue)
    @editable
    ActiveTeamTeleporters : []teleporter_device = array{}

    # Maximum players per active team.
    @editable
    TeamCapacity : int = 2

    # Ensure we only run once per round.
    var AssignmentDone : logic = false


    OnBegin<override>()<suspends>:void =
        SelectionTimer.SuccessEvent.Subscribe(OnSelectionTimerEnded)
        SelectionTimer.FailureEvent.Subscribe(OnSelectionTimerEnded)


    OnSelectionTimerEnded(MaybeInstigator:?agent):void =
        if(AssignmentDone = false):
            set AssignmentDone = true
            spawn:
                AssignAfkPlayers()


    AssignAfkPlayers()<suspends>:void =
        TeamCollection := GetPlayspace().GetTeamCollection()
        Teams := TeamCollection.GetTeams()
        AllPlayers := GetPlayspace().GetPlayers()

        var AfkPlayers : []player = array{}

        # 1) Find all players who are still on any "holding" team
        for(Player : AllPlayers):
            if(PlayerTeam := TeamCollection.GetTeam[Player]):
                var MaybeIndex : ?int = false

                # Work out this player's team index (1-based) from Teams[]
                for(Idx := 0..Teams.Length - 1):
                    if(Teams[Idx] = PlayerTeam):
                        set MaybeIndex = option{Idx + 1}

                if(TeamIndex := MaybeIndex?):
                    for(HoldingIdx : HoldingTeamIndices):
                        if(TeamIndex = HoldingIdx):
                            set AfkPlayers += array{Player}

        if(AfkPlayers.Length = 0):
            return

        # 2) For each AFK player, find a non-full team in ActiveTeamIndices and move them
        for(AfkPlayer : AfkPlayers):
            AssignPlayerToTeam(AfkPlayer, Teams, TeamCollection)


    AssignPlayerToTeam(AfkPlayer:player, Teams:[]team, TeamCollection:fort_team_collection):void =
        # Iterate through active teams in the configured order (3 → 10 by default)
        for(TeamIdx : ActiveTeamIndices):
            if(TeamIdx >= 1 and TeamIdx <= Teams.Length):
                if(Team := Teams[TeamIdx - 1]):
                    if(TeamAgents := TeamCollection.GetAgents[Team]):
                        var PlayerCount : int = 0

                        # Count only players (ignore NPC agents if any)
                        for(TeamAgent : TeamAgents):
                            if(TeamPlayer := player[TeamAgent]):
                                set PlayerCount += 1

                        # If this team has free slots, move the AFK player here
                        if(PlayerCount < TeamCapacity):
                            if(TeamCollection.AddToTeam[AfkPlayer, Team]):
                                TeleportPlayerToTeamTeleporter(AfkPlayer, TeamIdx)
                                return


    TeleportPlayerToTeamTeleporter(Player:player, TeamIndex:int):void =
        var MaybeTeleporter : ?teleporter_device = false

        for(Idx := 0..ActiveTeamIndices.Length - 1):
            if(ActiveTeamIndices[Idx] = TeamIndex and Idx < ActiveTeamTeleporters.Length):
                if(Tp := ActiveTeamTeleporters[Idx]):
                    set MaybeTeleporter = option{Tp}

        if(Teleporter := MaybeTeleporter?):
            Teleporter.Teleport(Player)