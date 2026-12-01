;; ============================================================
;;  FOMO & Unnecessary Buying - starter model
;;  Implemented so far: households (all attributes), shops
;;  (essential / nonessential), movement, conversations,
;;  new friendships from stranger conversations, FOMO decay,
;;  memory with forgetting, friendship decay.
;;  Still to add: seeing a friend buy, buying, promotion,
;;  using FOMO debt.
;; ============================================================

breed [households household]
breed [shops shop]
undirected-link-breed [friendships friendship]

globals [
  ticks-per-month              ; 1 tick = 1 day, 30 ticks = 1 month
  ;; measures
  total-conversations
  stranger-conversations
  mentions                     ; conversations where a purchase was mentioned (counted per speaker)
  fomo-raising-conversations   ; conversations where at least one listener's FOMO rose above fomo-threshold
  new-friendships
  ended-friendships
]

households-own [
  household-size        ; 1-5 people (for essential spending later)
  income-class          ; 1 = low, 2 = middle, 3 = high
  income                ; monthly income
  balance               ; money available (spending will be subtracted once buying is added)
  fomo-susceptibility   ; fixed trait, 0-1
  fomo-level            ; current state, 0-1: rises with conversations, decays over time
  integrity             ; fixed trait, 0-1: resistance to social pressure (filters incoming FOMO)
  talkativeness         ; fixed trait, 0-1: base chance of starting a conversation each tick
  life-situation        ; 0-100: low = bad, high = good
  memory                ; list of purchases heard about: [ who tier tick ]
  fomo-debt?            ; true if a wanted purchase was missed last month (used by buying later)
  last-purchase-tick    ; tick of the most recent nonessential purchase
  last-purchase-tier    ; 1 = low, 2 = medium, 3 = high range, 0 = no purchase yet
]

shops-own [
  essential?            ; true = essential shop, false = nonessential shop
]

;; ============================================================
;;  SETUP
;; ============================================================

to setup
  clear-all
  set ticks-per-month 30
  setup-shops
  setup-households
  setup-network
  update-visuals
  reset-ticks
end

to setup-shops
  create-shops num-essential-shops [
    set essential? true
    set shape "square"
    set color green
    set size 1.5
    move-to one-of patches with [ not any? shops-here ]
  ]
  create-shops num-nonessential-shops [
    set essential? false
    set shape "square"
    set color magenta
    set size 1.5
    move-to one-of patches with [ not any? shops-here ]
  ]
end

to setup-households
  create-households num-households [
    setxy random-xcor random-ycor
    set shape "house"
    set household-size 1 + random 5

    ;; income class: percent-low-income % low, percent-high-income % high, the rest middle
    let r random-float 100
    ifelse r < percent-low-income
      [ set income-class 1 ]
      [ ifelse r < percent-low-income + percent-high-income
          [ set income-class 3 ]
          [ set income-class 2 ] ]
    set color item (income-class - 1) [ 25 45 95 ]   ; orange = low, yellow = middle, sky = high
    set income max list 100 (random-normal (base-income * item (income-class - 1) [ 1 2 3.5 ]) (0.1 * base-income))
    set balance income

    ;; personality traits
    set fomo-susceptibility random-trait mean-fomo-susceptibility
    set integrity random-trait mean-integrity
    set talkativeness random-trait mean-talkativeness
    set fomo-level 0

    ;; life situation
    ifelse life-situation-distribution = "uniform"
      [ set life-situation random-float 100 ]
      [ set life-situation max list 0 min list 100 (random-normal 50 15) ]

    set memory []
    set fomo-debt? false

    ;; TEMPORARY until buying is implemented: some households start with a
    ;; recent purchase so conversations have something to talk about
    ifelse random-float 100 < initial-purchase-percent [
      set last-purchase-tick 0 - random ticks-per-month   ; bought sometime in the last month
      set last-purchase-tier income-class
    ] [
      set last-purchase-tick -1
      set last-purchase-tier 0
    ]
  ]
end

to-report random-trait [ mean-value ]
  report max list 0 min list 1 (random-normal mean-value trait-spread)
end

;; ---------- friendship network ----------

to setup-network
  ifelse network-type = "random"
    [ setup-random-network ]
    [ setup-preferential-network ]
  ask friendships [ set color 4 ]
end

;; every household gets about average-friends random friends
to setup-random-network
  let target-links round (count households * average-friends / 2)
  let tries 0
  while [ count friendships < target-links and tries < target-links * 20 ] [
    set tries tries + 1
    let a one-of households
    let b one-of households
    if a != b [
      ask a [
        if not friendship-neighbor? b
           and count friendship-neighbors < max-friends
           and [ count friendship-neighbors ] of b < max-friends [
          create-friendship-with b
        ]
      ]
    ]
  ]
end

;; preferential attachment: a few households become very popular "hubs"
to setup-preferential-network
  let m max list 1 round (average-friends / 2)
  let placed no-turtles
  foreach sort households [ h ->
    ask h [
      let partners no-turtles
      ifelse count placed <= m [
        set partners placed
      ] [
        while [ count partners < m ] [
          let candidate one-of placed
          ;; picking a random end of a random link favours households with many friends
          if any? friendships and random-float 1 < 0.8 [
            ask one-of friendships [ set candidate one-of both-ends ]
          ]
          set partners (turtle-set partners candidate)
        ]
      ]
      create-friendships-with partners
    ]
    set placed (turtle-set placed h)
  ]
end

;; ============================================================
;;  GO  (1 tick = 1 day)
;; ============================================================

to go
  move-households
  ;; see-friends-buying   <- to add
  talk
  ;; shop                 <- to add
  decay-fomo
  update-visuals
  tick
  if ticks mod ticks-per-month = 0 [ monthly-update ]
end

to move-households
  ask households [
    rt random 50
    lt random 50
    fd move-speed
  ]
end

to decay-fomo
  ask households [ set fomo-level fomo-level * (1 - fomo-decay) ]
end

to monthly-update
  ask households [
    set balance balance + income   ; spending will be subtracted once buying is added
    forget-old-memories
  ]
  ask friendships [
    if random-float 1 < friendship-decay-chance [
      set ended-friendships ended-friendships + 1
      die
    ]
  ]
end

to forget-old-memories   ; household context
  let cutoff ticks - memory-months * ticks-per-month
  set memory filter [ entry -> item 2 entry >= cutoff ] memory
end

to update-visuals
  ask households [ set size 0.8 + 1.2 * fomo-level ]   ; bigger house = more FOMO
  ask friendships [ set hidden? not show-links? ]
end

;; ============================================================
;;  CONVERSATION INTERACTION
;; ============================================================

to talk
  ask households [
    if random-float 1 < talk-probability [
      let partner find-conversation-partner
      if partner != nobody [ converse-with partner ]
    ]
  ]
end

;; bad life situation -> talks less (x0.5), good -> talks more (x1.5)
to-report talk-probability   ; household context
  report talkativeness * (0.5 + life-situation / 100)
end

;; mostly a friend (anywhere, e.g. by phone); rarely a nearby stranger
to-report find-conversation-partner   ; household context
  let strangers other households in-radius talk-radius with [ not friendship-neighbor? myself ]
  if random-float 1 < stranger-talk-chance and any? strangers [
    report one-of strangers
  ]
  if any? friendship-neighbors [ report one-of friendship-neighbors ]
  report nobody
end

to converse-with [ partner ]   ; household context
  set total-conversations total-conversations + 1
  let stranger? not friendship-neighbor? partner
  if stranger? [ set stranger-conversations stranger-conversations + 1 ]

  ;; both sides may mention their latest purchase
  let me self
  let raised-partner? try-mention-to partner
  let raised-me? [ try-mention-to me ] of partner
  if raised-partner? or raised-me? [
    set fomo-raising-conversations fomo-raising-conversations + 1
  ]

  if stranger? [ maybe-befriend partner ]
end

;; speaker context: maybe mention the latest purchase to the listener
;; reports true if the listener's FOMO rose by more than fomo-threshold
to-report try-mention-to [ listener ]
  if not has-recent-purchase? [ report false ]
  if random-float 1 >= mention-probability [ report false ]
  set mentions mentions + 1

  let speaker self
  let gain 0
  ask listener [
    let news (list [ who ] of speaker [ last-purchase-tier ] of speaker [ last-purchase-tick ] of speaker)
    ;; hearing the same news twice adds no new FOMO
    if not member? news memory [
      set memory lput news memory
      set gain fomo-gain-from speaker hearing-weight
      set fomo-level min list 1 (fomo-level + gain)
    ]
  ]
  report gain > fomo-threshold
end

to-report has-recent-purchase?   ; household context
  report last-purchase-tier > 0
         and ticks - last-purchase-tick < memory-months * ticks-per-month
end

;; fresher and more expensive purchases are mentioned more often
to-report mention-probability   ; household context (speaker)
  let age ticks - last-purchase-tick
  let recency 1 - age / (memory-months * ticks-per-month)
  let tier-boost 0.5 + 0.25 * last-purchase-tier   ; low 0.75, medium 1.0, high 1.25
  report max list 0 min list 1 (mention-chance * recency * tier-boost)
end

;; listener context: how much FOMO a purchase by the speaker creates
;; integrity filters it, and a richer speaker hits harder (upward comparison)
to-report fomo-gain-from [ speaker weight ]
  if not fomo-on? [ report 0 ]
  let class-difference [ income-class ] of speaker - income-class
  let comparison max list 0.25 (1 + class-comparison-weight * class-difference)
  report weight * fomo-susceptibility * (1 - integrity) * comparison
end

;; a conversation with a stranger can become a friendship (more likely within the same class)
to maybe-befriend [ partner ]   ; household context
  let chance new-friend-chance
  if [ income-class ] of partner = income-class [ set chance min list 1 (chance * 2) ]
  if random-float 1 < chance
     and count friendship-neighbors < max-friends
     and [ count friendship-neighbors ] of partner < max-friends [
    create-friendship-with partner [ set color 4 ]
    set new-friendships new-friendships + 1
  ]
end

;; ============================================================
;;  REPORTERS FOR MONITORS AND PLOTS
;; ============================================================

to-report month
  report floor (ticks / ticks-per-month)
end

to-report mean-fomo-of-class [ c ]
  let group households with [ income-class = c ]
  ifelse any? group [ report mean [ fomo-level ] of group ] [ report 0 ]
end

to-report recent-buyers
  report count households with [ has-recent-purchase? ]
end
@#$#@#$#@
GRAPHICS-WINDOW
400
10
837
448
-1
-1
13.0
1
10
1
1
1
0
1
1
1
-16
16
-16
16
1
1
1
ticks
30.0

BUTTON
10
10
100
43
setup
setup
NIL
1
T
OBSERVER
NIL
NIL
NIL
NIL
1

BUTTON
105
10
195
43
go
go
T
1
T
OBSERVER
NIL
NIL
NIL
NIL
0

BUTTON
10
48
195
81
go one month
repeat ticks-per-month [ go ]
NIL
1
T
OBSERVER
NIL
NIL
NIL
NIL
0

SLIDER
10
90
195
123
num-households
num-households
10
500
150.0
10
1
NIL
HORIZONTAL

SLIDER
10
125
195
158
num-essential-shops
num-essential-shops
1
20
5.0
1
1
NIL
HORIZONTAL

SLIDER
10
160
195
193
num-nonessential-shops
num-nonessential-shops
1
30
10.0
1
1
NIL
HORIZONTAL

SLIDER
10
195
195
228
percent-low-income
percent-low-income
0
100
40.0
1
1
%
HORIZONTAL

SLIDER
10
230
195
263
percent-high-income
percent-high-income
0
100
20.0
1
1
%
HORIZONTAL

SLIDER
10
265
195
298
base-income
base-income
500
3000
1000.0
50
1
NIL
HORIZONTAL

SLIDER
10
300
195
333
move-speed
move-speed
0
2
0.5
0.1
1
NIL
HORIZONTAL

CHOOSER
10
338
195
383
life-situation-distribution
life-situation-distribution
"uniform" "normal"
0

CHOOSER
10
388
195
433
network-type
network-type
"random" "preferential"
0

SLIDER
10
438
195
471
average-friends
average-friends
1
20
5.0
1
1
NIL
HORIZONTAL

SLIDER
10
473
195
506
max-friends
max-friends
1
30
12.0
1
1
NIL
HORIZONTAL

SLIDER
10
508
195
541
initial-purchase-percent
initial-purchase-percent
0
100
20.0
1
1
%
HORIZONTAL

SWITCH
10
546
195
579
fomo-on?
fomo-on?
0
1
-1000

SWITCH
10
584
195
617
show-links?
show-links?
0
1
-1000

SLIDER
200
10
390
43
mean-fomo-susceptibility
mean-fomo-susceptibility
0
1
0.5
0.05
1
NIL
HORIZONTAL

SLIDER
200
45
390
78
mean-integrity
mean-integrity
0
1
0.5
0.05
1
NIL
HORIZONTAL

SLIDER
200
80
390
113
mean-talkativeness
mean-talkativeness
0
1
0.3
0.05
1
NIL
HORIZONTAL

SLIDER
200
115
390
148
trait-spread
trait-spread
0
0.3
0.15
0.01
1
NIL
HORIZONTAL

SLIDER
200
160
390
193
stranger-talk-chance
stranger-talk-chance
0
0.2
0.05
0.01
1
NIL
HORIZONTAL

SLIDER
200
195
390
228
talk-radius
talk-radius
1
10
3.0
1
1
NIL
HORIZONTAL

SLIDER
200
230
390
263
new-friend-chance
new-friend-chance
0
1
0.2
0.05
1
NIL
HORIZONTAL

SLIDER
200
265
390
298
friendship-decay-chance
friendship-decay-chance
0
0.1
0.01
0.005
1
NIL
HORIZONTAL

SLIDER
200
310
390
343
mention-chance
mention-chance
0
1
0.5
0.05
1
NIL
HORIZONTAL

SLIDER
200
345
390
378
hearing-weight
hearing-weight
0
0.5
0.1
0.01
1
NIL
HORIZONTAL

SLIDER
200
380
390
413
class-comparison-weight
class-comparison-weight
0
1
0.5
0.05
1
NIL
HORIZONTAL

SLIDER
200
415
390
448
fomo-decay
fomo-decay
0
0.1
0.01
0.005
1
NIL
HORIZONTAL

SLIDER
200
450
390
483
fomo-threshold
fomo-threshold
0
0.05
0.005
0.001
1
NIL
HORIZONTAL

SLIDER
200
485
390
518
memory-months
memory-months
1
12
3.0
1
1
NIL
HORIZONTAL

MONITOR
400
455
505
500
Month
month
0
1
11

MONITOR
510
455
615
500
Conversations
total-conversations
0
1
11

MONITOR
620
455
725
500
Mentions
mentions
0
1
11

MONITOR
730
455
837
500
FOMO-raising
fomo-raising-conversations
0
1
11

MONITOR
400
505
505
550
New friendships
new-friendships
0
1
11

MONITOR
510
505
615
550
Ended friendships
ended-friendships
0
1
11

MONITOR
620
505
725
550
Mean FOMO
mean [ fomo-level ] of households
3
1
11

MONITOR
730
505
837
550
Recent buyers
recent-buyers
0
1
11

PLOT
845
10
1145
180
Average FOMO by income class
ticks
FOMO level
0.0
10.0
0.0
0.2
true
true
"" ""
PENS
"all" 1.0 0 -16777216 true "" "plot mean [ fomo-level ] of households"
"low" 1.0 0 -955883 true "" "plot mean-fomo-of-class 1"
"middle" 1.0 0 -1184463 true "" "plot mean-fomo-of-class 2"
"high" 1.0 0 -11221820 true "" "plot mean-fomo-of-class 3"

PLOT
845
185
1145
355
FOMO distribution
FOMO level
households
0.0
1.05
0.0
10.0
true
false
"" ""
PENS
"default" 1.0 1 -2674135 true "set-plot-x-range 0 1.05\nset-histogram-num-bars 21" "histogram [ fomo-level ] of households"

PLOT
845
360
1145
530
Conversations (cumulative)
ticks
count
0.0
10.0
0.0
10.0
true
true
"" ""
PENS
"mentions" 1.0 0 -13345367 true "" "plot mentions"
"FOMO-raising" 1.0 0 -2674135 true "" "plot fomo-raising-conversations"

PLOT
845
535
1145
705
Average number of friends
ticks
friends
0.0
10.0
0.0
10.0
true
false
"" ""
PENS
"default" 1.0 0 -10899396 true "" "plot mean [ count friendship-neighbors ] of households"

TEXTBOX
10
625
390
700
Houses = households (orange low, yellow middle, sky high income; bigger = more FOMO). Green squares = essential shops, magenta = nonessential.
11
0.0
1

@#$#@#$#@
## WHAT IS IT?

A starter model for the question: *Does unnecessary buying (buying nonessential goods) come from fear of missing out (FOMO) in your community?*

Households move around, talk with friends (and rarely with strangers), mention their recent purchases, and get FOMO from what they hear. Shops are placed in the world but are not used yet.

## WHAT IS IMPLEMENTED

- Households with all attributes: household size, income class, income, balance, FOMO susceptibility (trait), FOMO level (state), integrity, talkativeness, life situation, memory, FOMO debt, last purchase.
- Shops: essential or nonessential.
- Friendship network: random or preferential (a few popular households).
- Conversation: each tick a household starts a conversation with probability talkativeness x (0.5 + life-situation / 100). The partner is usually a friend; with stranger-talk-chance it is a nearby stranger.
- Each side may mention its latest purchase. The chance falls as the purchase gets older and rises for higher-range purchases.
- FOMO gain for the listener = hearing-weight x susceptibility x (1 - integrity) x class comparison. A richer speaker creates more FOMO than an equal one.
- The same news heard twice adds no FOMO (memory). Memories older than memory-months are forgotten each month.
- A stranger conversation can become a friendship (twice as likely within the same income class), up to max-friends.
- FOMO decays every tick; friendships can end each month.

## STILL TO ADD

- Seeing a friend buy (stronger than hearing)
- Buying (essentials first, then nonessentials), FOMO dropping after a purchase, FOMO debt
- Shop promotion (aggressive / passive) through its own ad-pressure variable

Until buying exists, initial-purchase-percent gives some households a purchase at the start so conversations have something to spread. Those purchases fade out after memory-months.

## HOW TO USE IT

Press **setup**, then **go** (runs continuously) or **go one month** (30 ticks). Turn **fomo-on?** off for the baseline: conversations still happen but nobody gains FOMO.

If percent-low-income + percent-high-income is over 100, there are no middle-income households.
@#$#@#$#@
default
true
0
Polygon -7500403 true true 150 5 40 250 150 205 260 250

house
false
0
Rectangle -7500403 true true 45 120 255 285
Rectangle -16777216 true false 120 210 180 285
Polygon -7500403 true true 15 120 150 15 285 120
Line -16777216 false 30 120 270 120

square
false
0
Rectangle -7500403 true true 30 30 270 270
@#$#@#$#@
NetLogo 6.4.0
@#$#@#$#@
setup
repeat 90 [ go ]
@#$#@#$#@
@#$#@#$#@
@#$#@#$#@
@#$#@#$#@
default
0.0
-0.2 0 0.0 1.0
0.0 1 1.0 0.0
0.2 0 0.0 1.0
link direction
true
0
Line -7500403 true 150 150 90 180
Line -7500403 true 150 150 210 180
@#$#@#$#@
0
@#$#@#$#@
