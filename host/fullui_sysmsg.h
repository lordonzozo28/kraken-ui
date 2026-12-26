/* fullui_sysmsg.h (r17n): a system message's own words for the host's alert card, or nothing.

Onzozo, 2026-12-09, after a disconnect timeout: the card read "Choose one" over a single OK, no message. The window was
the game's "ok" message window (1 item, OK); its words ("No response from the FINAL FANTASY XI server.") were read by
the text tap into the window's model (fullui.log "model: ... texts={...}") but the alert's title only looked at the
handler's question (fu_question) and the NPC's last line, then fell back to the invented "Choose one".

fusm_text joins the window's painted lines (the model's texts, top to bottom) into one title, only when every line was
read whole: no U+FFFD (a glyph the tap could not read), no line at the model's length limit (maybe cut), and all of it
fits in the caller's buffer. Never trimmed: error codes (FFXI-3xxx, POL-xxxx) stay exact. 1 the real words are in out;
0 none, unreadable or too long: the caller hands the window back to the game (its own window and the cluster), never
an invented title. Lines that are only one of the window's captions (an "OK" read as text) are left out. */
#ifndef FULLUI_SYSMSG_H
#define FULLUI_SYSMSG_H
#include <string.h>

#define FUSM_LINE 160

static inline int fusm_text(const char (*ts)[FUSM_LINE], int nt,
			    const char (*caps)[40], int ncap, char *out,
			    int cap)
{
	int at = 0, any = 0;
	if (!out || cap < 2)
		return 0;
	out[0] = 0;
	for (int i = 0; i < nt; ++i) {
		const char *s = ts[i];
		while (*s == ' ')
			++s;
		int len = (int)strlen(s);
		while (len > 0 && s[len - 1] == ' ')
			--len;
		if (!len)
			continue;
		if ((int)strlen(ts[i]) >= FUSM_LINE - 1)
			return 0; /* (at the model's limit: maybe cut) */
		if (strstr(s, "\xEF\xBF\xBD"))
			return 0; /* (a glyph not read: a part-read message is no message) */
		int is_cap = 0;
		for (int k = 0; k < ncap && !is_cap; ++k)
			is_cap = (int)strlen(caps[k]) == len &&
				 !strncmp(caps[k], s, (size_t)len);
		if (is_cap)
			continue;
		if (at + (any ? 1 : 0) + len + 1 > cap)
			return 0; /* (never trimmed) */
		if (any)
			out[at++] = ' ';
		memcpy(out + at, s, (size_t)len);
		at += len;
		out[at] = 0;
		any = 1;
	}
	return any;
}

#endif
