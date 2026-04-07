using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/FortPlayerUtilities }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/Diagnostics }

# ------------------------------------------------------------------------------
# END GAME SYSTEM
#
# ROLE IN "PILLARS":
# - Continuously monitors the state of players/teams/participants to determine
#   when a win condition has been met (Last Team Standing, last player, etc.).
# - When a winner is detected:
#     1) Respawns and teleports all winning players into a pre-authored
#        cinematic pose area.
#     2) Freezes them in stasis but allows emotes for a victory dance.
#     3) Plays a cinematic sequence device.
#     4) Triggers the end_game_device to actually end the round.
#
# SPECIAL BEHAVIOR FOR PILLARS:
# - Even if a winning teammate was downed or fully eliminated immediately
#   before the end of the round, we still want them to appear in the end
#   cinematic. To achieve that, we:
#     - Respawn all agents on the winning team at the victory props.
#     - Then put their new fort_character in stasis.
#
# INTERACTIONS:
# - With combat systems: runs in parallel with `random_item_cycle` and other
#   match logic; does not interfere until the win condition is met.
# - With team systems:
#     - Respects the TeamsUsedInGame configured in `EndGameData`.
#     - Works correctly with AFK auto-assignment and device-based class
#       selection because it uses the team collection at runtime.
# ------------------------------------------------------------------------------

end_game_data := class<concrete>:
    # Cinematic sequence played once the winning player/team is determined.
    @editable
    EndGameAnimation : cinematic_sequence_device = cinematic_sequence_device{}

    # The device that will end the match (e.g., back to lobby).
    @editable
    EndGameDevice : end_game_device = end_game_device{}

    # Single-prop teleport target used when:
    # - There is only one winner (last player alive).
    # - Using the "CheckNPC" mode.
    @editable
    TeleportProp : creative_prop = creative_prop{}

    # Multiple teleport props used when a TEAM wins.
    # Each winning agent is teleported/respawned to one of these positions.
    @editable
    TeleportTeamProps : []creative_prop = array{}

    # How long to keep the cinematic running before calling EndGameDevice.
    @editable
    CinematicDuration : float = 5.0

    # How long after the game starts before win checks begin.
    # For Pillars this defaults to 22s (10s vote + 10s team select + 2s AFK buffer).
    @editable
    PreGameDelay : float = 22.0

    # Optional Down But Not Out device; if set, winners will be fully revived
    # before being posed for the end-game cinematic so they are not stuck
    # in the DBNO state.
    @editable
    DBNODevice : ?down_but_not_out_device = false

    # Which win-condition mode is active in this instance:
    # - CheckTeams         → last team alive among TeamsUsedInGame
    # - CheckOnePlayerLeft → last player alive
    # - CheckNPC           → last participant (player OR bot) alive
    @editable
    CheckTeams : logic = false
    @editable
    CheckOnePlayerLeft : logic = false
    @editable
    CheckNPC : logic = false    

    # Numeric team indices (1-based) that are actually used as combat teams
    # in this experience (e.g. [3,4] for a 2-team LTS).
    @editable
    TeamsUsedInGame : []type {X:int where 1 <= X, X <= 100} = array{}

    
end_game_system := class(creative_device):

    @editable
    EndGameData : end_game_data = end_game_data{}

    # Cached list of "combat teams" resolved from numeric indices into actual
    # `team` objects at runtime. This lets us cleanly filter out unused teams.
    var TeamUsedInGame : []team = array{}

    
    OnBegin<override>()<suspends>:void=
        # Resolve numeric team indices into concrete `team` objects so that
        # subsequent checks don't need to search all teams every tick.
        AllTeams := GetPlayspace().GetTeamCollection().GetTeams()
        for(TeamIdx : EndGameData.TeamsUsedInGame):
            if(Team := AllTeams[TeamIdx - 1]):
                set TeamUsedInGame += array{Team}

        # Start monitoring players/teams in the background.
        spawn. CheckForPlayers()


    # Main win-condition loop.
    # - Sleeps briefly, then checks whichever mode is enabled.
    # - When a winning agent/team is found, calls EndGame and stops.
    CheckForPlayers()<suspends>:void=
        # Initial delay to allow the entire pre-game flow to finish:
        # 10s vote + 10s team select + 2s AFK assignment buffer.
        Sleep(EndGameData.PreGameDelay)

        loop:
            # Frequency of win checks (5 times per second).
            Sleep(1.0/5.0)
            AllPlayers := GetPlayspace().GetPlayers()

            if(EndGameData.CheckTeams = true):
                # TEAM-BASED WIN CONDITION
                TeamCollection := GetPlayspace().GetTeamCollection()
                AliveTeams := TeamUsedInGame.GetAliveTeams()

                # When exactly one team remains alive, we have a winner.
                if(AliveTeams.Length = 1):
                    # Try to use the first alive agent on the winning team
                    # as the "instigator" for EndGame (for device activation).
                    if(Agents := TeamCollection.GetAgents[AliveTeams[0]], Agent := Agents[0]):
                        spawn. EndGame(Agent)
                        break

                    # Fallback: if somehow no agents remain on that team,
                    # use the first player in the playspace to trigger EndGame.
                    else if(Agent := AllPlayers[0]):
                        spawn. EndGame(Agent)
                        break

            else if(EndGameData.CheckOnePlayerLeft = true):
                # LAST PLAYER STANDING WIN CONDITION
                AlivePlayers := AllPlayers.GetAlivePlayers()

                if(AlivePlayers.Length <= 1):
                    if(Agent := AlivePlayers[0]):
                        spawn. EndGame(Agent)
                        break

                    else if(Agent := AllPlayers[0]):
                        spawn. EndGame(Agent)
                        break

            else if(EndGameData.CheckNPC = true):
                # LAST PARTICIPANT (PLAYER OR BOT) WIN CONDITION
                AllParticipants := GetPlayspace().GetParticipants()
                AliveAgents := AllParticipants.GetAliveAgents()

                if(AliveAgents.Length <= 1):
                    if(Agent := AliveAgents[0]):
                        spawn. EndGame(Agent)
                        break

                    else if(Agent := AllParticipants[0]):
                        spawn. EndGame(Agent)
                        break


    # Executes the actual end-game sequence:
    # - For team wins: respawns and arranges all winning agents on props.
    # - For solo wins: respawns and poses the winning agent.
    # - For NPC-based wins: teleports winner to a prop as-is.
    # - Plays cinematic, waits, then triggers EndGameDevice.
    EndGame(Agent:agent)<suspends>:void=
        if(EndGameData.CheckTeams = true):
            TeamCollection := GetPlayspace().GetTeamCollection()
            AliveTeams := TeamUsedInGame.GetAliveTeams()

            # Grab all agents on the last remaining alive team (if any).
            if(AliveTeams.Length > 0):
                if(Agents := TeamCollection.GetAgents[AliveTeams[0]]):

                    # If a DBNO device is configured, force-revive any winners
                    # who are still in the Down But Not Out state so they stand
                    # normally in the cinematic instead of remaining downed.
                    if(DBNO := EndGameData.DBNODevice?):
                        for(WinningAgent : Agents):
                            if(FC := WinningAgent.GetFortCharacter[]):
                                if(FC.IsDownButNotOut[]):
                                    DBNO.Revive(WinningAgent)

                    # Special Pillars behavior:
                    # respawn ALL of them at the celebration props, so even
                    # eliminated/downed teammates are present in the victory shot.
                    Agents.RespawnAndPoseAtProps(EndGameData.TeleportTeamProps)

        else if(EndGameData.CheckOnePlayerLeft = true):
            # Ensure the solo winner is not left in a DBNO state.
            if(DBNO := EndGameData.DBNODevice?):
                if(FC := Agent.GetFortCharacter[]):
                    if(FC.IsDownButNotOut[]):
                        DBNO.Revive(Agent)

            # Respawn solo winner at the single TeleportProp.
            Agent.RespawnAndPoseAtProp(EndGameData.TeleportProp)

        else if(EndGameData.CheckNPC = true):
            # If the winning agent is a player that happens to be in DBNO,
            # revive them before teleporting so they don't remain downed.
            if(DBNO := EndGameData.DBNODevice?):
                if(FC := Agent.GetFortCharacter[]):
                    if(FC.IsDownButNotOut[]):
                        DBNO.Revive(Agent)

            # For NPC or generic agent wins, we don't force a respawn, just
            # teleport to the celebration prop and stasis them.
            Agent.TeleportAgent(EndGameData.TeleportProp)

        # Play the cinematic, wait, then end the match.
        EndGameData.EndGameAnimation.Play()
        Sleep(EndGameData.CinematicDuration)
        EndGameData.EndGameDevice.Activate(Agent)


    # --------------------------------------------------------------------------
    # UTILITY HELPERS
    # --------------------------------------------------------------------------

    # Utility: filter only players whose fort_character is active (alive).
    (Players:[]player).GetAlivePlayers()<transacts>:[]player=
        var AlivePlayers : []player = array{}
        for(Player : Players, FC := Player.GetFortCharacter[]):
            if(FC.IsActive[]):
                set AlivePlayers += array{Player}

        return AlivePlayers
    

    # Utility: filter only agents whose fort_character is active.
    (Agents:[]agent).GetAliveAgents()<transacts>:[]agent=
        var AliveAgents : []agent = array{}
        for(Agent : Agents, FC := Agent.GetFortCharacter[]):
            if(FC.IsActive[]):
                set AliveAgents += array{Agent}

        return AliveAgents
        

    # Utility: out of a list of teams, return only teams that currently have
    # at least one alive agent. Used for CheckTeams mode.
    (Teams:[]team).GetAliveTeams():[]team=
        var AliveTeams : []team = array{}
        TeamCollection := GetPlayspace().GetTeamCollection()

        for(Team : Teams):
            if:
                TeamAgents := TeamCollection.GetAgents[Team]
                AliveAgents := TeamAgents.GetAliveAgents()
                AliveAgents.Length > 0
            then:
                set AliveTeams += array{Team}

        return AliveTeams


    # Teleports a single agent to a creative_prop and then stasises them with
    # emotes allowed. Used for non-respawn flows (e.g. NPC wins).
    (Agent:agent).TeleportAgent(Prop:creative_prop)<suspends>:void=
        if:
            Idx := GetPlayspace().GetPlayers().Find[Agent]
            FC := Agent.GetFortCharacter[]
            PropTransform := Prop.GetTransform()
            FC.TeleportTo[PropTransform.Translation, PropTransform.Rotation]
        then:
            # Small delay to ensure the teleport has fully resolved
            Sleep(0.1)
            FC.PutInStasis(stasis_args{AllowEmotes:=true, AllowFalling:=true})


    # Teleports an entire list of agents to a list of props, pairing them
    # one-to-one in random order for variety. Kept for completeness, though
    # we primarily use RespawnAndPoseAtProps for Pillars.
    (Agents:[]agent).TeleportAgents(Props:[]creative_prop):void=
        var NewProps : []creative_prop = Shuffle(Props)

        for(Idx := 0..Agents.Length - 1):
            if:
                Agent := Agents[Idx]
                Prop := NewProps[Idx]
            then:
                spawn. Agent.TeleportAgent(Prop)


    # Respawn a single agent at the specified prop and then put them in
    # stasis with emotes enabled. This guarantees they appear in the victory
    # cinematic regardless of their previous state (alive, downed, eliminated).
    (Agent:agent).RespawnAndPoseAtProp(Prop:creative_prop)<suspends>:void=
        PropTransform := Prop.GetTransform()

        # Respawn from Fortnite Player Utilities at the prop's location.
        Agent.Respawn(PropTransform.Translation, PropTransform.Rotation)

        Sleep(0.1)

        if(FC := Agent.GetFortCharacter[]):
            FC.PutInStasis(stasis_args{AllowEmotes:=true, AllowFalling:=true})


    # Respawn and pose multiple agents across a list of props. The props are
    # shuffled to add variety to the victory lineup, then agents are assigned
    # in order.
    (Agents:[]agent).RespawnAndPoseAtProps(Props:[]creative_prop):void=
        var NewProps : []creative_prop = Shuffle(Props)

        for(Idx := 0..Agents.Length - 1):
            if:
                Agent := Agents[Idx]
                Prop := NewProps[Idx]
            then:
                spawn. Agent.RespawnAndPoseAtProp(Prop)
