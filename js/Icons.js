.pragma library
// Centralized Nerd Font glyphs and shared geometry constants for Lumenaire.
// Keeping icon code points in one module prevents scattered PUA literals
// across QML views and makes visual adjustments consistent everywhere.

const LIGHTBULB = "\udb80\udf35"      // nf-md-lightbulb (U+F0335)
const LIGHTBULB_OFF = "\udb80\udf36"  // nf-md-lightbulb_off (U+F0336)
const BULB_ON = LIGHTBULB
const BULB_OFF = LIGHTBULB_OFF
const MONITOR = "\udb80\udf79"        // nf-md-monitor (U+F0379)
const FAN = "\udb80\ude10"            // nf-md-fan (U+F0210)
const LED_STRIP = "\udb81\udfd6"      // nf-md-led_strip (U+F07D6)
const RING = "\udb83\ude95"           // nf-md-circle_double (U+F0E95)
const GPU = "\udb82\udcae"            // nf-md-expansion_card (U+F08AE)
const BOARD = "\udb81\ude97"          // nf-md-developer_board (U+F0697)
const RAM = "\udb80\udf5b"            // nf-md-memory (U+F035B)
const PUMP = "\udb81\udd8f"           // nf-md-water_pump (U+F058F)
const AUX_SCREEN = "\udb81\udd02"     // nf-md-television (U+F0502)

const EDIT = "\udb80\udfeb"           // nf-md-pencil (U+F03EB)
const MORE = "\udb80\uddd8"           // nf-md-dots_horizontal (U+F01D8)
const CLOSE = "\udb80\udd56"          // nf-md-close (U+F0156)
const BACK = "\udb80\udc4d"           // nf-md-arrow_left (U+F004D)
const PLUS = "\udb81\udc15"           // nf-md-plus (U+F0415)
const CHECK = "\udb80\udd2c"          // nf-md-check (U+F012C)
const NIGHT = "\udb81\udd94"          // nf-md-weather_night (U+F0594)
const MOON = NIGHT
const DUPLICATE = "\udb80\udd91"      // nf-md-content_duplicate (U+F0191)
const RENAME = "\udb81\udc55"         // nf-md-rename_box (U+F0455)
const TRASH = "\udb82\udde7"          // nf-md-trash_can_outline (U+F09E7)
const DELETE = TRASH
const OVERWRITE = "\udb82\udc18"      // nf-md-file_replace_outline (U+F0818)
const UNDO = "\udb81\udd4c"           // nf-md-undo (U+F054C)
const REFRESH = "\udb81\udc50"        // nf-md-refresh (U+F0450)
const PREVIEWS = "\udb86\uddfe"       // nf-md-image_refresh_outline (U+F19FE)
const LOG = "\udb82\udded"            // nf-md-text_box_outline (U+F09ED)

const SKIP_NEXT = "\udb81\udcad"      // nf-md-skip_next (U+F04AD)
const PLAY = "\udb81\udc0a"           // nf-md-play (U+F040A)
const PAUSE = "\udb80\udfe4"          // nf-md-pause (U+F03E4)
const ARROW_UP = "\udb80\udc5d"       // nf-md-arrow_up (U+F005D)
const ARROW_DOWN = "\udb80\udc45"     // nf-md-arrow_down (U+F0045)
const ARROW_LEFT = BACK
const ARROW_RIGHT = "\udb80\udc54"    // nf-md-arrow_right (U+F0054)
const CHEVRON_RIGHT = "\udb80\udd42"  // nf-md-chevron_right (U+F0142)
const CHEVRON_DOWN = "\udb80\udd40"   // nf-md-chevron_down (U+F0140)
const ROTATE_LEFT = "\udb81\udc65"    // nf-md-rotate_left (U+F0465)
const ROTATE_RIGHT = "\udb81\udc67"   // nf-md-rotate_right (U+F0467)

const ALERT = "\udb80\udc2a"          // nf-md-alert_outline (U+F002A)
const INFO = "\udb80\udefd"           // nf-md-information_outline (U+F02FD)
const WIFI_OFF = "\udb81\uddaa"       // nf-md-wifi_off (U+F05AA)
const IMAGE = "\udb80\udee9"          // nf-md-image (U+F02E9)
const WALLPAPER = IMAGE
const VIDEO = "\udb81\udd67"          // nf-md-video (U+F0567)
const HARDDISK = "\udb80\udeca"       // nf-md-harddisk (U+F02CA)
const PALETTE = "\udb80\udfd8"        // nf-md-palette (U+F03D8)
const DESKTOP = "\udb84\udd04"        // nf-md-monitor_shimmer (U+F1104)
const COPY = "\udb80\udd8f"           // nf-md-content_copy (U+F018F)
const SPARKLE = "\udb81\ude74"        // nf-md-creation (U+F0674)
const SURPRISE = SPARKLE
const DICE = "\udb84\udd56"           // nf-md-dice_multiple (U+F1156)
const EYEDROPPER = "\udb80\ude0a"     // nf-md-eyedropper (U+F020A)
const THERMOMETER = "\udb81\udd0f"    // nf-md-thermometer (U+F050F)
const CPU = "\udb81\ude1a"            // nf-md-chip (U+F061A)
const SEARCH = "\udb80\udf49"         // nf-md-magnify (U+F0349)
const TUNE = "\udb81\ude2e"           // nf-md-tune (U+F062E)
const POWER = "\udb81\udc25"          // nf-md-power (U+F0425)
const CASE = "\udb80\uddc5"           // nf-md-desktop_tower (U+F01C5)
const LINK = "\udb80\udf39"           // nf-md-link_variant (U+F0339)
const AGENT = "\udb85\ude7a"          // nf-md-robot_outline (U+F167A)
const PACKAGE = "\udb80\udfd6"        // nf-md-package_variant (U+F03D6)
const OMARCHY = "\ue900"              // Omarchy's own mark, in the "omarchy" family (OMARCHY_FAMILY)
const OMARCHY_FAMILY = "omarchy"

const PANEL_WIDTH = 660
const PANEL_MAX_HEIGHT = 760
const WIDE_WIDTH = 560
const NARROW_WIDTH = 400
const PREVIEW_ASPECT = 267 / 684
const ROW_GLYPH = 20                  // every row's glyph sits centred in this column, so their words line up
