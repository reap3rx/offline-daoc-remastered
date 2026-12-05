# Story quests

Hand-written quests that send you out of town into the corners of each zone (owner 2026-11-05: "quality of quests over
quantity ... someone who's worried about their reckless brother who has gone missing ... some good outcomes, some
tragic outcomes"). They sit beside the dynamic events: events are public and happen to the world, story quests are
yours. A quest's fights can be set-pieces built from the event stages (`encounter` steps), run for you and your group
only.

## A quest file

`quests/<realm>_<zone>.json` (built into the server; a file of the same name in `runtime/server/story-quests/`
replaces it without a rebuild):

- `npcs`: the people - `id`, `zone`, `pos` ([x, y] zone metres), `name`, `model` or `template`, `level`, `guild`,
  `idle` (said on a click when they have nothing for you), `during` (["quest/step", ...]: there only while someone is
  on one of those steps - a herald, a son come home), `hostile`.
- `quests`: `id`, `title`, `level` (`min_level`, default level - 3), `giver` (an npc id), `offer` (what they say on a
  click, with [keywords]), `accept` (the keyword that takes it), `topics` (other keywords: their answers), `summary`
  (the journal line), `group` (a group's quest: GROUP in the log and the giver says so; spawned monsters grow +15% a
  person, at most double), `requires` (a quest id), `classes`, `kind` ("epic" later).
- `steps`, in order (`next` jumps, `ending` finishes):

  | type | you | keys |
  | --- | --- | --- |
  | `talk` | speak to `npc` (a click; with `keyword`, answer it) | `say` |
  | `reach` | come within `radius` m of `at` | `text` |
  | `search` | click the `clue` (an object only you see there) at `at` | `clue` {name, model}, `text` |
  | `kill` | defeat `count`: monsters spawned for you around `at` (`mob`), or ones already there by name (`target`) | |
  | `encounter` | win a chain of dynamic-event `stages` (boss, defend, cull) that starts when you come within `wake_m` of `at` | `stages` |
  | `choice` | answer `npc` with one of `options` (each: `keyword`, `say`, `next` or `ending`) | `say` |

  Any step can `give` a story item ({name}: kept in the quest, shown in the journal; {id}: a real item).
- `endings`: `text`, `tragic`, `rewards` (default: the quest's `rewards`).

## Conversations (2026-12-04)

Quality and storytelling come first (the owner: "If you ever feel constrained by the questing system, don't"). A quest
can be told as conversations instead of [keywords] - The Roane Wife is the first:

- `talk` on the quest: the offer as a conversation (its first node opens on a click); `waiting`: what the giver says
  while you're out on it.
- `talk` on a `talk` or `choice` step: that step's conversation. A `choice` step is one whose replies decide (`next` /
  `ending`).
- A node: `id`, `say` (their words, no [brackets]), `replies`. A reply: `text` (what your character says - neutral, in
  a voice any character could use) and what it does, one of: `go` (another node: they answer), `done` (the step is
  done, on as the step says), `next` / `ending` (a decision), `accept` (the offer: you take the quest), `leave` (you end
  the talk). `say` on a reply: their answer when nothing else of theirs follows (a decision's reply, a thank-you that
  says where to go next).
- Who you are (2026-12-05): a reply's `if` / `unless` shows it only to those who meet (or don't meet) the terms, and
  `mark` remembers the answer on the quest (`quest#mark` in terms later). A node's `says` - `[{if, say}]` - is what they
  say instead when the first of those terms is met. Terms: `,` any of, `&` all of, `!` not; atoms `class=Bard`,
  `race=Celt`, `realm=Hibernia`, `level=20` (at least), `quest`, `quest:ending`, `quest/step`, `quest#mark`. A
  conditional reply is never the only way on (`UT_StoryRework` checks the terms name real classes, races and marks).
- One conversation, one sitting: when a step is done and the next step is with the same person, they go straight on.
- `scene` on a `reach` / `search` / `kill` / `encounter` step: a page of the story as it ends - what you find there and
  what it tells you to do next (`text` goes to the chat only when there is no scene).
- Before you go anywhere someone has told you where and why; when you arrive the world shows what happened (a witness
  - a `during` NPC - a scene, a shout). Add the people, things and moments a story needs; each must make sense where it
  stands. The quest tracker is a reminder, never the narrator.

`UT_StoryConversations` checks every conversation: replies lead to lines and steps that exist, every line can be reached,
an offer can be taken, a step can be finished, a decision has two ways at least.
- `rewards`: `xp_pct` (of a level at the quest's level; well past it, a tenth), `copper_per_level`, `marks` (Marks of
  Valor), `items` (ids), `choice` (pick one: the turn-in NPC names them in [brackets]).

Places are filled with heights by `tools/claude-version/story_quests_fill_z.py <file>` (outdoors from the client's
height grid, in dungeons from the nearest NPC spawn).

## Showing the story (owner 2026-12-04, The Roane Wife retold)

- A person's `pose`: `dead` (a body that can still be clicked), `mez` (spellbound: Z's over the head), `sit`; `poses`
  `{"quest/step": pose}` while you're on that step. The new client is told as `#POSE|oid|pose`.
- `shown_if` / `hidden_if`: who sees a person - terms, any one will do: `quest` (done), `quest:ending` (done that way),
  `quest/step` (on it). An ending leaves its mark (Fergal alone on the dock); a character appears only where your own
  story has put them (Muirne at the island assault). With `during` too, they also come for whoever is on those steps.
- `ferry`: `{to, greet, word, crossing}` - a ferryman; the keyword fades the screen to black (`#FADE|words`) and you
  are moved to `to`.
- A `search` step with an `npc`: clicking that person (a body) is the search; `clue.near` puts the search spot on the
  nearest of the zone's objects of that model (the hide rack, 479) instead of on `at`.
- A `scene` step: a page that waits for its `button` ("I hear someone approaching...", "Turn to fight!"); the
  button sends `/storyquest page <quest> <step>`.
- A `kill` step: `from` (where they come from), `ambush` (they come straight for you), `with` (others that come
  with them, not counted), `last_words` (the last one says it as it dies).
- `companion` on a step (or an ending): what your companion says as it begins (or as it ends), if one is with you.
- A `talk` step's `script`: a moment you watch instead of a conversation - lines over people's heads (`npc`, `say`,
  `wait` seconds), `walk` [x, y, z], `gone` (leaves; back at their post later for the others). Then its `scene` page.

## Rewards

A spec of items per zone, in the named_uniques format: `tools/claude-version/named_uniques/storyNNN_<zone>.json`
(name, base slot, level, bonuses, lore, `scaled` for level versions). `python tools/claude-version/story_items.py
<spec>` writes the full rows to `items/<spec>.json`; the server adds them to its database at every start
(`StoryItemsUpdate`). A reward comes in the version for your level (as event rewards do).

## In game

- Givers wear the yellow `!`; whoever your current step needs, the green `?`. The journal shows the step's goal, the
  map and minimap its place (the minimap's rim points to it when it's off the edge).
- `/storyquest list | start <id> [step] | step <id> <step> | done <id> | reset <id> | reload` (testing). With
  `runtime/server/story-quests/.testing` present also `goto <quest>|npc <id>`, `talk <npc>`, `say <npc> <words>` (a
  conversation's reply: `say <npc> #r <quest> <step|offer> <node> <n>`) and `click`.

## Written short

Most zones' quests (every zone with dynamic events, beyond Camelot Hills) are written as Python with the helpers in
`tools/claude-version/story_gen.py` - `story_alb.py`, `story_mid.py`, `story_hib.py` - which writes each zone's
quest file and reward spec and checks them (people, steps, endings, keywords, reward ids). Then `story_items.py` on
each spec and `story_quests_fill_z.py` on each quest file, as above:

    python tools/claude-version/story_gen.py story_alb story_mid story_hib
