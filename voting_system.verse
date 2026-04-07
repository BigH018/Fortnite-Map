using { /Fortnite.com/Devices }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /Verse.org/Colors/NamedColors }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { /Verse.org/Assets }
using { GunImages }
# ------------------------------------------------------------------------------
# VOTING SYSTEM (MIDDLE ITEM VOTE)
#
# ROLE IN "PILLARS":
# - Runs at the start of each round to let players vote on a special middle item.
# - Builds a voting UI per player, tracks selections, and spawns only the winning item.
#
# RELATIONSHIPS:
# - Phase 1 in countdown_hud_system shows the matching "Vote For The Middle Item!..." HUD text.
# - The winning spawner influences how combat plays out alongside random_item_cycle.
# - Independent of end_game_system, but shapes the opening loadouts and pacing.
# ------------------------------------------------------------------------------

M_StringToMessage<localizes>(String:string):message = "{String}"

# ---------- Per-player data ----------
# Per-agent state for the voting phase (current vote choice and its UI canvas).
item_voting_agent_data := class:
    var CurrentVote : string = ""
    var VotingUI : canvas = canvas{}



# ---------- Item option data ----------
# Represents a single candidate item in the vote and its associated spawner / UI state.
item_data := class<concrete>:
    @editable
    ItemName : string = ""

    # link each option to an Item Spawner in the world
    @editable
    ItemSpawner : item_spawner_device = item_spawner_device{}

    var CurrentVotes : int = 0
    var CurrentVotesText : [agent]text_block = map{}
    var MaybeMainDevice : ?item_voter_system = false

    OnVoteButtonClicked(WM:widget_message):void =
        if(MainDevice := MaybeMainDevice?, AgentDataMap := MainDevice.AgentDataMap[WM.Player]):
            # Remove previous vote if there was one
            if(AgentDataMap.CurrentVote <> ""):
                for(Option : MainDevice.ItemOptionsForThisVote):
                    if(Option.ItemName = AgentDataMap.CurrentVote):
                        set Option.CurrentVotes -= 1

            # Add new vote for this option
            set AgentDataMap.CurrentVote = ItemName
            set CurrentVotes += 1
            MainDevice.UpdateVotesForAllPlayers()



# ---------- Main item voter device ----------
# Coordinates the overall voting flow, timer, per-player UIs, and final winning item.
item_voter_system := class(creative_device):

    @editable
    ItemOptions : []item_data = array{}      # All possible items

    @editable
    TimeToVote : float = 10.0               # 10-second voting window

    # HUD message used to show the final winning item
    @editable
    InfoHud : hud_message_device = hud_message_device{}

    # Timer Device 3 – 10 second voting window
    @editable
    VoteTimer : timer_device = timer_device{}

    var ItemOptionsForThisVote : []item_data = array{}
    var AgentDataMap : [agent]item_voting_agent_data = map{}

    # simple int flag instead of logic/not
    var TimerSubscribed : int = 0


    OnBegin<override>()<suspends>:void =
        # Ensure each player has data
        for(AllAgents : GetPlayspace().GetPlayers(), Player := player[AllAgents]):
            OnPlayerJoined(Player)

        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)

        # Hook each item back to this device, reset votes, and disable all spawners
        for(Option : ItemOptions):
            set Option.MaybeMainDevice = option{Self}
            set Option.CurrentVotes = 0
            Option.ItemSpawner.Disable()

        # Pick 3 random distinct options from all available items
        var Shuffled : []item_data = Shuffle(ItemOptions)
        set ItemOptionsForThisVote = array{}

        var Choices : int = 3
        if(Shuffled.Length < Choices):
            set Choices = Shuffled.Length

        for(i := 0..Choices - 1):
            if(Opt := Shuffled[i]):
                set ItemOptionsForThisVote = ItemOptionsForThisVote + array{Opt}

        # Subscribe to the vote timer only once
        if(TimerSubscribed = 0):
            VoteTimer.SuccessEvent.Subscribe(OnTimeEnd)
            set TimerSubscribed = 1

        # Show UI to all players immediately
        for(Player : GetPlayspace().GetPlayers()):
            InitUI(Player)

        # Start the 10 second voting timer right away
        VoteTimer.Reset()
        VoteTimer.SetActiveDuration(TimeToVote * 1.0)
        VoteTimer.Start()


    OnPlayerJoined(Agent:agent):void =
        if:
            not AgentDataMap[Agent]
            set AgentDataMap[Agent] = item_voting_agent_data{}


    OnTimeEnd(MaybeAgent:?agent):void =
        WinningItem := GetWinningItem()


        # Show winner on HUD
        InfoHud.SetText(M_StringToMessage("WINNING ITEM\n{WinningItem.ItemName}"))
        InfoHud.Show()

        # Remove UI for everyone
        for(Player : GetPlayspace().GetPlayers()):
            RemoveUI(Player)

        # Disable all spawners first (so only one is active)
        for(Option : ItemOptions):
            Option.ItemSpawner.Disable()

        # Enable + spawn the winning item's spawner
        WinningItem.ItemSpawner.Enable()
        WinningItem.ItemSpawner.SpawnItem()

        # Timer 2 / rest of your game flow is handled by devices, not here.


    GetWinningItem()<transacts>:item_data =
        var WinningData : item_data = item_data{}

        # Find highest vote count
        for(Option : ItemOptionsForThisVote):
            if(Option.CurrentVotes >= WinningData.CurrentVotes):
                set WinningData = Option

        # If no one voted / names empty, pick random
        if(WinningData.ItemName = ""):
            if(NewWinning := Shuffle(ItemOptionsForThisVote)[0]):
                set WinningData = NewWinning

        return WinningData


    UpdateVotesForAllPlayers():void =
        for(Player : GetPlayspace().GetPlayers()):
            for(Option : ItemOptions):
                if(TextVote := Option.CurrentVotesText[Player]):
                    TextVote.SetText(M_StringToMessage("{Option.CurrentVotes}"))


    RemoveUI(Agent:agent):void =
        if:
            Player := player[Agent]
            PlayerUI := GetPlayerUI[Player]
            Widget := AgentDataMap[Player].VotingUI
        then:
            PlayerUI.RemoveWidget(Widget)
            Widget.SetVisibility(widget_visibility.Hidden)


    OnExitClicked(WM:widget_message):void =
        RemoveUI(WM.Player)


    InitUI(Agent:agent):void =
        var MainStackBox : stack_box = stack_box{Orientation := orientation.Horizontal}
        var ItemVoteStackBox : stack_box = stack_box{Orientation := orientation.Horizontal}

        var ExitButton : button_quiet = button_quiet{DefaultText := M_StringToMessage("EXIT")}
        ExitButton.OnClick().Subscribe(OnExitClicked)

        MainStackBox.AddWidget(stack_box_slot{
            Widget := ItemVoteStackBox
            HorizontalAlignment := horizontal_alignment.Center
            VerticalAlignment := vertical_alignment.Center
        })

        for(Option : ItemOptionsForThisVote):
            var VoteOverlay : overlay = overlay{}
            var VoteBackground : color_block =
                color_block{
                    DefaultColor := Black
                    DefaultOpacity := 0.4
                }

            var CurrentVotesText : text_block =
                text_block{
                    DefaultText := M_StringToMessage("{Option.CurrentVotes}")
                    DefaultTextColor := White
                }

            var VoteStackBox : stack_box = stack_box{Orientation := orientation.Vertical}

            if(set Option.CurrentVotesText[Agent] = CurrentVotesText){}

            var ItemBlock : widget = GetItemWidget(Option)

            var VoteButton : button_quiet =
                button_quiet{
                    DefaultText := M_StringToMessage("{Option.ItemName}")
                }

            VoteButton.OnClick().Subscribe(Option.OnVoteButtonClicked)

            VoteStackBox.AddWidget(stack_box_slot{
                Widget := ItemBlock
                HorizontalAlignment := horizontal_alignment.Fill
                VerticalAlignment := vertical_alignment.Fill
            })
            VoteStackBox.AddWidget(stack_box_slot{
                Widget := VoteButton
                HorizontalAlignment := horizontal_alignment.Center
                VerticalAlignment := vertical_alignment.Top
                Padding := margin{Left := 0.0, Top := 30.0, Right := 0.0, Bottom := 0.0}
            })

            VoteOverlay.AddWidget(overlay_slot{
                Widget := VoteBackground
                HorizontalAlignment := horizontal_alignment.Fill
                VerticalAlignment := vertical_alignment.Fill
                Padding := margin{Left := -20.0, Top := -20.0, Right := -20.0, Bottom := -20.0}
            })
            VoteOverlay.AddWidget(overlay_slot{
                Widget := VoteStackBox
                HorizontalAlignment := horizontal_alignment.Fill
                VerticalAlignment := vertical_alignment.Fill
            })
            VoteOverlay.AddWidget(overlay_slot{
                Widget := CurrentVotesText
                HorizontalAlignment := horizontal_alignment.Right
                VerticalAlignment := vertical_alignment.Top
                Padding := margin{Left := 0.0, Top := 0.0, Right := 10.0, Bottom := 0.0}
            })

            ItemVoteStackBox.AddWidget(stack_box_slot{
                Widget := VoteOverlay
                HorizontalAlignment := horizontal_alignment.Center
                VerticalAlignment := vertical_alignment.Top
                Padding := margin{Left := 30.0, Top := 0.0, Right := 30.0, Bottom := 0.0}
            })

        if(Player := player[Agent], PlayerUI := GetPlayerUI[Player]):
            NewCanvas := canvas:
                Slots := array:
                    canvas_slot{
                        Widget := MainStackBox
                        Anchors := anchors{Minimum := vector2{X := 0.5, Y := 0.5}, Maximum := vector2{X := 0.5, Y := 0.5}}
                        Offsets := margin{Left := 0.0, Top := 0.0, Right := 0.0, Bottom := 0.0}
                        SizeToContent := true
                        ZOrder := 0
                        Alignment := vector2{X := 0.5, Y := 0.5}
                    }
                    canvas_slot{
                        Widget := ExitButton
                        Anchors := anchors{Minimum := vector2{X := 0.5, Y := 0.5}, Maximum := vector2{X := 0.5, Y := 0.5}}
                        Offsets := margin{Left := 0.0, Top := 350.0, Right := 300.0, Bottom := 75.0}
                        SizeToContent := false
                        ZOrder := 0
                        Alignment := vector2{X := 0.5, Y := 0.5}
                    }

            PlayerUI.AddWidget(NewCanvas, player_ui_slot{InputMode := ui_input_mode.All})
            if(set AgentDataMap[Agent].VotingUI = NewCanvas){}



    # ---------- Helper: choose image for each gun ----------
    GetItemWidget(Option:item_data):widget =
        # Expand these to match all your guns & textures
        if(Option.ItemName = "Boomerang"):
            return texture_block:
                DefaultImage := GunImages.Boomerang
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Gauntlets"):
            return texture_block:
                DefaultImage := GunImages.Gauntlets
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Gloves"):
            return texture_block:
                DefaultImage := GunImages.Gloves
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Grapple"):
            return texture_block:
                DefaultImage := GunImages.Grapple
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Hammer"):
            return texture_block:
                DefaultImage := GunImages.Hammer
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "JetPack"):
            return texture_block:
                DefaultImage := GunImages.JetPack
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Minigun"):
            return texture_block:
                DefaultImage := GunImages.Minigun
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Oni"):
            return texture_block:
                DefaultImage := GunImages.Oni
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "PlasmaCannon"):
            return texture_block:
                DefaultImage := GunImages.PlasmaCannon
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Raygun"):
            return texture_block:
                DefaultImage := GunImages.Raygun
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Rocket"):
            return texture_block:
                DefaultImage := GunImages.Rocket
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        else if(Option.ItemName = "Blade"):
            return texture_block:
                DefaultImage := GunImages.Blade
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}

        # Fallback if ItemName doesn't match anything / you forget to set it
        else:
            return color_block:
                DefaultColor := Black
                DefaultOpacity := 0.1
                DefaultDesiredSize := vector2{X := 250.0, Y := 300.0}