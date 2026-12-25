// Package words keeps bad words, links and phone numbers out of what players
// write to each other. It does no I/O.
package words

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
)

const mask = "***"

// shortcut: short word lists for Turkish and English, extend them from the reports that come in.
var (
	// Whole words, as written: their beginnings are also those of innocent words.
	exact = []string{"amk", "amq", "aq", "mq", "oç", "sik", "siki", "sikim", "sikin", "sikti", "siker", "sikiş", "sikis", "sikik", "göt", "götü", "götün", "götüne",
		"piç", "pic", "piçi", "piçler", "amına", "amina", "amını", "amini", "yarak", "yarağım", "taşak", "tasak", "dick", "cock", "pussy", "cunt", "slut", "nazi", "nigger", "niggers", "nigga", "faggot"}
	// Beginnings of words, folded.
	stems = []string{"orospu", "orusbu", "siktir", "sikey", "sikerim", "sikecem", "siktig", "sikis", "amcik", "yarag", "pezeven", "gotver", "ibne", "fahise", "kahpe", "gavat",
		"fuck", "motherf", "shit", "bitch", "whore", "porno", "ashole"}

	links  = regexp.MustCompile(`(?i)(https?://|www\.)\S+|[\w.-]+\.(com|net|org|io|me|gg|tr|co|xyz|app|link|ru|tv)\b\S*`)
	digits = regexp.MustCompile(`\+?\d(?:[\s().-]*\d){6,}`)
	lower  = strings.NewReplacer("İ", "i", "I", "i")
	folder = strings.NewReplacer("ç", "c", "ğ", "g", "ı", "i", "ö", "o", "ş", "s", "ü", "u", "0", "o", "1", "i", "3", "e", "4", "a", "5", "s", "@", "a", "$", "s", "!", "i")
)

// fold undoes the usual disguises: marks, digits for letters, repeated letters.
func fold(word string) string {
	var b strings.Builder
	last := rune(0)
	for _, c := range folder.Replace(word) {
		if unicode.IsLetter(c) && c != last {
			b.WriteRune(c)
			last = c
		}
	}
	return b.String()
}

func bad(word string) bool {
	word = strings.ToLower(lower.Replace(word))
	parts := strings.FieldsFunc(word, func(c rune) bool { return !unicode.IsLetter(c) })
	for _, w := range append(parts, strings.Join(parts, "")) {
		if slices.Contains(exact, w) {
			return true
		}
	}
	for _, w := range append(parts, word) {
		w = fold(w)
		if slices.ContainsFunc(stems, func(s string) bool { return strings.HasPrefix(w, s) }) {
			return true
		}
	}
	return false
}

// Clean gives a line of chat fit to send: one line, with what is not allowed
// masked.
func Clean(line string) string {
	line = strings.Map(func(c rune) rune {
		switch {
		case unicode.In(c, unicode.Mn, unicode.Me): // marks piled on letters
			return -1
		case !unicode.IsPrint(c):
			return ' '
		}
		return c
	}, line)
	line = digits.ReplaceAllString(links.ReplaceAllString(line, mask), mask)
	out := strings.Fields(line)
	for i, w := range out {
		if bad(w) {
			out[i] = mask
		}
	}
	return strings.Join(out, " ")
}

// Rude reports whether a name has a bad word, also in the middle.
func Rude(name string) bool {
	whole := fold(strings.ToLower(lower.Replace(name)))
	return slices.ContainsFunc(strings.Fields(name), bad) ||
		slices.ContainsFunc(stems, func(s string) bool { return len(s) > 4 && strings.Contains(whole, s) })
}
