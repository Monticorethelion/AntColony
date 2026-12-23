class_name UiColors
## The colours every sheet, label and message shares. One meaning each; use these instead of a new literal.
## (Resource colours live in EconIcons.COLOR, job colours by id in JobsDef.COLOR, caste accents in Castes.)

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
const TRIM := Color("e8b04a")                   ## frames of sheets and of buttons to press
const LEAF := Color("86d46b")                   ## switched on, building
const ASH := Color(0.72, 0.66, 0.58)            ## text and marks of something locked, still readable
const STONE := Color(0.34, 0.31, 0.28)          ## frames of something locked or switched off
const COPPER := Color("f0a050")                 ## the first Mandibles' ground
const VIOLET := Color("b9a2f5")                 ## the third's
const JADE := Color("7fd8c0")                   ## the fourth's

# Surfaces (use with an alpha: Color(UiColors.SHEET, 0.95))
const SHEET := Color(0.08, 0.06, 0.05)          ## sheets, cards, message pills
const RAISED := Color(0.16, 0.12, 0.09)         ## a button or row on a sheet
const EDGE := Color(0.05, 0.035, 0.025)         ## dark outline round text and icons
const INK := Color(0.16, 0.09, 0.02)            ## text on gold
const BUTTON := Color("3a2a1e")                 ## a button or card to press
const EMBER := Color("6a3a16")                  ## a button that acts now
const BUY := Color("35761f")                    ## the button that spends: Buy, Evolve, Lay egg
const BUY_DOWN := Color("2b6119")               ## ... under a finger
const BUY_EDGE := Color("1d4212")               ## its lower edge
const YES_BG := Color(0.2, 0.34, 0.14)          ## behind an amount that is enough, a job done
const NO_BG := Color(0.38, 0.09, 0.07)          ## behind an amount that is missing, a warning
const SEA := Color(0.2, 0.5, 0.75)              ## the button that answers a storm
const HOT := Color(0.62, 0.16, 0.1)             ## a button that throws something away, asked twice
const WATER_BG := Color(0.05, 0.16, 0.28)       ## behind water news and water tools
const SLATE := Color(0.35, 0.45, 0.55)          ## frames of water tools at rest

# The jobs, and the tools and marks that belong to them
const DIG := Color("f2a33a")
const HAUL := Color("4fc6e0")
const GUARD := Color("ec5f5f")
const SPARE := Color("b3aca3")
const CLEAR := Color("c9b8b0")
const CREWS := Color("e0734a")
