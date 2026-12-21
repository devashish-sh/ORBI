"""Fast, high-signal fuzzy matching for ORBI."""

from __future__ import annotations


def fuzzy_score(query: str, text: str) -> float:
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

    # Subsequence fuzzy match with word-boundary & consecutive-character bonuses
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
    compactness = (qlen / max(1, span)) * 60.0
    length_penalty = min(len(t) * 0.4, 30.0)
    return max(1.0, score + compactness - length_penalty)
