"""Búsqueda difusa compartida para portapapeles, emoji y launcher."""
import unicodedata

SCORE_MATCH = 16
SCORE_GAP_START = 3
SCORE_GAP_EXTENSION = 1
BONUS_BOUNDARY = 8
BONUS_FIRST = 2
BONUS_CONSECUTIVE = 4


def fold(text):
    """Minúsculas sin diacríticos; conserva longitud por caractere cuando puede."""
    normalized = unicodedata.normalize("NFD", str(text).casefold())
    return "".join(char for char in normalized if not unicodedata.combining(char))


def _fold_map(text):
    folded = []
    indexes = []
    for index, char in enumerate(str(text)):
        piece = fold(char)
        for sub in piece:
            folded.append(sub)
            indexes.append(index)
    return "".join(folded), indexes


def _is_boundary(text, index):
    if index == 0:
        return True
    previous = text[index - 1]
    return not previous.isalnum()


def _match_token(text, query):
    """Devuelve (score, posiciones) o None para un término."""
    if not query:
        return 0, []
    n, m = len(text), len(query)
    if m > n:
        return None
    neg = -10 ** 9
    previous_scores = [neg] * n
    parents = []
    for j, char in enumerate(query):
        current = [neg] * n
        parent = [-1] * n
        bonus_cache = [BONUS_BOUNDARY if _is_boundary(text, i) else 0 for i in range(n)]
        if j == 0:
            for i, value in enumerate(text):
                if value == char:
                    current[i] = SCORE_MATCH + bonus_cache[i] * BONUS_FIRST
        else:
            best_prefix = neg
            best_index = -1
            for i, value in enumerate(text):
                if i >= 2:
                    candidate = previous_scores[i - 2] + (i - 2)
                    if candidate > best_prefix:
                        best_prefix, best_index = candidate, i - 2
                best = neg
                best_parent = -1
                if best_prefix > neg // 2:
                    score = best_prefix - i - 2 + SCORE_MATCH + bonus_cache[i]
                    if score > best:
                        best, best_parent = score, best_index
                if i >= 1 and previous_scores[i - 1] > neg // 2:
                    score = previous_scores[i - 1] + SCORE_MATCH + bonus_cache[i] + BONUS_CONSECUTIVE
                    if score > best:
                        best, best_parent = score, i - 1
                if value == char and best > neg // 2:
                    current[i] = best
                    parent[i] = best_parent
        if max(current) <= neg // 2:
            return None
        previous_scores = current
        parents.append(parent)
    end = max(range(n), key=lambda i: (previous_scores[i], -i))
    score = previous_scores[end]
    positions = []
    index = end
    for j in range(m - 1, -1, -1):
        positions.append(index)
        index = parents[j][index]
        if index < 0 and j > 0:
            return None
    positions.reverse()
    return score, positions


def _match_all(text, query):
    tokens = fold(query).split()
    if not tokens:
        return 0, []
    total = 0
    positions = []
    for token in tokens:
        matched = _match_token(text, token)
        if matched is None:
            return None
        score, found = matched
        total += score
        positions.extend(found)
    return total, sorted(set(positions))


def search(items, query, selector, *, limit=100):
    """Busca y ordena por score descendente, longitud, inicio e índice estable."""
    items = list(items)
    if limit <= 0:
        return []
    if not str(query).strip():
        return [{"item": item, "score": 0, "positions": [], "start": -1}
                for item in items[:limit]]
    results = []
    for address, item in enumerate(items):
        original = str(selector(item))
        folded, indexes = _fold_map(original)
        matched = _match_all(folded, query)
        if matched is None:
            continue
        score, positions = matched
        mapped = sorted({indexes[position] for position in positions if position < len(indexes)})
        start = mapped[0] if mapped else -1
        # Corto y temprano desempatan; address conserva orden original estable.
        results.append((-score, len(original), start, address,
                        {"item": item, "score": score, "positions": mapped, "start": start}))
    results.sort(key=lambda entry: entry[:4])
    return [entry[4] for entry in results[:limit]]
