#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Writes the Swift and Kotlin theme files of the example apps from Portal's design tokens.

    python3 ExampleSpec/theme/generate_theme.py --tokens path/to/tokens.json \
        [--swift "SPM Example/PortalExample/DesignSystem/PortalTheme.generated.swift"] \
        [--kotlin path/to/PortalTheme.generated.kt]

The generated files are committed, so building an app never needs the token file. Run this again
only when Portal's tokens change.
"""

import argparse
import json
import re
from pathlib import Path

# The tokens the apps use. A token that isn't listed isn't generated.
COLORS = [
    "page", "card", "field", "chip", "track", "thumb", "knob", "scrim",
    "line", "hairline", "line-strong", "line-control",
    "ink", "ink-2", "muted", "faint", "icon",
    "accent", "accent-text", "accent-soft", "on-accent", "primary-from", "primary-to",
    "success", "success-bg", "amber", "amber-bg", "danger", "danger-bg",
    "band-local", "band-staging", "band-prod",
]
SPACES = {"xs": "1", "s": "2", "m": "3", "l": "4", "xl": "6"}
RADII = {"chip": "chip", "control": "control-app", "track": "track", "thumb": "thumb", "card": "card-app"}
SIZES = {"touchTarget": "touch-target"}

HEADER = "// Generated from Portal's design tokens by ExampleSpec/theme/generate_theme.py. Do not edit."
SWIFT_HEADER = """//
//  PortalTheme.generated.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//
"""


def camel(name):
    first, *rest = name.split("-")
    return first + "".join(part.capitalize() for part in rest)


def rgba(value):
    """`#rrggbb` or `rgba(r, g, b, a)` as an 8-digit RRGGBBAA hex string."""
    if value.startswith("#"):
        return value[1:].upper() + "FF"
    red, green, blue, alpha = re.fullmatch(r"rgba\((\d+), (\d+), (\d+), ([\d.]+)\)", value).groups()
    return "%02X%02X%02X%02X" % (int(red), int(green), int(blue), round(float(alpha) * 255))


def pixels(token):
    return int(token["$value"].removesuffix("px"))


def read(tokens):
    colors = []
    for name in COLORS:
        token = tokens["color"][name]
        light = token["$value"]
        dark = token.get("$extensions", {}).get("portal.mode", {}).get("dark", light)
        colors.append((camel(name), rgba(light), rgba(dark)))
    return {
        "colors": colors,
        "Space": [(name, pixels(tokens["space"][key])) for name, key in SPACES.items()],
        "Radius": [(name, pixels(tokens["radius"][key])) for name, key in RADII.items()],
        "Size": [(name, pixels(tokens["size"][key])) for name, key in SIZES.items()],
    }


def swift(theme):
    def grouped(value):
        return f"0x{value[:4]}_{value[4:]}"

    lines = [SWIFT_HEADER, HEADER, "", "import SwiftUI", "", "enum PortalColor {"]
    lines += [f"  static let {name} = Color(light: {grouped(light)}, dark: {grouped(dark)})" for name, light, dark in theme["colors"]]
    lines.append("}")
    for group in ("Space", "Radius", "Size"):
        lines += ["", f"enum Portal{group} {{"]
        lines += [f"  static let {name}: CGFloat = {value}" for name, value in theme[group]]
        lines.append("}")
    return "\n".join(lines) + "\n"


def kotlin(theme):
    def argb(value):
        return f"Color(0x{value[6:]}{value[:6]})"

    def joined(items):
        return ",\n".join(f"  {item}" for item in items)

    lines = [
        HEADER, "",
        "package io.portal.android.example.designsystem", "",
        "import androidx.compose.ui.graphics.Color",
        "import androidx.compose.ui.unit.dp", "",
        "class PortalColors(", joined(f"val {name}: Color" for name, _, _ in theme["colors"]), ")",
    ]
    for mode, index in (("Light", 1), ("Dark", 2)):
        lines += ["", f"val Portal{mode}Colors = PortalColors(", joined(f"{color[0]} = {argb(color[index])}" for color in theme["colors"]), ")"]
    for group in ("Space", "Radius", "Size"):
        lines += ["", f"object Portal{group} {{"]
        lines += [f"  val {name} = {value}.dp" for name, value in theme[group]]
        lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tokens", type=Path, required=True)
    parser.add_argument("--swift", type=Path)
    parser.add_argument("--kotlin", type=Path)
    options = parser.parse_args()

    theme = read(json.loads(options.tokens.read_text()))
    if options.swift:
        options.swift.write_text(swift(theme))
    if options.kotlin:
        options.kotlin.write_text(kotlin(theme))


if __name__ == "__main__":
    main()
