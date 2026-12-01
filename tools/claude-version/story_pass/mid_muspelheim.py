CHAINS = {
    'mu_hounds': "The Hatchery",
    'mu_ashmongers': "The Ash Road",
    'mu_ants': "The Fire-Sellers",
    'mu_sentries': "The Old War",
}
# Ragnvald is in the fire giants' hands until The Lay of Ragnvald (and may come out of it a coward): the old
# battlefield's song is another skald's, at Brika's camp.
NPCS = [
    {'copy': 'ragnvald', 'id': 'mu_thrand', 'name': 'Skald Thrand', 'level': 30, 'drop': ['during'],
     'pos': [1266, 152, 147.6],
     'idle': "Every battlefield has a song. This one's lost its words."},
]
GIVERS = {'mu_sentries': ('ragnvald', 'mu_thrand'), 'mu_old_war': ('ragnvald', 'mu_thrand')}
FIX = [
    ("about 710 m north-west of Ragnvald the Skald", "about 790 m south-west of Skald Thrand"),
    ("about 680 m north-west of Ragnvald the Skald", "about 680 m south-west of Skald Thrand"),
    ("Tell Ragnvald the Skald", "Tell Skald Thrand"),
    ("Tell Ragnvald", "Tell Skald Thrand"),
]
RECAPS = {
    'dagnar': {
        'jarls': "Dagny's father Dagnar went into Muspelheim to map it and never came out. You found his burnt chest by the giants' bridge, followed his journal to the dverge mines and beat Forgemaster Ulvrik, who kept him in the furnace-hall. Dagnar came home grey and nearly blind, and sent his maps to the jarls, with his bill.",
        'burned': "Dagny's father Dagnar went into Muspelheim to map it and never came out. You found his burnt chest by the giants' bridge, followed his journal to the dverge mines and beat Forgemaster Ulvrik, who kept him in the furnace-hall. Dagnar came home grey and nearly blind, and burned three years of maps so no army would march on the fire giants.",
    },
    'ragnvald': {
        'truth': "Fire giants took Sven Ashbeard's patrol, and the skald Ragnvald alive. With friends you freed Ragnvald from the thane's camp, and learned that he sold them, and had already made the lay of their last stand. You told Sven the truth, and Ragnvald was outlawed.",
        'song': "Fire giants took Sven Ashbeard's patrol, and the skald Ragnvald alive. With friends you freed Ragnvald from the thane's camp, and learned that he sold them, and had already made the lay of their last stand. You let the song stand; Ashbeard's Eight are heroes forever, and Ragnvald sings it every night, knowing.",
    },
    'mu_hounds': "Noxious hounds with sulphur on their breath, unafraid of fire, came up to Brika's camp every night. You drove them off.",
    'mu_vents': "Vapor wraiths stirred Muspelheim's fires at the vents and black smoke drifted down over the Vale. You cleared them and the firecats; the black smoke comes from the hills to the west.",
    'mu_wyrms': "Young fire wyrms swarmed the northern hills, all of a single brood. You thinned them: somebody is keeping a dragon's nursery.",
    'mu_cinder_drakes': "With friends you broke the nest of the cinder drakes, the brood's elders, who guard the hatchery's eastern flank.",
    'mu_hatchery': "With friends you killed the drakulv brood-keepers and brood-priests and searched the warming-pits: a dozen eggs in the lava, and the priests' rite - when the Hierophant speaks the whole name, they hatch. The volva in Myrkwood has the other half.",
    'mu_ashmongers': "Ashmongers began attacking every caravan on the ash road from the dverge hold. You cleared the road; the ash-folk are restless because the fires moved, and fires don't move.",
    'mu_soot': "The soot harvesters and flame throwers of the ash fields, old trading partners, began throwing fire at the dverge carts. You quieted them, and one carried the Forge of Khizil's own fire-salt.",
    'mu_ants': "Fire ants dug into the dverge sulphur pits and bit through iron boots. You cleared the pits.",
    'mu_sparkers': "Dverge who left the forge called themselves the fire-sellers and sold its fire-salt. You broke their camp and found the tally: forty sacks, to the brood-priests, for the Mother's eggs.",
    'mu_igniters': "With friends you brought down the dverge igniters and cracklers who led the fire-sellers. The forge won't sell another grain, though forty sacks are already gone.",
    'mu_sentries': "The burnt dead of Muspelheim's old battlefield began marching. You put them down for Skald Thrand.",
    'mu_old_war': "You fought through the charred warriors holding the middle of the old battlefield. Every shield bore a dragon struck through with a spear: they fought the Wyrm-Mother's brood here long ago, and Gjalpinulva went to sleep.",
}
