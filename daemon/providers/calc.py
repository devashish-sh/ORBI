"""Safe AST math calculator & unit converter (supports '=' prefix and auto-detect)."""

from __future__ import annotations

import ast
import math
import operator
import re
import subprocess

SAFE_OPS = {
    ast.Add: operator.add,
    ast.Sub: operator.sub,
    ast.Mult: operator.mul,
    ast.Div: operator.truediv,
    ast.FloorDiv: operator.floordiv,
    ast.Mod: operator.mod,
    ast.Pow: operator.pow,
    ast.BitXor: operator.xor,
    ast.BitAnd: operator.and_,
    ast.BitOr: operator.or_,
    ast.LShift: operator.lshift,
    ast.RShift: operator.rshift,
}
SAFE_UNARY = {
    ast.UAdd: operator.pos,
    ast.USub: operator.neg,
    ast.Invert: operator.invert,
}
SAFE_FUNCS = {
    "sin": math.sin,
    "cos": math.cos,
    "tan": math.tan,
    "asin": math.asin,
    "acos": math.acos,
    "atan": math.atan,
    "sind": lambda x: math.sin(math.radians(x)),
    "cosd": lambda x: math.cos(math.radians(x)),
    "tand": lambda x: math.tan(math.radians(x)),
    "sqrt": math.sqrt,
    "cbrt": lambda x: math.copysign(abs(x) ** (1 / 3), x),
    "log": math.log10,
    "ln": math.log,
    "log2": math.log2,
    "exp": math.exp,
    "abs": abs,
    "round": round,
    "floor": math.floor,
    "ceil": math.ceil,
    "fact": lambda x: math.factorial(int(x)),
    "pow": pow,
    "min": min,
    "max": max,
    "rad": math.radians,
    "deg": math.degrees,
}
SAFE_CONSTS = {
    "pi": math.pi,
    "e": math.e,
    "tau": math.tau,
    "phi": (1 + math.sqrt(5)) / 2,
}

# Unit conversion tables (value -> base unit)
UNIT_GROUPS: dict[str, dict[str, float]] = {
    "length": {
        "mm": 0.001, "cm": 0.01, "m": 1.0, "km": 1000.0,
        "in": 0.0254, "inch": 0.0254, "inches": 0.0254,
        "ft": 0.3048, "feet": 0.3048, "yd": 0.9144, "mi": 1609.344, "mile": 1609.344, "miles": 1609.344,
    },
    "mass": {
        "mg": 0.001, "g": 1.0, "kg": 1000.0, "t": 1_000_000.0,
        "oz": 28.349523125, "lb": 453.59237, "lbs": 453.59237,
    },
    "data": {
        "b": 1.0, "kb": 1024.0, "mb": 1024.0**2, "gb": 1024.0**3, "tb": 1024.0**4,
        "kib": 1024.0, "mib": 1024.0**2, "gib": 1024.0**3, "tib": 1024.0**4,
        "bit": 0.125, "kbit": 125.0, "mbit": 125_000.0, "gbit": 125_000_000.0,
    },
    "speed": {
        "mps": 1.0, "m/s": 1.0, "kmh": 1 / 3.6, "km/h": 1 / 3.6, "kph": 1 / 3.6,
        "mph": 0.44704, "knot": 0.514444, "knots": 0.514444,
    },
    "time": {
        "ms": 0.001, "s": 1.0, "sec": 1.0, "min": 60.0, "mins": 60.0,
        "h": 3600.0, "hr": 3600.0, "hrs": 3600.0, "d": 86400.0, "day": 86400.0, "days": 86400.0,
        "wk": 604800.0, "week": 604800.0, "yr": 31557600.0,
    },
}

UNIT_RE = re.compile(r"^\s*([+-]?\d+(?:\.\d+)?)\s*([a-zA-Z/°]+)\s+(?:to|in)\s+([a-zA-Z/°]+)\s*$", re.I)
PCT_OF_RE = re.compile(r"^\s*([+-]?\d+(?:\.\d+)?)\s*%\s+of\s+([+-]?\d+(?:\.\d+)?)\s*$", re.I)
BASE_CONV_RE = re.compile(r"^\s*(0x[0-9a-f]+|0b[01]+|0o[0-7]+|\d+)\s+(?:to|in)\s+(hex|bin|oct|dec)\s*$", re.I)


def _fmt_num(val: float | int) -> str:
    if isinstance(val, bool):
        return str(val)
    if isinstance(val, int):
        return str(val)
    if math.isfinite(val) and abs(val - round(val)) < 1e-10 and abs(val) < 1e15:
        return str(int(round(val)))
    return f"{val:.10g}"


def _eval_node(node: ast.AST) -> float | int:
    if isinstance(node, ast.Expression):
        return _eval_node(node.body)
    if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)):
        return node.value
    if isinstance(node, ast.Name):
        key = node.id.lower()
        if key in SAFE_CONSTS:
            return SAFE_CONSTS[key]
        raise ValueError(f"Unknown symbol: {node.id}")
    if isinstance(node, ast.UnaryOp) and type(node.op) in SAFE_UNARY:
        return SAFE_UNARY[type(node.op)](_eval_node(node.operand))
    if isinstance(node, ast.BinOp) and type(node.op) in SAFE_OPS:
        left = _eval_node(node.left)
        right = _eval_node(node.right)
        if isinstance(node.op, ast.Pow) and abs(right) > 1000:
            raise ValueError("Exponent too large")
        return SAFE_OPS[type(node.op)](left, right)
    if isinstance(node, ast.Call) and isinstance(node.func, ast.Name):
        fn = SAFE_FUNCS.get(node.func.id.lower())
        if fn is None:
            raise ValueError(f"Unknown function: {node.func.id}")
        args = [_eval_node(a) for a in node.args]
        return fn(*args)
    raise ValueError("Unsupported expression")


def _try_unit_convert(expr: str) -> tuple[str, str, list[list[str]]] | None:
    m = UNIT_RE.match(expr)
    if not m:
        return None
    val = float(m.group(1))
    u1 = m.group(2).lower().lstrip("°")
    u2 = m.group(3).lower().lstrip("°")

    # Temperature special case
    temp_map = {"c": "c", "celsius": "c", "f": "f", "fahrenheit": "f", "k": "k", "kelvin": "k"}
    if u1 in temp_map and u2 in temp_map:
        s1, s2 = temp_map[u1], temp_map[u2]
        c = val if s1 == "c" else ((val - 32) * 5 / 9 if s1 == "f" else val - 273.15)
        out = c if s2 == "c" else (c * 9 / 5 + 32 if s2 == "f" else c + 273.15)
        formatted = f"{_fmt_num(out)} °{s2.upper()}" if s2 != "k" else f"{_fmt_num(out)} K"
        return formatted, f"{_fmt_num(val)} {u1} → {formatted}", [
            ["Celsius", f"{_fmt_num(c)} °C"],
            ["Fahrenheit", f"{_fmt_num(c * 9 / 5 + 32)} °F"],
            ["Kelvin", f"{_fmt_num(c + 273.15)} K"],
        ]

    for grp_name, table in UNIT_GROUPS.items():
        if u1 in table and u2 in table:
            base = val * table[u1]
            out = base / table[u2]
            formatted = f"{_fmt_num(out)} {u2}"
            return formatted, f"{_fmt_num(val)} {u1} → {formatted}", [
                ["Category", grp_name.title()],
                ["Input", f"{_fmt_num(val)} {u1}"],
                ["Result", formatted],
            ]
    return None


class CalcProvider:
    def evaluate(self, raw_expr: str, explicit: bool = False) -> list[dict]:
        expr = raw_expr.strip()
        if not expr:
            if explicit:
                return [
                    {
                        "id": "calc:help",
                        "provider": "calc",
                        "title": "Type a math expression or unit conversion",
                        "subtitle": "Examples: 24*18 · sqrt(144) · 25% of 400 · 10km to mi · 37c to f · 255 to hex",
                        "badge": "CALC",
                        "icon_path": "",
                        "glyph": "󰃬",
                        "preview": {
                            "type": "calc",
                            "title": "Calculator & Unit Converter",
                            "subtitle": "Live evaluation — Enter copies the answer",
                            "body": "Examples:\n  24 * 18 + 5\n  sin(pi/4) * 100\n  25% of 400\n  10 km to mi\n  5 gb to mb\n  37 c to f\n  0xff to dec",
                            "meta": [["Copy", "Press Enter"]],
                            "actions": [],
                        },
                    }
                ]
            return []

        # Auto-detect guard when not explicitly prefixed with '='
        if not explicit:
            looks_math = bool(
                re.search(r"[\d)]\s*[\+\-\*/\^%]\s*[\d(]", expr)
                or UNIT_RE.match(expr)
                or PCT_OF_RE.match(expr)
                or BASE_CONV_RE.match(expr)
                or re.match(r"^(sin|cos|tan|sqrt|log|ln|log2|abs|fact|round)\s*\(", expr, re.I)
            )
            if not looks_math:
                return []

        # 1. Base conversion (hex/bin/oct/dec)
        bm = BASE_CONV_RE.match(expr)
        if bm:
            num = int(bm.group(1), 0)
            target = bm.group(2).lower()
            ans = {"hex": hex(num), "bin": bin(num), "oct": oct(num), "dec": str(num)}[target]
            return [
                self._make_item(
                    ans,
                    expr,
                    [
                        ["Decimal", str(num)],
                        ["Hex", hex(num)],
                        ["Binary", bin(num)],
                        ["Octal", oct(num)],
                    ],
                )
            ]

        # 2. Percentage ("25% of 400")
        pm = PCT_OF_RE.match(expr)
        if pm:
            pct, base = float(pm.group(1)), float(pm.group(2))
            ans = _fmt_num((pct / 100.0) * base)
            return [self._make_item(ans, f"{pct}% of {base}", [["Expression", expr], ["Result", ans]])]

        # 3. Unit conversion
        unit = _try_unit_convert(expr)
        if unit:
            ans, sub, meta = unit
            return [self._make_item(ans, sub, meta)]

        # 4. Standard math expression
        cleaned = expr.replace("^", "**").replace("×", "*").replace("÷", "/")
        try:
            tree = ast.parse(cleaned, mode="eval")
            val = _eval_node(tree)
            ans = _fmt_num(val)
            meta = [["Expression", expr], ["Result", ans]]
            if isinstance(val, int) or (isinstance(val, float) and val.is_integer() and abs(val) < 1e12):
                iv = int(val)
                meta.append(["Hex", hex(iv)])
                if 0 <= iv <= 65535:
                    meta.append(["Binary", bin(iv)])
            return [self._make_item(ans, f"= {expr}", meta)]
        except Exception:
            return []

    def _make_item(self, answer: str, subtitle: str, meta: list[list[str]]) -> dict:
        return {
            "id": f"calc:{answer}",
            "provider": "calc",
            "title": answer,
            "subtitle": subtitle,
            "badge": "CALC",
            "icon_path": "",
            "glyph": "󰃬",
            "preview": {
                "type": "calc",
                "title": answer,
                "subtitle": subtitle,
                "body": answer,
                "meta": meta,
                "actions": [{"id": "copy", "label": "Copy Answer", "hint": "↵"}],
            },
        }

    def execute(self, item_id: str, _action: str = "copy") -> dict:
        if item_id == "calc:help":
            return {"ok": True, "close": False}
        val = item_id.split(":", 1)[1]
        try:
            p = subprocess.Popen(
                ["wl-copy"],
                stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            assert p.stdin is not None
            p.stdin.write(val.encode("utf-8"))
            p.stdin.close()
            return {"ok": True, "close": True, "toast": f"Copied {val}"}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
