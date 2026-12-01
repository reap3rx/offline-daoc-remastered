CHAINS = {
    'vigil': "The Drowned Vigil",
    'am_mists': "The Black Barge",
    'am_shamblers': "The Giants' Causeway",
}
# The Ghoul Court and the Banner follow on from Until Relieved (Squire Hamon's own story).
REQUIRES = {'am_ghoul_court': 'vigil'}
RECAPS = {
    'bog_king': {
        'home': "The bogmen carried off Tilda Hael's betrothed, Dai Morrow, a gentle and not very good fisherman with a crown-shaped birthmark, and made him their king. You found him on a throne of reeds and fought him out of the bog. He came home to Tilda, and kept the crown.",
        'king': "The bogmen carried off Tilda Hael's betrothed, Dai Morrow, a gentle and not very good fisherman with a crown-shaped birthmark, and made him their king. You found him on a throne of reeds, and he chose to stay. Tilda always knew he'd leave her.",
    },
    'am_bog_nets': "Bogmen were stringing nets across the channels south of Adribard's Retreat and taking whoever paddled in. You drove them off and cut the nets, and found a little crown of woven reeds: the bogmen have a king again.",
    'am_drowned_church': "The dead of the church the marsh swallowed a hundred years ago began to walk. You put down the bloody-bones and laid the decayed dead to rest; the Lady on the shore says the marsh is restless because of who has been crossing it.",
    'am_wisps': "Will o' wisps were leading fishermen out onto the soft ground of the south pools. You put out enough of them that the rest went dim.",
    'am_scrags': "Scrags under a big one called Scraek were raiding the fishing huts. You cleared the southern reeds and killed Scraek, and the fishermen mean to name a boat after you.",
    'am_giant_wolves': "Giant wolves out of Cornwall had taken two Marsh Wardens on the west marsh. You hunted them, and Warden Brec kept wondering what had driven them ahead of it.",
    'am_mist_monsters': "With friends you went into the far west marsh where the fog never lifts and killed the mist monsters that walk it. You came back, and you'd seen giants' footprints going toward the Isle.",
    'vigil': {
        'relieved': "Squire Hamon's knight Sir Corentin died seeking the Order of the Vigil, who drowned at their posts in the north marsh three hundred years ago. You found his body and beat the Vigil's Lord-Commander, and spoke the words that relieved him of his watch at last.",
        'banner': "Squire Hamon's knight Sir Corentin died seeking the Order of the Vigil, who drowned at their posts in the north marsh three hundred years ago. You found his body and beat the Vigil's Lord-Commander, and carried his standard to Camelot so they'd remember the Vigil held. He is still standing his watch.",
    },
    'am_ghoul_court': "The rest of the Vigil's dead still drilled on their old parade ground in the north-west marsh, never told their watch was over. You fought through the footmen and saw the keep's banner still flying, grey with a white tower, after three hundred years.",
    'am_vigil_banner': "With friends you cut through the ghoul knights and a ghoul lord in the Vigil's keep and brought down its banner. Every ghoul in the keep stood still and looked up: relieved, after three hundred years.",
    'am_mists': "The mist round the Isle of Avalon thickens only when someone who shouldn't is trying to cross. You thinned the sharpened mist sprites and found fresh keel-marks at the landing: the black barge that carried Arthur to the Isle had been out.",
    'am_black_barge': "The dead of the shore chapel row the black barge for the Keepers, but now they rowed for someone else. In the chapel's register you read that the barge goes out at the new moon for whoever bears the seal of the Lady of the Lake's sister: Morgana.",
    'am_fallen_paladins': "With friends you broke Sir Fiedel and Dread Lord Aryon, paladins of the King once, who held the barge's dead to Morgana's seal. Aryon knelt in the water and asked you to tell the King they kept the vigil as long as they could. The barge rows only for the Keepers again.",
    'am_shamblers': "The shamblers of the south-west marsh began walking in lines, carrying things. You broke the lines and found what they carried: dressed blocks of pink-flecked granite, and there is no granite in the marsh.",
    'am_causeway': "Cornish giants were laying a granite causeway across the south-west marsh, straight at the Isle. You killed the builders and tipped its kerb-stones into the mire; under one was carved a dragon's claw and 'For the Sleeper'.",
    'am_marsh_lord': "With friends you broke the mud golems and killed the Marsh Lord, the old thing of the deep bog who sold the giants the way across the mire for Cornish tin. Without his leave the mire won't hold their road.",
    'am_way_to_isle': {
        'rung': "Morgause of Orkney, Morgana's sister and Mordred's mother, came to force a crossing to the Isle where Arthur sleeps. With friends you held the landing and kept Lady Argante alive until Morgause went back into the mist. Argante rang the shore-bell so all Camelot would hear the Isle held.",
        'quiet': "Morgause of Orkney, Morgana's sister and Mordred's mother, came to force a crossing to the Isle where Arthur sleeps. With friends you held the landing and kept Lady Argante alive until Morgause went back into the mist. The Isle kept its own counsel, and let its enemies wonder.",
    },
}
FIX = [
    ("You relieved them? All of them? Sir Corentin would've", "You relieved him? The Lord-Commander himself? Sir Corentin would've"),
    ("The Vigil's dead hold court in the north-west marsh - ghoul footmen drilling",
     "The Lord-Commander heard you. His men didn't. The rest of the Vigil's dead still hold court in the north-west marsh - ghoul footmen drilling"),
    ("on its tower, still flying after three hundred years, a banner.", "on its tower, still flying after three hundred years, the keep's great banner."),
    ("The Vigil drowned at its posts because nobody came to relieve them. Somebody should. Bring down their banner from the keep, and they'll know they've been relieved.",
     "The footmen won't take the words from a stranger - they never heard them from their own Lord-Commander. But a soldier knows his colours. Bring down the keep's banner, and every one of them will know they've been relieved."),
    ("The barge is free and the causeway's broken - and that has made her angry.",
     "The barge is free, and the Wardens say the giants' causeway is sinking into the mire - and that has made her angry."),
]
