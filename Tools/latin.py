"""Turn a word of the vowelled Tanzil Uthmani text into Ayah Loop's Latin hint.

Nothing here knows any verse. Every sound comes from a letter or a sign that is
written in the word, so a hint can only be as right as the text it is read from.
Words that carry a sign this alphabet cannot show return None and get no hint.

The style is the one the first four surahs already used: macrons mark long
vowels, doubled letters show shadda, the article joins its sun letter, written
endings are kept, and each word is given on its own (a shadda that only joins
it to the word before is not shown).
"""
import re

FATHATAN, DAMMATAN, KASRATAN = "\u064b", "\u064c", "\u064d"
FATHA, DAMMA, KASRA, SHADDA, SUKUN = "\u064e", "\u064f", "\u0650", "\u0651", "\u0652"
MADDAH, HAMZA_ABOVE, DAGGER, WASLA = "\u0653", "\u0654", "\u0670", "\u0671"
HIGH_SEEN, SILENT, SILENT_IF_JOINED = "\u06dc", "\u06df", "\u06e0"
MEEM_HIGH, LOW_SEEN, SMALL_WAW, SMALL_YEH = "\u06e2", "\u06e3", "\u06e5", "\u06e6"
SMALL_NOON, IMALA, ISHMAM, TASHEEL, MEEM_LOW = "\u06e8", "\u06ea", "\u06eb", "\u06ec", "\u06ed"
TATWEEL, ALEF, MAKSURA = "\u0640", "\u0627", "\u0649"

VOWELS = {FATHA: "a", DAMMA: "u", KASRA: "i"}
TANWEEN = {FATHATAN: "an", DAMMATAN: "un", KASRATAN: "in"}
LONG = {"a": "ā", "i": "ī", "u": "ū"}
HAMZAS = "ءأإؤئ"
SUN = "تثدذرزسشصضطظلن"
CONSONANTS = {
    "ب": "b", "ت": "t", "ة": "t", "ث": "th", "ج": "j", "ح": "ḥ", "خ": "kh", "د": "d", "ذ": "dh",
    "ر": "r", "ز": "z", "س": "s", "ش": "sh", "ص": "ṣ", "ض": "ḍ", "ط": "ṭ", "ظ": "ẓ", "ع": "ʿ",
    "غ": "gh", "ف": "f", "ق": "q", "ك": "k", "ل": "l", "م": "m", "ن": "n", "ه": "h", "و": "w",
    "ي": "y", MAKSURA: "y", **{h: "ʾ" for h in HAMZAS},
}
# The opening letters of 29 surahs are recited by their names.
NAMES = {
    "ا": "alif", "ل": "lām", "م": "mīm", "ص": "ṣād", "ر": "rā", "ك": "kāf", "ه": "hā", "ي": "yā",
    "ع": "ʿayn", "ط": "ṭā", "س": "sīn", "ح": "ḥā", "ق": "qāf", "ن": "nūn",
}
# Words that begin with kasra although a damma follows: the nouns ism, ibn and
# imru', and the verbs whose damma is not original (quran-transcript, MIT,
# begin_with_hamzat_wasl.json: "nouns" and "damma_aarida_verbs"; ٱمْضُوا۟ is the
# same kind of verb and only occurs with a prefix or in 15:65).
KASRA_START = re.compile("^ٱ(سْم|بْن|مْر[َُِ]?[ؤئأ]|مْشُوا|قْضُو|ئْتُو|مْضُوا)")


class Letter:
    __slots__ = ("base", "marks")

    def __init__(self, base):
        self.base, self.marks = base, ""

    def has(self, *marks):
        return any(m in self.marks for m in marks)

    @property
    def vowel(self):
        return next((VOWELS[m] for m in self.marks if m in VOWELS), None)

    @property
    def tanween(self):
        return next((TANWEEN[m] for m in self.marks if m in TANWEEN), None)


def letters(word):
    result = []
    for ch in word:
        if ch in (SMALL_WAW, SMALL_YEH, DAGGER) or not (0x064B <= ord(ch) <= 0x0655 or 0x06D6 <= ord(ch) <= 0x06ED):
            result.append(Letter(ch))
        elif ch == HAMZA_ABOVE and len(result) > 1 and result[-1].base == DAGGER:
            result[-2].marks += ch  # tatweel, fatha, dagger alif, hamza: the hamza sits on the tatweel
        else:
            result[-1].marks += ch
    for letter in result:
        if letter.base == TATWEEL and letter.has(HAMZA_ABOVE):
            letter.base = "ء"
    return result


def is_opening_letters(word):
    return not any(m in word for m in (*VOWELS, *TANWEEN, SUKUN, WASLA)) and all(
        l.base in NAMES for l in letters(word))


def _divine_name(ls, i):
    """lam, lam with shadda and fatha, then ha as the last letter or before -mma: Allah, Allahumma."""
    if not (i + 1 < len(ls) and ls[i].base == "ل" and ls[i].has(SHADDA) and ls[i].vowel == "a"):
        return False
    rest = ls[i + 1:]
    return rest[0].base == "ه" and (len(rest) == 1 or (len(rest) == 2 and rest[1].base == "م" and rest[1].has(SHADDA)))


def _article(ls, i):
    """True when the lam at i is the article, given that a wasla or li-/la- stands before it."""
    lam, after = ls[i], ls[i + 1] if i + 1 < len(ls) else None
    if lam.base != "ل" or after is None:
        return False
    if lam.has(SUKUN):
        return after.base not in SUN  # ٱلْتَقَى and the like are verbs
    if lam.marks == "":
        return after.base in SUN and after.has(SHADDA) and not _divine_name(ls, i + 1)
    return False


def _joined_article(ls, i):
    """The article and a first lam written as one lam with shadda, as in ٱلَّيْلِ. The relative pronouns are not that."""
    if not (ls[i].base == "ل" and ls[i].has(SHADDA)) or _divine_name(ls, i):
        return False
    after = ls[i + 1:]
    if after and after[0].base == DAGGER:
        after = after[1:]
        return not (after and (after[0].base in "تء" ))
    return not (after and after[0].base in "ذت")


def latin(word, last=False):
    """The hint for one word. `last` says that the ayah ends with it."""
    if any(m in word for m in (IMALA, ISHMAM, TASHEEL)):
        return None
    ls = letters(word)
    if is_opening_letters(word):
        return "-".join(NAMES[l.base] for l in ls)

    out = []          # sounds, each a consonant, a vowel or a hyphen
    i, n = 0, len(ls)

    def vowel_out(letter):
        if letter.vowel:
            out.append(letter.vowel)
        elif letter.tanween:
            out.append(letter.tanween)

    def lengthen():
        if out and out[-1] in LONG:
            out[-1] = LONG[out[-1]]
            return True
        return bool(out) and out[-1] in LONG.values()

    def prefix_only():
        """Everything so far is one-letter particles (wa-, fa-, bi-, li-, la-, ka-, sa-, a-) or yā-/hā-."""
        return re.fullmatch(r"(a)?(wa|fa)?(sa|la|li|bi|ka|yā|hā)?", "".join(out)) is not None and out

    while i < n:
        l = ls[i]
        following = ls[i + 1] if i + 1 < n else None

        if l.has(SILENT) or l.base == TATWEEL:
            i += 1
            continue
        if l.base == WASLA:
            first, second = ls[i + 1], ls[i + 2] if i + 2 < n else None
            lam_next = first.base == "ل"
            if not out:
                if lam_next and (_article(ls, i + 1) or not first.has(SUKUN)):
                    out.append("a")
                else:
                    ruling = first.vowel if first.has(SHADDA) else second.vowel
                    out.append("u" if ruling == "u" and not KASRA_START.match(word) else "i")
            if lam_next and _article(ls, i + 1):
                if first.has(SUKUN):
                    out += ["l", "-"]
                else:
                    out += [CONSONANTS[ls[i + 2].base], "-"]
                i += 2
                _consonant(ls[i], ls, i, out, vowel_out, first_letter=True)
                i += 1
                continue
            if lam_next and _joined_article(ls, i + 1):
                out += ["l", "-"]
                i += 1
                _consonant(ls[i], ls, i, out, vowel_out, first_letter=True)
                i += 1
                continue
            i += 1
            continue
        if l.base == "ل" and i > 0 and _article(ls, i) and (
                (ls[i - 1].base == "ل" and ls[i - 1].vowel and prefix_only()) or
                (i == 2 and ls[1].base == ALEF and ls[0].base == "ء")):
            # li- and la- before the article drop its alif; ءَآلْ is the question particle and the article.
            out += ["l", "-"] if l.has(SUKUN) else [CONSONANTS[ls[i + 1].base], "-"]
            i += 1
            _consonant(ls[i], ls, i, out, vowel_out, first_letter=True)
            i += 1
            continue
        if l.base == "ل" and i == 0 and l.has(SUKUN) and following.base in HAMZAS:
            out += ["l", "-"]  # the article in لْـَٔيْكَةِ, written without its alif
            i += 1
            _consonant(ls[i], ls, i, out, vowel_out, first_letter=True)
            i += 1
            continue
        if l.base == ALEF:
            if l.has(SILENT_IF_JOINED) and not last:
                pass
            elif out and out[-1] == "an":
                pass
            elif not lengthen() or out[-1] != "ā":
                raise ValueError(f"alif without fatha in {word}")
            i += 1
            continue
        if l.base == DAGGER:
            if not lengthen() or out[-1] != "ā":
                raise ValueError(f"dagger alif without fatha in {word}")
            i += 1
            continue
        if l.base in (SMALL_WAW, SMALL_YEH):
            if l.vowel:
                out.append("w" if l.base == SMALL_WAW else "y")
                vowel_out(l)
            elif not lengthen() or out[-1] != ("ū" if l.base == SMALL_WAW else "ī"):
                raise ValueError(f"small vowel letter without its vowel in {word}")
            i += 1
            continue
        plain = not l.vowel and not l.tanween and not l.has(SHADDA, SUKUN)
        if plain and l.base in ("و", "ي", MAKSURA) and out:
            before = out[-1]
            if following is not None and following.base == DAGGER and before == "a":
                i += 1  # a silent seat for the dagger alif, as in ٱلصَّلَوٰةَ and عَلَىٰ
                continue
            if l.base == "و" and before in ("u", "ū"):
                lengthen(); i += 1; continue
            if l.base != "و" and before in ("i", "ī"):
                lengthen(); i += 1; continue
            if l.base == MAKSURA and before == "a":
                lengthen(); i += 1; continue
            if l.base == MAKSURA and before == "an":
                i += 1; continue
        if l.base in HAMZAS and (l.vowel or l.tanween):
            if not out:
                vowel_out(l); i += 1; continue
            root_word = re.match("^[وفأ]?َ?[وف]?َ?سَأَل", word)
            opens_word = l.base in "أإ" or (following is not None and following.base in (ALEF, DAGGER) and l.vowel == "a")
            if prefix_only() and opens_word and not root_word:
                out.append("-")
                vowel_out(l); i += 1; continue
        if plain and following is not None and following.has(SHADDA) and l.base in CONSONANTS:
            i += 1  # written without sukun: swallowed by the doubled letter after it, as in عَبَدتُّمْ
            continue
        _consonant(l, ls, i, out, vowel_out, first_letter=(i == 0))
        i += 1

    text = ""
    for part in out:
        # Keep a t, d, s or k apart from a following h, so that it is not read as th, dh, sh or kh.
        if part == "h" and text and text[-1] in "tdsk":
            text += "-"
        text += part
    return text


def _consonant(l, ls, i, out, vowel_out, first_letter):
    if l.base not in CONSONANTS:
        raise ValueError(f"unexpected letter U+{ord(l.base):04X}")
    sound = "s" if l.base == "ص" and l.has(HIGH_SEEN) else CONSONANTS[l.base]
    if sound == "ʾ" and first_letter:
        sound = ""
    if l.has(SMALL_NOON):
        out.append(sound); vowel_out(l); out.append("n")
        return
    if sound:
        out.append(sound)
        if l.has(SHADDA) and not first_letter:
            out.append(sound)
    if _divine_name(ls, i):
        out.append("ā")
    else:
        vowel_out(l)
