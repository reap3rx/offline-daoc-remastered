CHAINS = {
    'rk_chillers': "Hati's Howe",
}
# Sigrid may have gone back to the Red Daggers alone (Out of the Red Daggers): the bears are a trapper's job now.
NPCS = [
    {'copy': 'sigrid', 'id': 'rk_gudrun', 'name': 'Trapper Gudrun', 'guild': "Trapper's Camp", 'level': 46,
     'idle': "Forty winters trapping, and I've never seen a bear that doesn't sleep."},
]
GIVERS = {'rk_bears': ('sigrid', 'rk_gudrun')}
FIX = [
    ("south of Sigrid", "south of Trapper Gudrun"),
    ("Tell Sigrid", "Tell Trapper Gudrun"),
]
RECAPS = {
    'red_dagger': {
        'back': "Sigrid, a Red Dagger assassin who wanted out, came half-dead to Einar the Trapper's fire with Hagall's bounty hunters behind her. You killed them and held the camp when the Red Daggers came. Hagall would never stop, so Sigrid went back to face him alone; if she isn't back by spring, Einar burns her things.",
        'gone': "Sigrid, a Red Dagger assassin who wanted out, came half-dead to Einar the Trapper's fire with Hagall's bounty hunters behind her. You killed them and held the camp when the Red Daggers came. Sigrid disappeared south, to a fishing village, to learn to mend nets.",
    },
    'grani': {
        'tamed': "With friends you protected a foal of Sleipnir's line on the western plain from the fenrir, who hunted it for its blood in a black iron bowl. The foal took to you, and Hroald Horse-Breeder tamed him gently; he'll be the finest horse in Midgard.",
        'free': "With friends you protected a foal of Sleipnir's line on the western plain from the fenrir, who hunted it for its blood in a black iron bowl. The foal took to you, and Hroald Horse-Breeder let him run free with the herd.",
    },
    'rk_bears': "Frost-bound bears with the cold in their blood came at the trappers' camp at night. You drove them off.",
    'rk_chillers': "The icestriders of the north-east fells began hunting in packs, with Hati's soldiers walking behind them like herdsmen. You thinned them; the fells are the King's March's first post.",
    'rk_frostweavers': "You broke the icestrider frostweavers who spin ice over the fell paths for the winter wolves, and killed the wolves, and the March has a road.",
    'rk_wraiths': "The windswept wraiths on the moor, men who froze in the first winter, walked again because Hati calls the winter back. You laid them down.",
    'rk_wights': "With friends you broke the chillsome wights and the frore lich keeping Hati's frost-stones on the moor. Carved in the stone: the moon in every phase, and the wolf behind it closer each time.",
    'rk_winterwolves': "Savage winterwolves ran the Winterwolf Run in packs of twenty and took trappers, not bait. You thinned them for Einar; a Huntsman runs with them, a winterwolf as big as a horse.",
    'rk_soldiers': "You thinned the fenrir soldiers, half wolf and half man, holding the Fenrir Camp, the last thing between the March and Hati's Howe.",
    'rk_mystics': "With friends you broke the fenrir mystics who read the moon's road for Hati, and found what they read: Hati's jaws a hand's breadth from her. Three nights.",
    'rk_kings_march': "You climbed the ridge above Hati's Howe: a barrow the size of a hill, wolves sleeping in rings round it, and two eyes watching the moon. Huscarl Steinar sent you to Huscarl-Marshal Hallvard to give the word: the King's Host marches.",
}
