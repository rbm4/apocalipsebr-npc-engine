ProjectALife = ProjectALife or {}

local Rows = {
    timing = {
        msPerChar = 55,
        minLineMs = 1400,
        maxLineMs = 9000,
        leadFraction = 0.18,
        leadMinMs = 250,
        cooldownMs = 3600,
        maxBeats = 3,
        beatGapMs = 3200,
        gestureRange = 12,
    },
    moods = { "neutral", "emphatic", "question", "nervous", "angry", "friendly" },
    chance = { neutral = 30, emphatic = 65, question = 50, nervous = 45, angry = 60, friendly = 45 },
    shortLineChars = 14,
    stances = { friendly = "friendly", hostile = "angry", careful = "nervous" },
    events = {
        PLEAD = "nervous", SURRENDER = "nervous", PANIC = "nervous", HURT = "nervous",
        GREET_PLAYER = "friendly", PASSING_PLAYER = "friendly", GETTING_UP = "nervous",
        STARE_PLAYER = "angry", SPOT_STRANGER = "emphatic", TENSE_SILENCE = "nervous",
    },
    cues = {
        { mood = "angry", words = { "shut up", "get out", "get lost", "back off", "piss off", "i swear", "damn", "bastard",
            "idiot", "one more step", "last warning", "not again", "enough" } },
        { mood = "nervous", words = { "please", "don't shoot", "dont shoot", "scared", "afraid", "i don't want", "um", "uh",
            "i guess", "careful", "quiet", "keep your voice", "they're out there", "i don't know about" } },
        { mood = "friendly", words = { "hello", "hi", "hey there", "welcome", "glad", "good to see", "thanks", "thank you",
            "friend", "nice", "appreciate", "take care", "good luck", "stay safe" } },
        { mood = "emphatic", words = { "listen", "look out", "watch out", "get down", "now", "move", "must", "never", "always",
            "i mean it", "trust me" } },
    },
    pools = {
        neutral = {
            { id = "undecided", weight = 3 },
            { id = "yes", weight = 3, armed = true },
            { id = "shrug", weight = 2 },
        },
        emphatic = {
            { id = "stop", weight = 4, armed = true },
            { id = "shout", weight = 2 },
            { id = "come_here", weight = 2 },
            { id = "no", weight = 1, armed = true },
        },
        question = {
            { id = "shrug", weight = 4 },
            { id = "undecided", weight = 3 },
            { id = "yes", weight = 1, armed = true },
        },
        nervous = {
            { id = "shiver", weight = 3 },
            { id = "undecided", weight = 3 },
            { id = "breathe", weight = 2 },
            { id = "no", weight = 1, armed = true },
        },
        angry = {
            { id = "stop", weight = 4, armed = true },
            { id = "insult", weight = 3 },
            { id = "no", weight = 2, armed = true },
            { id = "thumbs_down", weight = 1 },
        },
        friendly = {
            { id = "wave", weight = 3 },
            { id = "yes", weight = 3, armed = true },
            { id = "thumbs_up", weight = 2 },
            { id = "salute", weight = 1 },
        },
    },
}
ProjectALife.TalkGestureRows = Rows
