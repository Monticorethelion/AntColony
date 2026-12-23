class_name UiColors
## The colours every sheet, label and message shares. One meaning each; use these instead of a new literal.
## (Resource colours live in EconIcons.COLOR, job colours in JobsDef.COLOR, caste accents in Castes.)

const TEXT := Color(1, 0.95, 0.86)     ## anything to read
const GOLD := Color("f2c544")          ## the main action, the goal, the Queen
const GOOD := Color("9be07e")          ## done, affordable, safe
const BAD := Color("ff8a6a")           ## missing, refused, danger
const WATER := Color("8fd0ff")         ## rain, floods, water tools
const AMBER := Color("ffb347")         ## a warning that can wait
const LILAC := Color("c9b8ff")         ## settings

# Shades of the same meanings
const MUTED := Color(0.85, 0.78, 0.68)          ## secondary lines, hints
const CREAM := Color("e8dcc0")                  ## quiet marks and icons on dark ground
const DIM := Color(0.55, 0.5, 0.45)             ## locked or switched off
const HONEY := Color(1, 0.85, 0.45)             ## headings, highlights, a pulsing "look here"
const SHINE := Color(1, 0.92, 0.62)             ## the brightest glint on gold
const GAIN := Color(0.63, 1, 0.5)               ## a number that just went up
const MINT := Color(0.76, 0.98, 0.62)           ## enough of it: text on green
const ALARM := Color(1, 0.42, 0.34)             ## raiders, urgent warnings, a refused tap
const PEACH := Color(1, 0.7, 0.56)              ## not enough of it: text on red
const ICE := Color(0.8, 0.93, 1)                ## text on blue, light on water
const STREAM := Color(0.48, 0.77, 1)            ## the deeper blue of water marks and frames
const LAVA := Color(1, 0.55, 0.17)              ## heat, lava, fire
const BRASS := Color("8a6a3a")                  ## frames and borders at rest

# Surfaces (use with an alpha: Color(UiColors.SHEET, 0.95))
const SHEET := Color(0.08, 0.06, 0.05)          ## sheets, cards, message pills
const RAISED := Color(0.16, 0.12, 0.09)         ## a button or row on a sheet
const EDGE := Color(0.05, 0.035, 0.025)         ## dark outline round text and icons
const INK := Color(0.16, 0.09, 0.02)            ## text on gold
