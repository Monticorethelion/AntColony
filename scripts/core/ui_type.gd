class_name UiType
## The text sizes every sheet, label and message shares, before GameSettings.fs() grows them for players
## who asked for larger text. Pick by what the text is, not by what fits; EconDraw.fit() shrinks a line
## that is too long. (Text painted in the world, which zooms, is WORLD.)

const SMALL := 21      ## the smallest there is (12 sp on a phone 411 dp wide): notes, counters on marks
const BODY := 22       ## anything to read
const LEAD := 24       ## messages, amounts, the line that matters on a card
const LABEL := 28      ## buttons, names of things
const HEAD := 32       ## headings inside a sheet, big buttons
const TITLE := 40      ## the name of a sheet or card
const HERO := 60       ## one word that fills the screen
const WORLD := 11      ## in the world: about 24 on screen at the usual zoom
