"""Draws two pictures of the readme: the notification its first example shows, and the way a
push goes from a server to a browser. Run from the repository root:

    python3 docs/pictures.py

Writes docs/img/{notification,push}-{light,dark}.svg.
"""

from html import escape
from pathlib import Path

IMG = Path(__file__).resolve().parent / "img"

THEMES = {
    "light": {"ink": "#1f2328", "muted": "#59636e", "line": "#d1d9e0", "card": "#f6f8fa",
              "accent": "#b4531a", "on": "#ffffff"},
    "dark": {"ink": "#f0f6fc", "muted": "#9198a1", "line": "#3d444d", "card": "#161b22",
             "accent": "#ffb27a", "on": "#161b22"},
}
SANS = "-apple-system, BlinkMacSystemFont, 'Segoe UI', 'Noto Sans', Helvetica, Arial, sans-serif"


def text(x, y, content, color, weight=400, size=14, anchor="start"):
    return (
        f'<text x="{x}" y="{y}" fill="{color}" font-size="{size}" font-weight="{weight}"'
        f' text-anchor="{anchor}">{escape(content)}</text>'
    )


def save(name, theme, width, height, spoken, parts):
    (IMG / f"{name}-{theme}.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}"'
        f' viewBox="0 0 {width} {height}" role="img" font-family="{SANS}">\n'
        f"<title>{escape(spoken)}</title>\n" + "\n".join(parts) + "\n</svg>\n"
    )


NOTIFICATION = (
    "a notification from shop.example.com. your order shipped. it should arrive on thursday."
)


def notification(ink):
    return [
        f'<rect x="0.5" y="0.5" width="419" height="83" rx="18" fill="{ink["card"]}"'
        f' stroke="{ink["line"]}"/>',
        f'<rect x="16" y="20" width="44" height="44" rx="11" fill="{ink["accent"]}"/>',
        # a parcel
        f'<g fill="none" stroke="{ink["on"]}" stroke-width="2.2" stroke-linejoin="round"'
        ' stroke-linecap="round"><path d="M38 31 L49 36.5 V48 L38 53.5 L27 48 V36.5 Z"/>'
        '<path d="M27 36.5 L38 42 L49 36.5 M38 42 V53.5 M32.5 33.7 L43.5 39.2"/></g>',
        text(74, 28, "shop.example.com", ink["muted"], size=12),
        text(404, 28, "now", ink["muted"], size=12, anchor="end"),
        text(74, 47, "your order shipped", ink["ink"], weight=600, size=15),
        text(74, 66, "it should arrive on thursday.", ink["ink"]),
    ]


SERVER, SERVICE, BROWSER = 78, 300, 522
WAY = (
    "the way of a push, between three columns: your server, the push service and the browser. "
    "one, the browser gives your server a subscription, once. two, your server sends the push "
    "service the message, sealed and signed. three, the push service answers 201, or what is "
    "wrong. it keeps the message until the browser is online, and it can't read it. four, it "
    "passes the message on, still sealed. five, the browser opens it and shows the notification."
)


def push(ink):
    parts = []
    for x, name in ((SERVER, "your server"), (SERVICE, "the push service"), (BROWSER, "the browser")):
        # the first arrow's words cross the middle column
        way = "M300 40 V56 M300 79 V356" if x == SERVICE else f"M{x} 40 V356"
        parts.append(f'<path d="{way}" stroke="{ink["line"]}" stroke-width="1.5"/>')
        parts.append(
            f'<rect x="{x - 72}" y="6" width="144" height="34" rx="8" fill="{ink["card"]}"'
            f' stroke="{ink["line"]}"/>'
        )
        parts.append(text(x, 28, name, ink["ink"], weight=600, anchor="middle"))

    def arrow(y, start, end, label, sealed=False):
        color, side = ink["accent"] if sealed else ink["muted"], 1 if end > start else -1
        parts.append(
            f'<path d="M{start + 6 * side} {y} H{end - 13 * side}" stroke="{color}"'
            f' stroke-width="{2.5 if sealed else 1.5}"/>'
            f'<path d="M{end - 4 * side} {y} l{-10 * side} -5 v10 z" fill="{color}"/>'
        )
        parts.append(text((start + end) / 2, y - 10, label, ink["ink"], anchor="middle"))

    def note(y, x, width, lines):
        height = 14 + 19 * len(lines)
        parts.append(
            f'<rect x="{x - width / 2}" y="{y}" width="{width}" height="{height}" rx="8"'
            f' fill="{ink["card"]}" stroke="{ink["line"]}"/>'
        )
        for line, content in enumerate(lines):
            parts.append(text(x, y + 21 + 19 * line, content, ink["muted"], size=13, anchor="middle"))

    arrow(82, BROWSER, SERVER, "a subscription, once")
    arrow(130, SERVER, SERVICE, "the message, sealed", sealed=True)
    arrow(172, SERVICE, SERVER, "201, or what's wrong")
    note(194, SERVICE, 178, ["keeps it until the browser", "is online. can't read it"])
    arrow(286, SERVICE, BROWSER, "the message, still sealed", sealed=True)
    note(306, BROWSER, 150, ["opens it and shows it"])
    return parts


for theme, ink in THEMES.items():
    save("notification", theme, 420, 84, NOTIFICATION, notification(ink))
    save("push", theme, 600, 358, WAY, push(ink))
print(NOTIFICATION, WAY, sep="\n")
