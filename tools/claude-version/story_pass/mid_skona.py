CHAINS = {
    'sk_skulkers': "Ulfhamr",
    'sk_tinglers': "The Moon-Stone",
    'sk_orms': "The Western Strand",
    'sk_dryads': "The Drake Trail",
}
# Thorvald (of The Sidhe's Maps) stands in the sidhe camp, and Bard (of Moonbound) may not be a man any more:
# the strand's and the drake trail's quests are two rangers' now, standing where those two stood.
NPCS = [
    {'copy': 'thorvald', 'id': 'sk_solvi', 'name': 'Ranger Solvi', 'guild': 'the Wolfsbane Rangers', 'drop': ['during'],
     'idle': "Everything on this shore is frightened this year. Even the orms."},
    {'copy': 'bard', 'id': 'sk_bersi', 'name': 'Ranger Bersi', 'level': 36, 'guild': 'the Wolfsbane Rangers', 'drop': ['during'],
     'idle': "Burnt from the inside, every tree. Something's coming north."},
]
GIVERS = {
    'sk_orms': ('thorvald', 'sk_solvi'), 'sk_sidhe': ('thorvald', 'sk_solvi'),
    'sk_dryads': ('bard', 'sk_bersi'), 'sk_drakes': ('bard', 'sk_bersi'),
}
FIX = [
    ("north of Thorvald", "north of Ranger Solvi"),
    ("Tell Thorvald", "Tell Ranger Solvi"),
    ("east of Bard", "east of Ranger Bersi"),
    ("Tell Bard", "Tell Ranger Bersi"),
]
RECAPS = {
    'moonbound': {
        'bard': "Hallgerd's husband Bard was bitten by a werewolf and fled into the ravine before the full moon could keep him changed. You gathered wolfsbane and werewolf blood for Seithkona Ulfrun's cure and found him guarding Ylfa, a bitten girl of eight. There was one dose. Bard drank it and came home; at night he listens at the ravine's edge.",
        'child': "Hallgerd's husband Bard was bitten by a werewolf and fled into the ravine before the full moon could keep him changed. You gathered wolfsbane and werewolf blood for Seithkona Ulfrun's cure and found him guarding Ylfa, a bitten girl of eight. There was one dose. Bard gave it to Ylfa, who went home to her mother; Bard stayed in the ravine.",
    },
    'sidhe_maps': {
        'taken': "Ranger Eyvor's best scout Thorvald went to watch a sidhe camp in western Skona and sent no word for a month. You found him inside it with their war maps, and fought off the sidhe druid who came for him - the brother of Niamh, the sidhe woman he loved. Thorvald took the maps home; he sits looking west.",
        'returned': "Ranger Eyvor's best scout Thorvald went to watch a sidhe camp in western Skona and sent no word for a month. You found him inside it with their war maps, and fought off the sidhe druid who came for him - the brother of Niamh, the sidhe woman he loved. Thorvald gave the maps back to her, and Eyvor won't tell the jarl.",
    },
    'sk_skulkers': "Werewolf skulkers, Ulfhamr's scouts, watched the Wolfsbane Rangers' camp from the north woods. You hunted them; something is gathering at the hold.",
    'sk_wolverines': "Young wolverines and brush cats driven out of the middle of the ravine blocked the north woods trail. You cleared it; everything is running from the werewolves.",
    'sk_guards': "You thinned the werewolf guards patrolling round Ulfhamr, the werewolf hold in Skona's middle.",
    'sk_warders': "You broke the werewolf warders who keep Ulfhamr's wards of blood and moonlight, and Seithkona Ulfrun felt them give.",
    'sk_headsmen': "With friends you hunted the wolfaur headsmen who hunt men in the south of the ravine and will lead Hati's host north.",
    'sk_ulfhamr': "You crept up to the ridge above Ulfhamr: black logs and bones, wolf-skulls on every post, and rangers' grey cloaks hung among the pelts on its gate. The Wolfsbane Rangers will take it for every one of them.",
    'sk_tinglers': "Great tinglers grew fat on the Seithkona Circle's bad dreams and came to the stones at night. You drove them off; the seithkonas all dream the same thing.",
    'sk_wind_spirits': "Wind spirits on the eastern heights carried the werewolves' howls to the moon, louder every night. You silenced them.",
    'sk_moon_stone': "You read the Circle's moon-stone with Seithkona Saga: the moon running across the sky, and behind it a wolf, gaining. Hati, Fenrir's son. When he catches it, the long winter comes.",
    'sk_orms': "Green orms came up out of the water onto the western shore's paths, frightened by something in the ravine. You drove them back.",
    'sk_sidhe': "The sidhe strangers on the western strand began shooting at anyone who came near. You pushed them back, and as they fell back they said: the winter wolf comes, and your moon dies.",
    'sk_dryads': "The dryads of the south-east wood turned on everyone. You calmed them, and they showed Ranger Bersi their trees, burnt from the inside by claws and fire.",
    'sk_drakes': "With friends you broke the young silverscale drakes coming north up the trail from Malmohus, and found a drakulv banner: the dragon's eye over a wolf's skull. Let wolves and men kill each other, and the brood takes what's left. Midgard has to win both.",
}
