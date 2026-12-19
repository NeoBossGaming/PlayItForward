// Rude-name filter for player names.
//
// NEO: PLEASE REVIEW THESE LISTS. Add or remove words freely, they are plain
// lowercase letters. Matching is forgiving on purpose:
//   - upper/lower case does not matter ("FuCk")
//   - look-alike characters count as letters ("sh1t", "b4bi", "4njing")
//   - separators are ignored ("a.n.j.i.n.g", "k o n t o l")
//   - repeated letters collapse ("fuuuuck")
//
// BLOCKED_PARTS are blocked anywhere inside a name. BLOCKED_WORDS are short
// words that would hit innocent names if matched anywhere (for example "asu"
// is inside "pasuruan"), so they only block when they are the whole name or
// one whole word of the name ("Asu Banget" is blocked, "Pasuruan" is not).

const BLOCKED_PARTS = [
  // English
  "fuck", "shit", "bitch", "bastard", "asshole", "pussy", "whore",
  "slut", "nigger", "nigga", "faggot", "motherfucker", "dickhead", "cocksucker",
  "rapist", "hitler",
  // Indonesian
  "anjing", "anjink", "bangsat", "bajingan", "kontol", "memek", "ngentot",
  "jancok", "jancuk", "dancok", "pukimak", "keparat", "brengsek",
  "sialan", "kampret", "goblok", "tolol", "bokep", "pelacur", "lonte",
  "jablay", "kimak", "bencong", "cabul",
];

const BLOCKED_WORDS = [
  // English
  "dick", "cock", "fag", "sex", "cum", "tits", "anal", "rape", "kkk", "cunt",
  "porn", "nazi",
  // Indonesian
  "asu", "babi", "perek", "sange", "pepek", "itil", "puki", "coli",
  "colmek", "ngewe", "bego", "setan", "idiot", "bodoh", "ngocok", "peler",
  "pantek", "bgst", "bgsd",
];

// Characters that stand in for letters
const LOOK_ALIKES = {
  "0": "o", "1": "i", "!": "i", "|": "i", "3": "e", "4": "a", "@": "a",
  "5": "s", "$": "s", "7": "t", "+": "t", "8": "b", "9": "g",
};

// Lowercase, swap look-alikes for letters, drop everything that is not a
// letter, and collapse repeated letters ("fuuuck" -> "fuck").
const normalize = (text) => {
  let result = "";
  for (const character of text.toLowerCase()) {
    const letter = LOOK_ALIKES[character] || character;
    if (letter >= "a" && letter <= "z") {
      result += letter;
    }
  }
  return result.replace(/(.)\1+/g, "$1");
};

const BLOCKED_PART_KEYS = BLOCKED_PARTS.map(normalize);
const BLOCKED_WORD_KEYS = new Set(BLOCKED_WORDS.map(normalize));

// True when the name is fine to show on a board
const isNameAllowed = (name) => {
  const whole = normalize(name);
  if (BLOCKED_PART_KEYS.some((part) => whole.includes(part))) {
    return false;
  }
  if (BLOCKED_WORD_KEYS.has(whole)) {
    return false;
  }
  // Short words: check each separated word of the name on its own
  return !name.split(/[ ._-]+/).some((word) => {
    return BLOCKED_WORD_KEYS.has(normalize(word));
  });
};

module.exports = {isNameAllowed};
