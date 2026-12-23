-- A New Game from the pause menu: the opening becomes active without a load.
local NewStory = require("reel_leonida/game/new_story")

check(NewStory.ARMED == false, "only logs until the sign has been seen in game")
check(NewStory.judge(true, 1) == false, "a save from the opening, first look: not a New Game")
check(NewStory.judge(true, 1) == false, "still the opening")
check(NewStory.judge(false, 1) == false, "past the opening")
check(NewStory.judge(false, 1) == false, "play goes on")
check(NewStory.judge(true, 1) == true, "the opening again in the same generation: a New Game")
check(NewStory.judge(true, 1) == false, "said once")
check(NewStory.judge(false, 1) == false, "past the opening once more")
check(NewStory.judge(true, 2) == false, "a load moves the generation: a loaded save from the opening is not a New Game")
check(NewStory.judge(false, 2) == false and NewStory.judge(true, 3) == false, "the opening right after another load is not one either")
