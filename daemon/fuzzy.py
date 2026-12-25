"""Fast, high-signal fuzzy matching for ORBI."""

from __future__ import annotations


import re

_WORD_SPLIT_RE = re.compile(r"[\s\-_./:()]+")


def _damerau_levenshtein_le1(a: str, b: str) -> bool:
    """Fast O(n) check: True iff Damerau-Levenshtein distance between `a` and `b` is <= 1."""
    la, lb = len(a), len(b)
    if abs(la - lb) > 1:
        return False
    if a == b:
        return True
    i = 0
    while i < la and i < lb and a[i] == b[i]:
        i += 1
    # Adjacent transposition (e.g. "chorme" vs "chrome")
    if la == lb and i + 1 < la and a[i] == b[i + 1] and a[i + 1] == b[i] and a[i + 2 :] == b[i + 2 :]:
        return True
    # Substitution
    if la == lb:
        return a[i + 1 :] == b[i + 1 :]
    # Insertion or deletion
    if la > lb:
        return a[i + 1 :] == b[i:]
    return a[i:] == b[i + 1 :]


def fuzzy_score(query: str, text: str, allow_subsequence: bool = True) -> float:
    """Return a positive relevance score if `query` matches `text`, else 0.0."""
    q = query.strip().lower()
    if not q:
        return 1.0
    t = text.lower()
    if not t:
        return 0.0

    # Exact match
    if q == t:
        return 1000.0

    # Exact prefix match
    if t.startswith(q):
        return 600.0 + (len(q) / max(1, len(t))) * 150.0

    # Contiguous substring match
    idx = t.find(q)
    if idx >= 0:
        boundary = 120.0 if (idx == 0 or t[idx - 1] in " -_./:()") else 0.0
        return 380.0 + boundary - min(idx * 2.5, 100.0) + (len(q) / max(1, len(t))) * 80.0

    # Multi-token all-words match (e.g., "vs code" -> "Visual Studio Code")
    tokens = q.split()
    if len(tokens) > 1:
        total = 0.0
        for tok in tokens:
            s = fuzzy_score(tok, t)
            if s <= 0.0:
                return 0.0
            total += s
        return (total / len(tokens)) * 0.92

    # 1-character typo tolerance against words or word prefixes (queries >= 4 chars)
    if len(q) >= 4:
        for word in _WORD_SPLIT_RE.split(t):
            if not word:
                continue
            cand = word[: len(q)] if len(word) > len(q) else word
            if _damerau_levenshtein_le1(q, word) or (len(cand) >= 4 and _damerau_levenshtein_le1(q, cand)):
                return 240.0 + (len(q) / max(1, len(word))) * 40.0

    # Subsequence fuzzy match (queries >= 3 chars; disabled for noisy keyword bags)
    if not allow_subsequence or len(q) < 3:
        return 0.0

    qi = 0
    qlen = len(q)
    score = 0.0
    streak = 0
    first_match = -1

    for ti, ch in enumerate(t):
        if qi < qlen and ch == q[qi]:
            if first_match < 0:
                first_match = ti
            streak += 1
            score += 14.0 + streak * 8.0
            if ti == 0 or t[ti - 1] in " -_./:()":
                score += 28.0
            elif text[ti].isupper() and ti > 0 and text[ti - 1].islower():
                score += 22.0  # camelCase boundary
            qi += 1
            if qi == qlen:
                break
        else:
            streak = 0

    if qi != qlen:
        return 0.0

    span = (ti - first_match + 1) if first_match >= 0 else len(t)
    if (qlen / max(1, span)) < 0.45:
        return 0.0
    compactness = (qlen / max(1, span)) * 60.0
    length_penalty = min(len(t) * 0.4, 30.0)
    return max(1.0, score + compactness - length_penalty)
