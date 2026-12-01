CHAINS = {
    'gt_nippers': "Fort Atla's Lakes",
    'gt_drowned_souls': "The Scale Trade",
    'gt_hosts': "The Warm Ground",
}
# The southern hills' quests were Eilif's (the boy of The Nacken's Tune) and Hild's (who in one ending is branded and
# sent to Myrkwood): they're a runecaster's and a seithkona's now, standing where those two stood.
NPCS = [
    {'copy': 'eilif', 'id': 'gt_eirny', 'name': 'Runecaster Eirny', 'model': 168, 'level': 28,
     'guild': 'the Nalliten Runecasters', 'drop': ['during', 'size'],
     'idle': "The hills have always had their hosts. They've never had warm ground."},
    {'copy': 'hild', 'id': 'gt_tove', 'name': 'Seithkona Tove', 'level': 30,
     'guild': 'the Nalliten Runecasters', 'drop': ['during'],
     'idle': "Half my sisters sing to something under the ground now. I sing louder."},
]
GIVERS = {
    'gt_hosts': ('eilif', 'gt_eirny'), 'gt_carrion': ('eilif', 'gt_eirny'),
    'gt_drakelings': ('hild', 'gt_tove'), 'gt_gotawitches': ('hild', 'gt_tove'),
}
FIX = [
    ("east of Eilif", "east of Runecaster Eirny"),
    ("Tell Eilif", "Tell Runecaster Eirny"),
    ("Hild at the seith circle will know more.", "Seithkona Tove at the seith circle will know more."),
    ("south-west of Hild", "south-west of Seithkona Tove"),
    ("south of Hild", "south of Seithkona Tove"),
    ("Tell Hild", "Tell Seithkona Tove"),
]
RECAPS = {
    'nacken': {
        'burned': "Torunn's son Eilif, eleven, learned the fiddle in one summer from the nacken of the black pool, and went back to pay for the lessons; the nacken's price is always a life. You broke its dancers and drove it back into the pool, and Eilif burned the fiddle that held the last tune. He can't play a note now.",
        'kept': "Torunn's son Eilif, eleven, learned the fiddle in one summer from the nacken of the black pool, and went back to pay for the lessons; the nacken's price is always a life. You broke its dancers and drove it back into the pool, and Eilif kept the fiddle, swearing never to play the last tune.",
    },
    'rune_stave': {
        'law': "Seeress Alfdis's apprentice Hild stole her stave of forbidden blood-runes and went to the gotawitches. You destroyed their seithr orbs and stopped the rite at the runestone, but Hild had used the runes. Alfdis kept the law and branded her herself, gently, and sent her to friends in Myrkwood.",
        'blame': "Seeress Alfdis's apprentice Hild stole her stave of forbidden blood-runes and went to the gotawitches. You destroyed their seithr orbs and stopped the rite at the runestone, but Hild had used the runes. Alfdis took the blame - her stave, her teaching - and went into exile; Hild took her seat.",
    },
    'gt_nippers': "Wolf nipper packs came down to Fort Atla's walls at dusk, pushed out of the west, from Svealand where the snow came in summer. You thinned them.",
    'gt_hobgoblins': "Hobgoblin fish-catchers cut the fort's nets on the north lakes. You drove them off, and the barracks had fish for supper.",
    'gt_wildlings': "Wildlings camped by the lakes, further east than they had ever come. You broke the camp and found a drawing of a great wolf with its jaws over the moon, and the wildlings running from it: the Blodfelag's story, out of West Svealand.",
    'gt_drowned_souls': "The drowned of a ship wrecked off the east shore walked the beach every night. You gave them rest, and Old Skald Hrafn made them a verse.",
    'gt_drowned_ship': "With friends you fought through the wreck's skeletal crew, still rowing, and searched the hold: a chest of warm red dragon-scales, shipped north to the Mother's priests.",
    'gt_outcasts': "The svartalf outcasts on the trade road stopped selling iron and began selling scale, and taking travellers for the Mother. You cleared the road; the dragon is waking, and buying.",
    'gt_scale_guards': "You broke the scale-traders' guards beside the old svartalf post and took their ledger: scale sold north, gold paid south, to the drakulv of Malmohus and their new Hierophant, who is after a volva in Myrkwood.",
    'gt_preacher': "With friends you silenced the dragon-preacher who turned Gotar's svartalf outcasts to the drakulv. The camp scattered, though the scale-caravans still run.",
    'gt_hosts': "The hosts of wind and earth in Gotar's southern hills grew restless and attacked anything that walked there. You quieted them; they were restless because the ground was warm, and the ground is never warm here.",
    'gt_carrion': "Carrion eaters gathered over the south-east vale. You found elk and bear burnt from the inside on glassy earth, and small clawed tracks: drakelings, coming up from the south.",
    'gt_drakelings': "Envy drakelings that covet everything crept up Gotar's southern edge from Myrkwood and Malmohus. You drove them back; the dragon's spawn don't come north on their own.",
    'gt_gotawitches': "With friends you broke the gotawitches and the half of the seithkona who had turned to sing for the dragon and called the drakelings. On the circle's stone they had been carving her true name, trying to finish it.",
    'gt_pooks': "The perfidious pooks on Gotar's east coast stopped playing pranks and began luring travellers off the cliffs. You hunted them for Flayer Kolr.",
}
