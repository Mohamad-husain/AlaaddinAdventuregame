"""Procedural pixel-art, portrait, arena parallax, tileset, VFX, and audio generator
for Aladdin: Battle of Agrabah (Phase 1).
All generated assets are 100% original and deterministic (CC0 / Project-Owned).
"""
import math
import os
import random
import struct
import wave
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHAR_DIR = os.path.join(ROOT, "assets", "characters")
ARENA_DIR = os.path.join(ROOT, "assets", "arenas")
TILESET_DIR = os.path.join(ROOT, "assets", "tilesets")
EFFECT_DIR = os.path.join(ROOT, "assets", "effects")
UI_DIR = os.path.join(ROOT, "assets", "ui")
AUDIO_DIR = os.path.join(ROOT, "assets", "audio")

for d in [
    CHAR_DIR,
    os.path.join(CHAR_DIR, "aladdin"),
    os.path.join(CHAR_DIR, "jafar"),
    os.path.join(CHAR_DIR, "genie"),
    os.path.join(CHAR_DIR, "jasmine"),
    ARENA_DIR,
    TILESET_DIR,
    EFFECT_DIR,
    UI_DIR,
    AUDIO_DIR,
]:
    os.makedirs(d, exist_ok=True)


def hex_rgba(h: str, a: int = 255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def lerp_col(c1, c2, t: float):
    t = max(0.0, min(1.0, t))
    return (
        int(c1[0] + (c2[0] - c1[0]) * t),
        int(c1[1] + (c2[1] - c1[1]) * t),
        int(c1[2] + (c2[2] - c1[2]) * t),
        int(c1[3] + (c2[3] - c1[3]) * t),
    )


PAL = {
    "trans": (0, 0, 0, 0),
    "outline": hex_rgba("#120E1E"),
    "navy_dark": hex_rgba("#0B1021"),
    "navy": hex_rgba("#16203C"),
    "navy_mid": hex_rgba("#24335C"),
    "gold_bright": hex_rgba("#FFF099"),
    "gold": hex_rgba("#F2B63D"),
    "gold_dark": hex_rgba("#A86B14"),
    "purple_bright": hex_rgba("#C77DFF"),
    "purple": hex_rgba("#7B2CBF"),
    "purple_dark": hex_rgba("#3C096C"),
    "turq_bright": hex_rgba("#72F7EA"),
    "turq": hex_rgba("#25B5A6"),
    "turq_dark": hex_rgba("#106964"),
    "crimson_bright": hex_rgba("#FF6B6B"),
    "crimson": hex_rgba("#C9182B"),
    "crimson_dark": hex_rgba("#6A040F"),
    "black_robe": hex_rgba("#1C1A27"),
    "black_robe_hi": hex_rgba("#353147"),
    "genie_bright": hex_rgba("#7CE8FF"),
    "genie_blue": hex_rgba("#1FA2FF"),
    "genie_dark": hex_rgba("#0A4F8C"),
    "skin_warm": hex_rgba("#E0A070"),
    "skin_shadow": hex_rgba("#B37246"),
    "skin_pale": hex_rgba("#D6A27E"),
    "white": hex_rgba("#FFFDF5"),
    "cream": hex_rgba("#EADBC8"),
    "sand_light": hex_rgba("#F4D89B"),
    "sand": hex_rgba("#DEB368"),
    "sand_dark": hex_rgba("#9E7132"),
    "sand_shadow": hex_rgba("#6E4B1E"),
    "marble_light": hex_rgba("#FAF1DF"),
    "marble": hex_rgba("#E6D4B5"),
    "marble_dark": hex_rgba("#B0956B"),
    "basalt_light": hex_rgba("#4E4B66"),
    "basalt": hex_rgba("#322F45"),
    "basalt_dark": hex_rgba("#1B1929"),
    "crystal_bright": hex_rgba("#80FFEA"),
    "crystal": hex_rgba("#2EC4B6"),
    "crystal_purple": hex_rgba("#B565F7"),
    "steel_light": hex_rgba("#E2ECFA"),
    "steel": hex_rgba("#8FA3BF"),
    "steel_dark": hex_rgba("#495870"),
}


# ---------------------------------------------------------------------------
# Articulated Pixel-Art Character Sprite Sheet Generator (64x64 per frame, 8x6)
# ---------------------------------------------------------------------------
# Frame layout (8 cols x 6 rows = 48 cells, 512x384):
# Row 0: idle (0..3), walk_forward (4..7)
# Row 1: walk_backward (8..11), jump (12..13), fall (14..15)
# Row 2: land (16..17), crouch (18..19), dash (20..21), block (22..23)
# Row 3: light_attack (24..27), heavy_attack (28..31)
# Row 4: special (32..35), hit (36..37), recovery (38..39)
# Row 5: victory (40..43), defeat (44..47)

CHAR_SPECS = {
    "aladdin": {
        "primary": PAL["purple"],
        "primary_hi": PAL["purple_bright"],
        "primary_dark": PAL["purple_dark"],
        "secondary": PAL["white"],
        "accent": PAL["gold"],
        "accent_hi": PAL["gold_bright"],
        "skin": PAL["skin_warm"],
        "hair": hex_rgba("#241926"),
        "aura": PAL["turq_bright"],
        "weapon": "scimitar",
        "headwear": "turban_feather",
        "floating": False,
    },
    "jafar": {
        "primary": PAL["crimson"],
        "primary_hi": PAL["crimson_bright"],
        "primary_dark": PAL["crimson_dark"],
        "secondary": PAL["black_robe"],
        "accent": PAL["gold"],
        "accent_hi": PAL["gold_bright"],
        "skin": PAL["skin_pale"],
        "hair": hex_rgba("#121018"),
        "aura": PAL["crimson_bright"],
        "weapon": "staff",
        "headwear": "sorcerer_hat",
        "floating": False,
    },
    "genie": {
        "primary": PAL["genie_blue"],
        "primary_hi": PAL["genie_bright"],
        "primary_dark": PAL["genie_dark"],
        "secondary": PAL["genie_bright"],
        "accent": PAL["gold"],
        "accent_hi": PAL["gold_bright"],
        "skin": PAL["genie_blue"],
        "hair": hex_rgba("#09244A"),
        "aura": PAL["genie_bright"],
        "weapon": "orb",
        "headwear": "topknot",
        "floating": True,
    },
    "jasmine": {
        "primary": PAL["turq"],
        "primary_hi": PAL["turq_bright"],
        "primary_dark": PAL["turq_dark"],
        "secondary": PAL["gold"],
        "accent": PAL["gold_bright"],
        "accent_hi": PAL["white"],
        "skin": PAL["skin_warm"],
        "hair": hex_rgba("#1B1424"),
        "aura": PAL["turq_bright"],
        "weapon": "chakram",
        "headwear": "tiara",
        "floating": False,
    },
}


def draw_thick_line(draw: ImageDraw.ImageDraw, p0, p1, color, width=3):
    draw.line([p0, p1], fill=color, width=width)
    r = max(1, width // 2)
    for px, py in (p0, p1):
        draw.ellipse([px - r, py - r, px + r, py + r], fill=color)


def draw_outlined_circle(draw: ImageDraw.ImageDraw, cx, cy, r, fill, outline=PAL["outline"]):
    draw.ellipse([cx - r - 1, cy - r - 1, cx + r + 1, cy + r + 1], fill=outline)
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill)


def add_pixel_outline(img: Image.Image, outline_col=PAL["outline"]):
    w, h = img.size
    src = img.load()
    out = img.copy()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0:
                has_neighbor = False
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 128:
                        has_neighbor = True
                        break
                if has_neighbor:
                    dst[x, y] = outline_col
    return out


def render_character_frame(spec: dict, anim_name: str, frame_idx: int) -> Image.Image:
    # Draw on 64x64 canvas, character faces RIGHT by default.
    canvas = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)

    # Pose defaults (coordinates in 64x64, feet near y=58)
    cx = 31
    hip_y = 40
    torso_lean = 0
    bob = 0
    leg_l = (-4, 57)
    leg_r = (5, 57)
    arm_back = (-8, 35)
    arm_front = (10, 34)
    head_offset = (0, 0)
    squash_y = 0
    weapon_mode = "rest"  # rest, slash_light, slash_heavy, staff_cast, block, victory, none
    aura_alpha = 0
    hit_flash = False
    kneel = False

    t = frame_idx
    if anim_name == "idle":
        bob = [0, -1, -2, -1][t % 4]
        if spec["floating"]:
            bob = [-2, -4, -3, -1][t % 4]
        arm_front = (10, 33 + bob)
        arm_back = (-9, 34 + bob)
    elif anim_name == "walk_forward":
        stride = [(-6, 57), (6, 56), (5, 57), (-5, 56)]
        stride_b = [(6, 57), (-5, 56), (-6, 57), (5, 56)]
        leg_l = stride[t % 4]
        leg_r = stride_b[t % 4]
        torso_lean = 2
        bob = [0, -2, 0, -2][t % 4]
        arm_front = (11 + (2 if t % 2 == 0 else -1), 33 + bob)
        arm_back = (-10 + (-2 if t % 2 == 0 else 2), 34 + bob)
    elif anim_name == "walk_backward":
        stride = [(5, 57), (-5, 56), (-6, 57), (5, 56)]
        stride_b = [(-5, 57), (6, 56), (5, 57), (-6, 56)]
        leg_l = stride[t % 4]
        leg_r = stride_b[t % 4]
        torso_lean = -2
        bob = [0, -1, 0, -1][t % 4]
        arm_front = (9, 32 + bob)
        arm_back = (-8, 33 + bob)
    elif anim_name == "jump":
        bob = -7 if t == 0 else -11
        leg_l = (-5, 49 + bob // 2)
        leg_r = (6, 47 + bob // 2)
        arm_front = (9, 25 + bob)
        arm_back = (-9, 27 + bob)
    elif anim_name == "fall":
        bob = -6 if t == 0 else -3
        leg_l = (-6, 51)
        leg_r = (6, 53)
        arm_front = (12, 26 + bob)
        arm_back = (-11, 25 + bob)
    elif anim_name == "land":
        bob = 4 if t == 0 else 1
        squash_y = 3 if t == 0 else 1
        leg_l = (-7, 57)
        leg_r = (7, 57)
        arm_front = (11, 38)
        arm_back = (-10, 38)
    elif anim_name == "crouch":
        bob = 9 + (t % 2)
        squash_y = 6
        leg_l = (-7, 57)
        leg_r = (6, 57)
        arm_front = (10, 41)
        arm_back = (-8, 42)
    elif anim_name == "dash":
        torso_lean = 7
        bob = -1
        leg_l = (-12, 55)
        leg_r = (9, 55)
        arm_front = (14, 32)
        arm_back = (-14, 34)
        aura_alpha = 130
    elif anim_name == "block":
        torso_lean = -2
        bob = 2
        leg_l = (-6, 57)
        leg_r = (5, 57)
        arm_front = (8, 29)
        arm_back = (4, 32)
        weapon_mode = "block"
        aura_alpha = 140
    elif anim_name == "light_attack":
        if t == 0:
            torso_lean = -2
            arm_front = (4, 30)
        elif t == 1 or t == 2:
            torso_lean = 4
            arm_front = (18, 29)
            weapon_mode = "slash_light"
        else:
            torso_lean = 2
            arm_front = (13, 33)
        leg_l = (-6, 57)
        leg_r = (8, 57)
    elif anim_name == "heavy_attack":
        if t == 0:
            torso_lean = -4
            arm_front = (-4, 22)
            bob = -1
        elif t == 1:
            torso_lean = 6
            arm_front = (20, 27)
            weapon_mode = "slash_heavy"
            aura_alpha = 170
        elif t == 2:
            torso_lean = 5
            arm_front = (19, 34)
            weapon_mode = "slash_heavy"
            aura_alpha = 110
        else:
            torso_lean = 2
            arm_front = (12, 34)
        leg_l = (-7, 57)
        leg_r = (10, 57)
    elif anim_name == "special":
        aura_alpha = 200
        if t == 0:
            bob = -2
            arm_front = (2, 26)
            arm_back = (-6, 26)
        elif t in (1, 2):
            torso_lean = 5
            bob = -2
            arm_front = (17, 29)
            arm_back = (10, 31)
            weapon_mode = "staff_cast"
        else:
            torso_lean = 2
            arm_front = (13, 32)
        leg_l = (-6, 57)
        leg_r = (7, 57)
    elif anim_name == "hit":
        torso_lean = -5 if t == 0 else -3
        bob = 2
        head_offset = (-3, 1)
        arm_front = (4, 38)
        arm_back = (-11, 29)
        leg_l = (-7, 57)
        leg_r = (4, 57)
        hit_flash = (t == 0)
    elif anim_name == "recovery":
        torso_lean = -2 if t == 0 else 0
        bob = 3 if t == 0 else 1
        arm_front = (8, 35)
        arm_back = (-8, 35)
    elif anim_name == "victory":
        bob = [-2, -4, -3, -2][t % 4]
        arm_front = (9, 17 + bob)
        arm_back = (-9, 22 + bob)
        weapon_mode = "victory"
        aura_alpha = 160
    elif anim_name == "defeat":
        kneel = True
        bob = 10 + min(t, 2) * 3
        torso_lean = 4 if t < 2 else 7
        arm_front = (7, 47 + min(t, 2) * 2)
        arm_back = (-6, 48 + min(t, 2) * 2)
        weapon_mode = "none"

    hip_x = cx
    cur_hip_y = hip_y + bob + squash_y // 2
    sh_x = cx + torso_lean
    sh_y = cur_hip_y - (13 - squash_y // 2)
    head_x = sh_x + 1 + head_offset[0]
    head_y = sh_y - 8 + head_offset[1]

    # Aura / glow behind character for specials, dashes, victory
    if aura_alpha > 0:
        ac = spec["aura"]
        aura_col = (ac[0], ac[1], ac[2], aura_alpha // 2)
        d.ellipse([cx - 17, sh_y - 14, cx + 18, cur_hip_y + 16], fill=aura_col)

    # Flowing cape / scarf / genie smoke tail
    if spec["floating"]:
        # Genie floating magical tail instead of legs
        sway = [0, 3, 1, -2][t % 4]
        tail_pts = [
            (hip_x - 5, cur_hip_y),
            (hip_x + 5, cur_hip_y),
            (hip_x + 2 + sway, cur_hip_y + 10),
            (hip_x - 4 + sway, cur_hip_y + 18),
            (hip_x - 8 + sway, cur_hip_y + 12),
        ]
        d.polygon(tail_pts, fill=spec["primary_dark"])
        d.line([(hip_x - 1, cur_hip_y + 2), (hip_x - 3 + sway, cur_hip_y + 15)], fill=spec["primary_hi"], width=2)
    else:
        if not kneel:
            # Back leg & Front leg
            knee_l = (hip_x + leg_l[0] // 2 - 1, (cur_hip_y + leg_l[1]) // 2)
            knee_r = (hip_x + leg_r[0] // 2 + 2, (cur_hip_y + leg_r[1]) // 2)
            pants_col = spec["secondary"] if spec["secondary"] != spec["primary"] else spec["primary_dark"]
            if anim_name in ("walk_forward", "walk_backward", "dash", "jump"):
                draw_thick_line(d, (hip_x - 2, cur_hip_y), knee_l, spec["primary_dark"], 4)
                draw_thick_line(d, knee_l, (cx + leg_l[0], leg_l[1]), pants_col, 4)
                draw_thick_line(d, (hip_x + 2, cur_hip_y), knee_r, pants_col, 4)
                draw_thick_line(d, knee_r, (cx + leg_r[0], leg_r[1]), pants_col, 4)
            else:
                draw_thick_line(d, (hip_x - 2, cur_hip_y), knee_l, pants_col, 4)
                draw_thick_line(d, knee_l, (cx + leg_l[0], leg_l[1]), pants_col, 4)
                draw_thick_line(d, (hip_x + 2, cur_hip_y), knee_r, pants_col, 4)
                draw_thick_line(d, knee_r, (cx + leg_r[0], leg_r[1]), pants_col, 4)
            # Curled Arabian boots
            for fx in (cx + leg_l[0], cx + leg_r[0]):
                fy = leg_l[1] if fx == cx + leg_l[0] else leg_r[1]
                d.rectangle([fx - 3, fy - 2, fx + 4, fy + 1], fill=spec["accent_hi"] if spec == CHAR_SPECS["jasmine"] else PAL["gold_dark"])
                d.rectangle([fx + 3, fy - 3, fx + 5, fy], fill=spec["accent"])
        else:
            # Kneeling defeat pose
            d.ellipse([cx - 10, 52, cx + 10, 59], fill=spec["primary_dark"])

    # Jafar flowing dark cape behind torso
    if spec["headwear"] == "sorcerer_hat":
        cape_pts = [
            (sh_x - 4, sh_y),
            (sh_x - 13, cur_hip_y + 13),
            (sh_x + 3, cur_hip_y + 13),
            (sh_x + 3, sh_y + 2),
        ]
        d.polygon(cape_pts, fill=PAL["crimson_dark"])

    # Back arm
    draw_thick_line(d, (sh_x - 3, sh_y + 2), (cx + arm_back[0], arm_back[1]), spec["skin"], 3)

    # Torso / Tunic / Robe
    torso_w = 7 if spec["floating"] else 5
    d.polygon([
        (sh_x - torso_w, sh_y),
        (sh_x + torso_w, sh_y),
        (hip_x + 5, cur_hip_y + 1),
        (hip_x - 5, cur_hip_y + 1),
    ], fill=spec["primary"])
    # Vest / trim highlight
    d.polygon([
        (sh_x - 2, sh_y + 1),
        (sh_x + 4, sh_y + 1),
        (hip_x + 3, cur_hip_y - 1),
        (hip_x - 1, cur_hip_y - 1),
    ], fill=spec["primary_hi"])
    # Gold sash/belt
    d.rectangle([hip_x - 5, cur_hip_y - 2, hip_x + 5, cur_hip_y + 1], fill=spec["accent"])
    d.rectangle([hip_x, cur_hip_y - 2, hip_x + 3, cur_hip_y + 1], fill=spec["accent_hi"])

    # Head
    draw_outlined_circle(d, head_x, head_y, 6, spec["skin"], outline=PAL["outline"])
    # Eyes (facing right)
    d.rectangle([head_x + 2, head_y - 2, head_x + 4, head_y - 1], fill=PAL["white"])
    d.point((head_x + 4, head_y - 1), fill=PAL["navy_dark"])
    if spec["headwear"] == "sorcerer_hat":
        # Goatee & stern brow
        d.polygon([(head_x + 2, head_y + 4), (head_x + 5, head_y + 8), (head_x + 1, head_y + 6)], fill=spec["hair"])
        d.line([(head_x + 1, head_y - 3), (head_x + 5, head_y - 2)], fill=spec["hair"], width=1)
    elif spec["headwear"] == "tiara":
        # Flowing dark hair
        d.polygon([(head_x - 6, head_y - 2), (head_x - 10, head_y + 9), (head_x - 3, head_y + 7), (head_x - 2, head_y - 3)], fill=spec["hair"])

    # Headwear
    if spec["headwear"] == "turban_feather":
        d.ellipse([head_x - 7, head_y - 10, head_x + 7, head_y - 2], fill=spec["secondary"])
        d.rectangle([head_x - 2, head_y - 11, head_x + 2, head_y - 5], fill=spec["accent"])
        d.line([(head_x, head_y - 11), (head_x - 3, head_y - 15)], fill=spec["primary_hi"], width=2)
    elif spec["headwear"] == "sorcerer_hat":
        d.polygon([(head_x - 7, head_y - 3), (head_x + 7, head_y - 3), (head_x + 2, head_y - 15), (head_x - 4, head_y - 11)], fill=PAL["black_robe"])
        d.rectangle([head_x - 6, head_y - 5, head_x + 6, head_y - 3], fill=PAL["gold"])
        d.point((head_x + 1, head_y - 8), fill=PAL["crimson_bright"])
    elif spec["headwear"] == "topknot":
        d.polygon([(head_x - 2, head_y - 5), (head_x + 1, head_y - 13), (head_x + 3, head_y - 5)], fill=spec["hair"])
        d.rectangle([head_x - 2, head_y - 7, head_x + 2, head_y - 5], fill=PAL["gold"])
        # Golden wristbands
        d.rectangle([cx + arm_front[0] - 2, arm_front[1] - 2, cx + arm_front[0] + 2, arm_front[1]], fill=PAL["gold_bright"])
    elif spec["headwear"] == "tiara":
        d.polygon([(head_x - 5, head_y - 4), (head_x + 6, head_y - 4), (head_x + 1, head_y - 9)], fill=PAL["gold_bright"])
        d.rectangle([head_x, head_y - 7, head_x + 2, head_y - 5], fill=PAL["turq_bright"])

    # Front arm
    hand_pos = (cx + arm_front[0], arm_front[1])
    draw_thick_line(d, (sh_x + 2, sh_y + 2), hand_pos, spec["skin"], 3)
    if spec["headwear"] == "topknot":
        d.rectangle([hand_pos[0] - 2, hand_pos[1] - 2, hand_pos[0] + 2, hand_pos[1] + 1], fill=PAL["gold"])

    # Weapon / Attack / Block / Special overlays
    if weapon_mode == "block":
        # Golden/Turquoise defensive barrier arc
        d.arc([hand_pos[0] - 4, sh_y - 8, hand_pos[0] + 10, cur_hip_y + 6], start=280, end=80, fill=spec["aura"], width=3)
        d.arc([hand_pos[0] - 2, sh_y - 6, hand_pos[0] + 8, cur_hip_y + 4], start=285, end=75, fill=PAL["white"], width=1)
    elif weapon_mode == "slash_light":
        if spec["weapon"] == "scimitar":
            d.line([hand_pos, (hand_pos[0] + 11, hand_pos[1] - 7)], fill=PAL["steel_light"], width=2)
        d.arc([hand_pos[0] - 4, hand_pos[1] - 12, hand_pos[0] + 16, hand_pos[1] + 10], start=285, end=70, fill=spec["aura"], width=3)
    elif weapon_mode == "slash_heavy":
        if spec["weapon"] == "scimitar":
            d.line([hand_pos, (hand_pos[0] + 14, hand_pos[1] - 4)], fill=PAL["gold_bright"], width=3)
        elif spec["weapon"] == "staff":
            d.line([(hand_pos[0] - 8, hand_pos[1] + 8), (hand_pos[0] + 13, hand_pos[1] - 9)], fill=PAL["gold"], width=2)
            draw_outlined_circle(d, hand_pos[0] + 13, hand_pos[1] - 9, 3, PAL["crimson_bright"])
        d.arc([hand_pos[0] - 8, hand_pos[1] - 18, hand_pos[0] + 18, hand_pos[1] + 14], start=270, end=80, fill=spec["accent_hi"], width=4)
        d.arc([hand_pos[0] - 5, hand_pos[1] - 14, hand_pos[0] + 15, hand_pos[1] + 11], start=275, end=75, fill=spec["aura"], width=2)
    elif weapon_mode == "staff_cast":
        draw_outlined_circle(d, hand_pos[0] + 5, hand_pos[1], 5, spec["aura"], outline=PAL["white"])
        draw_outlined_circle(d, hand_pos[0] + 5, hand_pos[1], 2, PAL["white"], outline=spec["aura"])
    elif weapon_mode == "victory":
        draw_outlined_circle(d, hand_pos[0], hand_pos[1] - 4, 4, PAL["gold_bright"], outline=spec["aura"])
    elif weapon_mode == "rest" and spec["weapon"] == "staff":
        d.line([(hand_pos[0] + 1, hand_pos[1] + 14), (hand_pos[0] + 3, hand_pos[1] - 12)], fill=PAL["gold_dark"], width=2)
        draw_outlined_circle(d, hand_pos[0] + 3, hand_pos[1] - 13, 2, PAL["crimson_bright"])

    out = add_pixel_outline(canvas)

    if hit_flash:
        px = out.load()
        for yy in range(64):
            for xx in range(64):
                r, g, b, a = px[xx, yy]
                if a > 0:
                    px[xx, yy] = (min(255, r + 90), min(255, g + 45), min(255, b + 45), a)

    return out


def generate_character_sheet(char_id: str, spec: dict) -> None:
    sheet = Image.new("RGBA", (512, 384), (0, 0, 0, 0))
    sequence = [
        ("idle", 4), ("walk_forward", 4),
        ("walk_backward", 4), ("jump", 2), ("fall", 2),
        ("land", 2), ("crouch", 2), ("dash", 2), ("block", 2),
        ("light_attack", 4), ("heavy_attack", 4),
        ("special", 4), ("hit", 2), ("recovery", 2),
        ("victory", 4), ("defeat", 4),
    ]
    idx = 0
    for anim_name, count in sequence:
        for f in range(count):
            col = idx % 8
            row = idx // 8
            frame_img = render_character_frame(spec, anim_name, f)
            sheet.paste(frame_img, (col * 64, row * 64))
            idx += 1
    out_path = os.path.join(CHAR_DIR, char_id, f"{char_id}_sheet.png")
    sheet.save(out_path)


def generate_character_portrait(char_id: str, spec: dict) -> None:
    img = Image.new("RGBA", (128, 128), PAL["navy_dark"])
    d = ImageDraw.Draw(img)
    # Arabian arch background gradient
    for y in range(128):
        col = lerp_col(PAL["navy_dark"], spec["primary_dark"], y / 128.0)
        d.line([(0, y), (127, y)], fill=col)

    # Decorative golden arch border
    d.rectangle([2, 2, 125, 125], outline=PAL["gold"], width=3)
    d.rectangle([7, 7, 120, 120], outline=spec["aura"], width=1)

    # Stylized bust portrait
    cx, cy = 64, 72
    # Aura behind head
    d.ellipse([22, 18, 106, 102], fill=(spec["aura"][0], spec["aura"][1], spec["aura"][2], 45))
    # Shoulders / Robe
    d.polygon([(20, 124), (108, 124), (94, 86), (34, 86)], fill=spec["primary"])
    d.polygon([(46, 86), (82, 86), (76, 124), (52, 124)], fill=spec["primary_hi"])
    d.rectangle([38, 86, 90, 93], fill=spec["accent"])
    # Neck & Head
    d.rectangle([54, 72, 74, 88], fill=spec["skin"])
    draw_outlined_circle(d, cx, 56, 22, spec["skin"])
    # Eyes & expression
    d.ellipse([52, 50, 59, 55], fill=PAL["white"])
    d.ellipse([69, 50, 76, 55], fill=PAL["white"])
    d.ellipse([55, 51, 58, 54], fill=PAL["navy_dark"])
    d.ellipse([72, 51, 75, 54], fill=PAL["navy_dark"])
    d.line([(50, 47), (60, 48)], fill=spec["hair"], width=2)
    d.line([(68, 48), (78, 47)], fill=spec["hair"], width=2)
    if spec["headwear"] == "sorcerer_hat":
        d.polygon([(58, 70), (70, 70), (64, 84)], fill=spec["hair"])
        d.polygon([(36, 40), (92, 40), (70, 10), (52, 16)], fill=PAL["black_robe"])
        d.rectangle([38, 36, 90, 42], fill=PAL["gold"])
        draw_outlined_circle(d, 64, 29, 4, PAL["crimson_bright"])
    elif spec["headwear"] == "turban_feather":
        d.ellipse([36, 20, 92, 46], fill=spec["secondary"])
        d.rectangle([58, 22, 70, 36], fill=spec["accent"])
        d.line([(64, 22), (54, 8)], fill=spec["primary_hi"], width=4)
    elif spec["headwear"] == "topknot":
        d.polygon([(58, 34), (64, 14), (70, 34)], fill=spec["hair"])
        d.rectangle([56, 30, 72, 36], fill=PAL["gold_bright"])
        d.line([(54, 65), (74, 65)], fill=PAL["white"], width=3)
        d.polygon([(58, 70), (70, 70), (64, 77)], fill=spec["hair"])
    elif spec["headwear"] == "tiara":
        d.ellipse([38, 32, 90, 62], fill=spec["hair"])
        draw_outlined_circle(d, cx, 56, 20, spec["skin"])
        d.ellipse([52, 50, 59, 55], fill=PAL["white"])
        d.ellipse([69, 50, 76, 55], fill=PAL["white"])
        d.ellipse([55, 51, 58, 54], fill=PAL["navy_dark"])
        d.ellipse([72, 51, 75, 54], fill=PAL["navy_dark"])
        d.polygon([(44, 38), (84, 38), (64, 20)], fill=PAL["gold_bright"])
        draw_outlined_circle(d, 64, 31, 4, PAL["turq_bright"])

    out_path = os.path.join(CHAR_DIR, char_id, f"{char_id}_portrait.png")
    img.save(out_path)


# ---------------------------------------------------------------------------
# 32x32 TileSet Generator (8x6 = 256x192)
# ---------------------------------------------------------------------------
def generate_tileset() -> None:
    img = Image.new("RGBA", (256, 192), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rng = random.Random(42)

    def tile_box(tx, ty):
        return (tx * 32, ty * 32, tx * 32 + 31, ty * 32 + 31)

    # Row 0: Marketplace (0-3 sand floor, 4-5 ornate rug, 6-7 mudbrick wall/pillar)
    for tx in range(4):
        x0, y0, x1, y1 = tile_box(tx, 0)
        d.rectangle([x0, y0, x1, y1], fill=PAL["sand"])
        d.rectangle([x0, y0, x1, y0 + 3], fill=PAL["sand_light"])
        d.rectangle([x0, y1 - 3, x1, y1], fill=PAL["sand_dark"])
        for _ in range(12):
            px = x0 + rng.randint(2, 29)
            py = y0 + rng.randint(4, 26)
            d.point((px, py), fill=PAL["sand_dark"] if rng.random() < 0.5 else PAL["sand_light"])
        if tx % 2 == 1:
            d.line([(x0 + 15, y0), (x0 + 15, y1)], fill=PAL["sand_dark"], width=1)
    for tx in (4, 5):
        x0, y0, x1, y1 = tile_box(tx, 0)
        d.rectangle([x0, y0, x1, y1], fill=PAL["crimson"])
        d.rectangle([x0 + 2, y0 + 2, x1 - 2, y1 - 2], outline=PAL["gold"], width=2)
        d.polygon([(x0 + 16, y0 + 6), (x0 + 24, y0 + 16), (x0 + 16, y0 + 26), (x0 + 8, y0 + 16)], fill=PAL["purple"])
    for tx in (6, 7):
        x0, y0, x1, y1 = tile_box(tx, 0)
        d.rectangle([x0, y0, x1, y1], fill=PAL["sand_shadow"])
        d.rectangle([x0 + 2, y0 + 2, x1 - 2, y1 - 2], fill=PAL["sand_dark"], outline=PAL["outline"])
        d.rectangle([x0 + 6, y0 + 4, x1 - 6, y1 - 4], fill=PAL["sand"])

    # Row 1: Royal Palace (0-3 marble, 4-5 royal carpet, 6-7 gold pillar)
    for tx in range(4):
        x0, y0, x1, y1 = tile_box(tx, 1)
        d.rectangle([x0, y0, x1, y1], fill=PAL["marble"])
        d.rectangle([x0, y0, x1, y0 + 3], fill=PAL["gold_bright"])
        d.rectangle([x0, y0 + 4, x1, y0 + 6], fill=PAL["turq"])
        d.line([(x0 + 4, y0 + 12), (x0 + 24, y0 + 26)], fill=PAL["marble_light"], width=1)
        d.rectangle([x0, y1 - 2, x1, y1], fill=PAL["marble_dark"])
    for tx in (4, 5):
        x0, y0, x1, y1 = tile_box(tx, 1)
        d.rectangle([x0, y0, x1, y1], fill=PAL["purple_dark"])
        d.rectangle([x0, y0 + 2, x1, y0 + 5], fill=PAL["gold_bright"])
        d.rectangle([x0 + 4, y0 + 8, x1 - 4, y1 - 4], outline=PAL["gold"], width=2)
    for tx in (6, 7):
        x0, y0, x1, y1 = tile_box(tx, 1)
        d.rectangle([x0, y0, x1, y1], fill=PAL["gold_dark"])
        d.rectangle([x0 + 4, y0, x1 - 4, y1], fill=PAL["gold"])
        d.rectangle([x0 + 9, y0, x0 + 14, y1], fill=PAL["gold_bright"])

    # Row 2: Cave of Wonders (0-3 basalt, 4-5 crystal floor, 6-7 cavern wall)
    for tx in range(4):
        x0, y0, x1, y1 = tile_box(tx, 2)
        d.rectangle([x0, y0, x1, y1], fill=PAL["basalt"])
        d.rectangle([x0, y0, x1, y0 + 3], fill=PAL["basalt_light"])
        d.rectangle([x0, y1 - 3, x1, y1], fill=PAL["basalt_dark"])
        d.line([(x0 + 3, y0 + 10), (x0 + 27, y0 + 18)], fill=PAL["basalt_dark"], width=2)
    for tx in (4, 5):
        x0, y0, x1, y1 = tile_box(tx, 2)
        d.rectangle([x0, y0, x1, y1], fill=PAL["basalt_dark"])
        d.rectangle([x0, y0, x1, y0 + 3], fill=PAL["crystal_bright"])
        d.polygon([(x0 + 8, y0 + 22), (x0 + 16, y0 + 8), (x0 + 24, y0 + 22)], fill=PAL["crystal"])
    for tx in (6, 7):
        x0, y0, x1, y1 = tile_box(tx, 2)
        d.rectangle([x0, y0, x1, y1], fill=PAL["basalt_dark"], outline=PAL["outline"])
        d.polygon([(x0 + 4, y0 + 28), (x0 + 16, y0 + 4), (x0 + 28, y0 + 28)], fill=PAL["basalt_light"])

    # Row 3: Arabian Desert (0-3 moonlit sand, 4-5 oasis stone, 6-7 rock wall)
    for tx in range(4):
        x0, y0, x1, y1 = tile_box(tx, 3)
        moon_sand = hex_rgba("#4A5173")
        moon_hi = hex_rgba("#767FA8")
        moon_lo = hex_rgba("#2B304A")
        d.rectangle([x0, y0, x1, y1], fill=moon_sand)
        d.rectangle([x0, y0, x1, y0 + 3], fill=moon_hi)
        d.rectangle([x0, y1 - 3, x1, y1], fill=moon_lo)
        d.arc([x0 - 8, y0 + 6, x1 + 8, y0 + 22], start=0, end=180, fill=moon_hi, width=1)
    for tx in (4, 5):
        x0, y0, x1, y1 = tile_box(tx, 3)
        d.rectangle([x0, y0, x1, y1], fill=PAL["turq_dark"])
        d.rectangle([x0, y0, x1, y0 + 4], fill=PAL["turq_bright"])
    for tx in (6, 7):
        x0, y0, x1, y1 = tile_box(tx, 3)
        d.rectangle([x0, y0, x1, y1], fill=hex_rgba("#2B304A"), outline=PAL["outline"])
        d.polygon([(x0 + 2, y0 + 30), (x0 + 14, y0 + 6), (x0 + 29, y0 + 30)], fill=hex_rgba("#4A5173"))

    # Row 4: Decorations (0 awning, 1 lantern, 2 banner, 3 crystal, 4 gold pile, 5 palm/cactus, 6 arch, 7 rune)
    # 0: Market awning
    x0, y0, x1, y1 = tile_box(0, 4)
    for sx in range(0, 32, 8):
        col = PAL["crimson"] if (sx // 8) % 2 == 0 else PAL["cream"]
        d.rectangle([x0 + sx, y0 + 4, x0 + sx + 7, y0 + 24], fill=col)
    d.rectangle([x0, y0 + 2, x1, y0 + 6], fill=PAL["gold"])
    # 1: Lantern
    x0, y0, x1, y1 = tile_box(1, 4)
    d.line([(x0 + 16, y0), (x0 + 16, y0 + 8)], fill=PAL["gold_dark"], width=2)
    d.polygon([(x0 + 10, y0 + 10), (x0 + 22, y0 + 10), (x0 + 20, y0 + 24), (x0 + 12, y0 + 24)], fill=PAL["gold_bright"], outline=PAL["gold_dark"])
    # 2: Palace banner
    x0, y0, x1, y1 = tile_box(2, 4)
    d.polygon([(x0 + 6, y0 + 2), (x0 + 26, y0 + 2), (x0 + 26, y0 + 28), (x0 + 16, y0 + 22), (x0 + 6, y0 + 28)], fill=PAL["purple"])
    d.rectangle([x0 + 6, y0 + 2, x0 + 26, y0 + 5], fill=PAL["gold_bright"])
    # 3: Magic crystal
    x0, y0, x1, y1 = tile_box(3, 4)
    d.polygon([(x0 + 16, y0 + 2), (x0 + 26, y0 + 20), (x0 + 20, y0 + 30), (x0 + 12, y0 + 30), (x0 + 6, y0 + 20)], fill=PAL["crystal"], outline=PAL["crystal_bright"])
    # 4: Gold treasure pile
    x0, y0, x1, y1 = tile_box(4, 4)
    d.polygon([(x0 + 3, y0 + 30), (x0 + 16, y0 + 14), (x0 + 29, y0 + 30)], fill=PAL["gold"])
    d.ellipse([x0 + 10, y0 + 20, x0 + 22, y0 + 29], fill=PAL["gold_bright"])
    # 5: Desert rock/shrub
    x0, y0, x1, y1 = tile_box(5, 4)
    d.ellipse([x0 + 4, y0 + 16, x0 + 28, y0 + 31], fill=PAL["sand_shadow"])
    d.ellipse([x0 + 8, y0 + 12, x0 + 22, y0 + 26], fill=PAL["turq_dark"])
    # 6: Arch
    x0, y0, x1, y1 = tile_box(6, 4)
    d.rectangle([x0 + 2, y0 + 2, x1 - 2, y1], outline=PAL["gold"], width=4)
    # 7: Boundary rune
    x0, y0, x1, y1 = tile_box(7, 4)
    d.rectangle([x0 + 10, y0, x0 + 22, y1], fill=(108, 242, 228, 70))
    d.line([(x0 + 16, y0), (x0 + 16, y1)], fill=PAL["turq_bright"], width=2)

    # Row 5: Spawn marker & collision block
    x0, y0, x1, y1 = tile_box(0, 5)
    d.rectangle([x0 + 2, y0 + 24, x1 - 2, y1 - 2], fill=PAL["turq"], outline=PAL["gold_bright"])
    x0, y0, x1, y1 = tile_box(1, 5)
    d.rectangle([x0 + 2, y0 + 24, x1 - 2, y1 - 2], fill=PAL["crimson"], outline=PAL["gold_bright"])

    img.save(os.path.join(TILESET_DIR, "agrabah_tileset.png"))


# ---------------------------------------------------------------------------
# Arena Multi-Layer Parallax & Preview Art (640x360 crisp pixel art scaled to 1280x720)
# ---------------------------------------------------------------------------
def generate_arenas() -> None:
    W, H = 640, 360

    # --- 1. Agrabah Marketplace ---
    sky = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    ds = ImageDraw.Draw(sky)
    for y in range(H):
        t = y / float(H)
        if t < 0.55:
            col = lerp_col(hex_rgba("#241242"), hex_rgba("#B83B5E"), t / 0.55)
        else:
            col = lerp_col(hex_rgba("#B83B5E"), hex_rgba("#F08A5D"), (t - 0.55) / 0.45)
        ds.line([(0, y), (W - 1, y)], fill=col)
    # Large sunset sun
    ds.ellipse([430, 55, 530, 155], fill=hex_rgba("#FFD166"))
    sky.save(os.path.join(ARENA_DIR, "marketplace_sky.png"))

    far = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    df = ImageDraw.Draw(far)
    # Distant Arabian domes & minarets silhouette
    sil = hex_rgba("#4A2040")
    df.rectangle([0, 220, W, H], fill=sil)
    for bx in range(10, W, 85):
        bw = 54
        bh = 55 + ((bx * 7) % 35)
        df.rectangle([bx, 225 - bh, bx + bw, 230], fill=sil)
        df.ellipse([bx + 8, 205 - bh, bx + bw - 8, 240 - bh], fill=sil)
        df.line([(bx + bw // 2, 192 - bh), (bx + bw // 2, 206 - bh)], fill=PAL["gold_dark"], width=2)
    far.save(os.path.join(ARENA_DIR, "marketplace_far.png"))

    mid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dm = ImageDraw.Draw(mid)
    # Market stalls & sandstone archways
    for sx in (35, 225, 455):
        dm.rectangle([sx, 195, sx + 120, 290], fill=hex_rgba("#6B3726"))
        dm.rectangle([sx + 8, 210, sx + 112, 290], fill=hex_rgba("#3B1B18"))
        for ax in range(0, 120, 16):
            c = PAL["crimson"] if (ax // 16) % 2 == 0 else PAL["cream"]
            dm.rectangle([sx + ax, 185, sx + ax + 15, 206], fill=c)
    # Decorative hanging wire & lamps
    dm.arc([0, 70, W, 160], start=10, end=170, fill=PAL["gold_dark"], width=2)
    mid.save(os.path.join(ARENA_DIR, "marketplace_mid.png"))

    # --- 2. Royal Palace ---
    sky = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    ds = ImageDraw.Draw(sky)
    for y in range(H):
        col = lerp_col(hex_rgba("#0B1026"), hex_rgba("#273B69"), y / float(H))
        ds.line([(0, y), (W - 1, y)], fill=col)
    # Stars & crescent moon visible through balcony
    rng = random.Random(10)
    for _ in range(45):
        ds.point((rng.randint(10, W - 10), rng.randint(10, 170)), fill=PAL["gold_bright"])
    ds.ellipse([290, 42, 350, 102], fill=PAL["gold_bright"])
    ds.ellipse([306, 36, 364, 94], fill=hex_rgba("#121B3B"))
    sky.save(os.path.join(ARENA_DIR, "palace_sky.png"))

    far = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    df = ImageDraw.Draw(far)
    # Grand palace arches
    df.rectangle([0, 0, W, 50], fill=hex_rgba("#1A2347"))
    for ax in range(40, W, 140):
        df.rectangle([ax - 12, 40, ax + 12, 300], fill=PAL["marble_dark"])
        df.rectangle([ax - 8, 40, ax + 8, 300], fill=PAL["gold"])
        df.arc([ax, 38, ax + 128, 168], start=180, end=360, fill=PAL["gold_bright"], width=5)
    far.save(os.path.join(ARENA_DIR, "palace_far.png"))

    mid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dm = ImageDraw.Draw(mid)
    for px in (70, 210, 430, 570):
        dm.rectangle([px - 14, 24, px + 14, 300], fill=PAL["gold_dark"])
        dm.rectangle([px - 9, 24, px + 9, 300], fill=PAL["gold"])
        dm.rectangle([px - 18, 22, px + 18, 38], fill=PAL["gold_bright"])
        dm.rectangle([px - 18, 278, px + 18, 294], fill=PAL["gold_bright"])
    mid.save(os.path.join(ARENA_DIR, "palace_mid.png"))

    # --- 3. Cave of Wonders ---
    sky = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    ds = ImageDraw.Draw(sky)
    for y in range(H):
        col = lerp_col(hex_rgba("#090614"), hex_rgba("#211238"), y / float(H))
        ds.line([(0, y), (W - 1, y)], fill=col)
    sky.save(os.path.join(ARENA_DIR, "cave_sky.png"))

    far = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    df = ImageDraw.Draw(far)
    # Stalactites & cavern arch
    for sx in range(0, W, 38):
        sh = 35 + ((sx * 11) % 45)
        df.polygon([(sx, 0), (sx + 38, 0), (sx + 19, sh)], fill=PAL["basalt_dark"])
    # Ancient archway silhouette
    df.polygon([(140, 295), (190, 95), (450, 95), (500, 295)], fill=PAL["basalt"])
    df.polygon([(195, 295), (225, 130), (415, 130), (445, 295)], fill=hex_rgba("#120A24"))
    far.save(os.path.join(ARENA_DIR, "cave_far.png"))

    mid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dm = ImageDraw.Draw(mid)
    # Treasure mounds & giant crystals
    for tx in (45, 515):
        dm.polygon([(tx, 295), (tx + 55, 235), (tx + 110, 295)], fill=PAL["gold_dark"])
        dm.polygon([(tx + 15, 295), (tx + 55, 248), (tx + 95, 295)], fill=PAL["gold"])
    for cx, ch, col in ((95, 95, PAL["crystal"]), (130, 70, PAL["crystal_purple"]), (525, 100, PAL["crystal"]), (490, 75, PAL["crystal_purple"])):
        dm.polygon([(cx, 295), (cx + 14, 295 - ch), (cx + 28, 295)], fill=col, outline=PAL["crystal_bright"])
    mid.save(os.path.join(ARENA_DIR, "cave_mid.png"))

    # --- 4. Arabian Desert ---
    sky = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    ds = ImageDraw.Draw(sky)
    for y in range(H):
        col = lerp_col(hex_rgba("#060A1A"), hex_rgba("#19294F"), y / float(H))
        ds.line([(0, y), (W - 1, y)], fill=col)
    rng = random.Random(99)
    for _ in range(70):
        ds.point((rng.randint(5, W - 5), rng.randint(5, 180)), fill=PAL["white"])
    ds.ellipse([480, 38, 536, 94], fill=PAL["gold_bright"])
    sky.save(os.path.join(ARENA_DIR, "desert_sky.png"))

    far = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    df = ImageDraw.Draw(far)
    # Distant mountains & dunes
    pts_mtn = [(0, 240), (90, 165), (190, 225), (310, 150), (430, 220), (540, 170), (640, 235), (640, 360), (0, 360)]
    df.polygon(pts_mtn, fill=hex_rgba("#1E2847"))
    far.save(os.path.join(ARENA_DIR, "desert_far.png"))

    mid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dm = ImageDraw.Draw(mid)
    pts_dune = [(0, 250), (140, 215), (300, 255), (470, 220), (640, 250), (640, 360), (0, 360)]
    dm.polygon(pts_dune, fill=hex_rgba("#2E385C"))
    mid.save(os.path.join(ARENA_DIR, "desert_mid.png"))

    # Generate composite preview cards (320x180) for Arena Selection screen
    for key in ("marketplace", "palace", "cave", "desert"):
        comp = Image.open(os.path.join(ARENA_DIR, f"{key}_sky.png")).convert("RGBA")
        for layer in ("far", "mid"):
            ov = Image.open(os.path.join(ARENA_DIR, f"{key}_{layer}.png")).convert("RGBA")
            comp = Image.alpha_composite(comp, ov)
        dc = ImageDraw.Draw(comp)
        floor_c = {
            "marketplace": PAL["sand"],
            "palace": PAL["marble"],
            "cave": PAL["basalt"],
            "desert": hex_rgba("#4A5173"),
        }[key]
        dc.rectangle([0, 292, W, H], fill=floor_c)
        dc.rectangle([0, 292, W, 298], fill=PAL["gold"])
        prev = comp.resize((320, 180), Image.Resampling.NEAREST)
        prev.save(os.path.join(ARENA_DIR, f"{key}_preview.png"))


# ---------------------------------------------------------------------------
# Projectiles, Hit Sparks, and UI Assets
# ---------------------------------------------------------------------------
def generate_effects_and_ui() -> None:
    # Projectiles sheet: 4x2 of 64x64 (256x128)
    proj = Image.new("RGBA", (256, 128), (0, 0, 0, 0))
    dp = ImageDraw.Draw(proj)
    # 0: Wind Gust (Aladdin)
    dp.ellipse([12, 16, 52, 48], fill=(114, 247, 234, 150))
    dp.arc([8, 12, 56, 52], start=200, end=60, fill=PAL["turq_bright"], width=4)
    dp.arc([16, 20, 48, 44], start=180, end=30, fill=PAL["white"], width=3)
    # 1: Shadow Orb (Jafar)
    dp.ellipse([64 + 12, 12, 64 + 52, 52], fill=PAL["crimson_dark"], outline=PAL["crimson_bright"], width=3)
    dp.ellipse([64 + 22, 22, 64 + 42, 42], fill=PAL["crimson_bright"])
    dp.ellipse([64 + 27, 27, 64 + 37, 37], fill=PAL["gold_bright"])
    # 2: Cosmic Wave (Genie)
    dp.polygon([(128 + 10, 32), (128 + 38, 12), (128 + 56, 32), (128 + 38, 52)], fill=PAL["genie_blue"], outline=PAL["genie_bright"])
    dp.ellipse([128 + 26, 22, 128 + 46, 42], fill=PAL["white"])
    # 3: Royal Magic Crescent (Jasmine)
    dp.arc([192 + 12, 10, 192 + 54, 54], start=260, end=100, fill=PAL["gold_bright"], width=6)
    dp.arc([192 + 16, 14, 192 + 50, 50], start=265, end=95, fill=PAL["turq_bright"], width=3)
    # 4: Lamp Energy Burst (row 1, col 0)
    dp.ellipse([8, 64 + 8, 56, 64 + 56], fill=(242, 182, 61, 140), outline=PAL["gold_bright"], width=3)
    dp.ellipse([20, 64 + 20, 44, 64 + 44], fill=PAL["turq_bright"])
    # 5: Sandstorm Vortex (row 1, col 1)
    for k in range(3):
        dp.ellipse([64 + 10 + k * 5, 64 + 10 + k * 8, 64 + 54 - k * 5, 64 + 22 + k * 8], outline=PAL["gold"], width=3)
    proj.save(os.path.join(EFFECT_DIR, "projectiles.png"))

    # Hit sparks: 4x1 of 64x64 (256x64)
    sparks = Image.new("RGBA", (256, 64), (0, 0, 0, 0))
    ds = ImageDraw.Draw(sparks)
    for i, col in enumerate((PAL["gold_bright"], PAL["crimson_bright"], PAL["turq_bright"], PAL["white"])):
        ox = i * 64 + 32
        oy = 32
        for ang in range(0, 360, 45):
            rad = math.radians(ang)
            r1, r2 = 6, 24 if i != 2 else 18
            ds.line([(ox + math.cos(rad) * r1, oy + math.sin(rad) * r1),
                     (ox + math.cos(rad) * r2, oy + math.sin(rad) * r2)], fill=col, width=3)
        ds.ellipse([ox - 8, oy - 8, ox + 8, oy + 8], fill=PAL["white"])
    sparks.save(os.path.join(EFFECT_DIR, "hit_sparks.png"))

    # UI logo banner (512x128)
    banner = Image.new("RGBA", (512, 128), (0, 0, 0, 0))
    db = ImageDraw.Draw(banner)
    db.rounded_rectangle([8, 8, 504, 120], radius=16, fill=PAL["navy_dark"], outline=PAL["gold"], width=4)
    db.rounded_rectangle([16, 16, 496, 112], radius=12, outline=PAL["turq"], width=2)
    # Magical lamp emblem at left/right
    for lx in (46, 466):
        db.ellipse([lx - 14, 52, lx + 14, 72], fill=PAL["gold"], outline=PAL["gold_bright"])
        db.polygon([(lx + 10, 56), (lx + 20, 48), (lx + 12, 64)], fill=PAL["gold_bright"])
        db.ellipse([lx + 16, 36, lx + 26, 48], fill=PAL["turq_bright"])
    banner.save(os.path.join(UI_DIR, "logo_banner.png"))


# ---------------------------------------------------------------------------
# Synthesized WAV Audio Generator (22050 Hz, 16-bit mono)
# ---------------------------------------------------------------------------
SAMPLE_RATE = 22050


def write_wav(filename: str, samples: list[float]) -> None:
    path = os.path.join(AUDIO_DIR, filename)
    with wave.open(path, "w") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        frames = bytearray()
        for s in samples:
            v = max(-1.0, min(1.0, s))
            frames.extend(struct.pack("<h", int(v * 32767)))
        wf.writeframes(bytes(frames))


def synth_tone(freq_start: float, freq_end: float, dur: float, wave_type: str = "sine", vol: float = 0.45, decay: float = 1.0) -> list[float]:
    n = int(SAMPLE_RATE * dur)
    out = []
    phase = 0.0
    rng = random.Random(int(freq_start * 100))
    for i in range(n):
        t = i / float(max(1, n - 1))
        freq = freq_start + (freq_end - freq_start) * t
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        if wave_type == "sine":
            val = math.sin(phase)
        elif wave_type == "square":
            val = 1.0 if math.sin(phase) >= 0 else -1.0
        elif wave_type == "triangle":
            val = 2.0 * abs(2.0 * ((phase / (2.0 * math.pi)) % 1.0) - 1.0) - 1.0
        elif wave_type == "noise":
            val = rng.uniform(-1.0, 1.0)
        else:
            val = math.sin(phase) * 0.6 + math.sin(phase * 2.0) * 0.3
        env = ((1.0 - t) ** decay) * min(1.0, t * 40.0)
        out.append(val * env * vol)
    return out


def synth_hijaz_bgm(filename: str, base_hz: float, pattern: list[int], tempo_sec: float = 0.24) -> None:
    # D Hijaz ratios: 1, 16/15, 5/4, 4/3, 3/2, 8/5, 9/5, 2
    ratios = [1.0, 16.0 / 15.0, 5.0 / 4.0, 4.0 / 3.0, 3.0 / 2.0, 8.0 / 5.0, 9.0 / 5.0, 2.0]
    samples: list[float] = []
    for step_idx, deg in enumerate(pattern):
        n = int(SAMPLE_RATE * tempo_sec)
        freq = base_hz * ratios[deg % len(ratios)]
        bass_freq = base_hz * 0.5 if (step_idx % 4 == 0) else base_hz * 0.75
        for i in range(n):
            t = i / float(n)
            env = math.exp(-t * 3.8) * min(1.0, t * 35.0)
            mel = 0.26 * (math.sin(2 * math.pi * freq * (i / SAMPLE_RATE)) + 0.35 * math.sin(4 * math.pi * freq * (i / SAMPLE_RATE)))
            bass = 0.14 * math.sin(2 * math.pi * bass_freq * (i / SAMPLE_RATE)) * math.exp(-t * 2.5)
            samples.append(mel * env + bass)
    write_wav(filename, samples)


def generate_audio() -> None:
    # BGM tracks (Arabian Hijaz / Maqam variations)
    synth_hijaz_bgm("bgm_menu.wav", 293.66, [0, 2, 3, 4, 5, 4, 3, 2, 0, 1, 2, 4, 3, 2, 1, 0], 0.28)
    synth_hijaz_bgm("bgm_marketplace.wav", 329.63, [0, 2, 4, 5, 4, 2, 3, 1, 0, 4, 5, 7, 5, 4, 2, 0], 0.20)
    synth_hijaz_bgm("bgm_palace.wav", 261.63, [0, 4, 3, 2, 5, 4, 3, 2, 7, 5, 4, 2, 3, 2, 1, 0], 0.24)
    synth_hijaz_bgm("bgm_cave.wav", 220.00, [0, 1, 2, 4, 5, 4, 2, 1, 0, 5, 4, 3, 1, 2, 1, 0], 0.25)
    synth_hijaz_bgm("bgm_desert.wav", 246.94, [0, 2, 3, 4, 6, 5, 4, 3, 2, 3, 4, 2, 1, 0, 4, 0], 0.26)

    # UI & Combat SFX
    write_wav("sfx_hover.wav", synth_tone(660, 780, 0.05, "sine", 0.22, 1.5))
    write_wav("sfx_click.wav", synth_tone(520, 860, 0.09, "triangle", 0.35, 1.4))
    write_wav("sfx_jump.wav", synth_tone(220, 520, 0.16, "triangle", 0.35, 1.1))
    write_wav("sfx_land.wav", synth_tone(140, 65, 0.10, "sine", 0.35, 1.8))
    write_wav("sfx_dash.wav", synth_tone(480, 180, 0.15, "noise", 0.30, 1.5))
    write_wav("sfx_light_attack.wav", synth_tone(600, 240, 0.11, "noise", 0.32, 1.6))
    write_wav("sfx_heavy_attack.wav", synth_tone(380, 110, 0.22, "rich", 0.45, 1.4))
    write_wav("sfx_hit.wav", synth_tone(190, 65, 0.16, "square", 0.42, 2.0))
    write_wav("sfx_block.wav", synth_tone(780, 540, 0.12, "triangle", 0.35, 1.8))
    write_wav("sfx_special_wind.wav", synth_tone(340, 880, 0.32, "sine", 0.40, 1.0))
    write_wav("sfx_special_shadow.wav", synth_tone(240, 95, 0.35, "rich", 0.42, 1.0))
    write_wav("sfx_special_cosmic.wav", synth_tone(440, 1040, 0.35, "rich", 0.40, 1.0))
    write_wav("sfx_special_royal.wav", synth_tone(520, 980, 0.32, "triangle", 0.40, 1.0))
    write_wav("sfx_countdown.wav", synth_tone(440, 440, 0.18, "triangle", 0.40, 1.5))
    write_wav("sfx_fight.wav", synth_tone(523, 880, 0.30, "rich", 0.48, 1.1))
    write_wav("sfx_round_win.wav", synth_tone(440, 660, 0.36, "rich", 0.42, 0.9))
    write_wav("sfx_match_win.wav", synth_tone(523, 1046, 0.55, "rich", 0.48, 0.8))
    write_wav("sfx_draw.wav", synth_tone(330, 220, 0.35, "triangle", 0.36, 1.2))


if __name__ == "__main__":
    for cid, cspec in CHAR_SPECS.items():
        generate_character_sheet(cid, cspec)
        generate_character_portrait(cid, cspec)
    generate_tileset()
    generate_arenas()
    generate_effects_and_ui()
    generate_audio()
    print("Generated all Aladdin: Battle of Agrabah sprites, portraits, tileset, arenas, effects, and audio.")
