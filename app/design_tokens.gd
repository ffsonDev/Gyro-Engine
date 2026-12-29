## Single source of truth for the dark minimal design language.
##
## Every screen, dock and dialog pulls colours, radii, spacing and animation
## durations from here, so a palette change propagates everywhere. Values are
## raw design units: font sizes and control sizes must still go through
## [method GyroUI.fs] / [method GyroUI.sz] to pick up the UI scale, while
## spacing constants are used as-is.
class_name DesignTokens
extends RefCounted

#region Surfaces & borders

## Window / viewport background.
const COLOR_SURFACE := Color(0.059, 0.067, 0.082)
## Panels, docks, cards.
const COLOR_SURFACE_1 := Color(0.102, 0.114, 0.141)
## Hover state and raised rows.
const COLOR_SURFACE_2 := Color(0.141, 0.157, 0.192)
const COLOR_BORDER := Color(0.180, 0.200, 0.239)

#endregion

#region Text

const COLOR_TEXT_PRIMARY := Color(0.961, 0.969, 0.980)
const COLOR_TEXT_SECONDARY := Color(0.616, 0.639, 0.686)
## Hints, captions, disabled labels.
const COLOR_TEXT_MUTED := Color(0.420, 0.447, 0.502)

#endregion

#region Accent & semantic

## The accent is intentionally white: the design is monochrome, colour is
## reserved for block types and semantic states.
const COLOR_ACCENT := Color(1.0, 1.0, 1.0)
const COLOR_ACCENT_HOVER := Color(0.92, 0.92, 0.92)
## Selection highlight laid over any surface.
const COLOR_ACCENT_SOFT := Color(1.0, 1.0, 1.0, 0.08)
const COLOR_ACCENT_PRESSED := Color(0.85, 0.85, 0.85)
const COLOR_SUCCESS := Color(0.063, 0.725, 0.506)
const COLOR_WARNING := Color(0.961, 0.620, 0.043)
const COLOR_ERROR := Color(0.937, 0.267, 0.267)

#endregion

#region Radii

const RADIUS_SM := 8
const RADIUS_MD := 12
const RADIUS_LG := 16
const RADIUS_XL := 20
## Anything above half the control height reads as a pill.
const RADIUS_FULL := 999

#endregion

#region Spacing

const SPACING_XS := 4
const SPACING_SM := 8
const SPACING_MD := 16
const SPACING_LG := 24
const SPACING_XL := 32

#endregion

#region Typography (base sizes, scale via GyroUI.fs)

const FONT_DISPLAY := 32
const FONT_TITLE := 22
const FONT_BODY := 16
const FONT_CAPTION := 13
const FONT_MICRO := 11

#endregion

#region Animation durations

const ANIM_FAST := 0.12
const ANIM_NORMAL := 0.22
const ANIM_SLOW := 0.28
## Reserved for overshoot/spring curves.
const ANIM_SPRING := 0.35

#endregion

#region Legacy panel tokens

## Older glass/panel surfaces kept for screens not yet migrated to DialogStyles.
const PANEL_BG := Color(0.12, 0.13, 0.15)
const PANEL_BORDER := Color(0.22, 0.24, 0.28)
## Alias kept so legacy button styling compiles unchanged.
const COLOR_BUTTON_BORDER := PANEL_BG
const GRADIENT_BG_CENTER := Color(0.12, 0.14, 0.18)
const GRADIENT_BG_EDGE := Color(0.06, 0.07, 0.09, 1.0)

#endregion
