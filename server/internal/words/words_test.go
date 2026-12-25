package words

import "testing"

func TestClean(t *testing.T) {
	for in, want := range map[string]string{
		"  iyi   oyun!\n":                        "iyi oyun!",
		"sık sık oynarım, sıkıldım":              "sık sık oynarım, sıkıldım",
		"got it, I am classic":                   "got it, I am classic",
		"amk ya":                                 "*** ya",
		"S1KT1R git":                             "*** git",
		"s.i.k.t.i.r":                            "***",
		"ORRROSPU çocuğu":                        "*** çocuğu",
		"yaz bana kotu.site.com/x tamam mı":      "yaz bana *** tamam mı",
		"numaram 0532 123 45 67":                 "numaram ***",
		"3 kare uç, 25 puan":                     "3 kare uç, 25 puan",
		"a\u0301\u0301\u0301b\u202ec \U0001f986": "ab c \U0001f986",
		"\u200b":                                 "",
	} {
		if got := Clean(in); got != want {
			t.Errorf("Clean(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestRude(t *testing.T) {
	for name, want := range map[string]bool{"Vakvak": false, "Paytak_1": false, "Sıkıcı": false, "x_0r0spu_x": true, "amk": true, "Fuck You": true} {
		if Rude(name) != want {
			t.Errorf("Rude(%q) = %v", name, !want)
		}
	}
}
