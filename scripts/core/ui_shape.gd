class_name UiShape
## Corner sizes and the widest page, shared by every sheet, card and button. (Panels take these as their radius.)

const BAR := 6.0       ## thin bars
const CHIP := 12.0     ## tags, small buttons, one-line notes
const CARD := 18.0     ## cards, rows and buttons
const SHEET := 24.0    ## sheets, pages and pop-up cards
const PILL := 99.0     ## round ends, whatever the height

const MAX_W := 960.0   ## on a very wide screen sheets and panels stop growing and sit in the middle

## What a page as wide as the screen leaves free at each side so that it is no wider than MAX_W.
static func margin(screen_w: float) -> float:
	return maxf(0.0, (screen_w - MAX_W) * 0.5)
