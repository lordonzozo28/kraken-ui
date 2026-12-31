/*
 * A USB keyboard's reports as key events: which keys went down or up, the
 * held key's repeats and the character each press types (US layout). A USB
 * key number is SDL's scancode. usb_kbd.c's thread puts reports in and
 * sdl_wii.c takes events out, with no lock between them. Portable, so
 * pad-test covers it.
 */
#pragma once

#include <stdint.h>
#include <string.h>

#include <SDL3/SDL_keycode.h>
#include <SDL3/SDL_scancode.h>

#define XI_KEYS_REPORT 8 /* bytes: modifiers, 0, six keys */
#define XI_KEYS_QUEUE 256u
#define XI_KEYS_DELAY_MS 400u /* a held key starts to repeat */
#define XI_KEYS_EVERY_MS 40u
/*
 * A press lasts at least this long for the game, which looks at the keys
 * once a frame. A quick tap in a slow frame would be missed.
 */
#define XI_KEYS_HOLD_MS 60u

struct XiKeys {
	uint8_t was[XI_KEYS_REPORT]; /* the thread's: the last report */
	uint16_t queue[XI_KEYS_QUEUE]; /* scancode, bit 15: down */
	uint32_t head, tail;
	/* The rest is the reader's. */
	uint8_t held[SDL_SCANCODE_COUNT];
	uint32_t since[SDL_SCANCODE_COUNT];
	int caps, num_off;
	int repeat; /* the scancode repeating, 0 for none */
	uint32_t repeat_at;
};

struct XiKeyEvent {
	int scancode;
	int down, repeat;
	SDL_Keymod mod;
	char text; /* what the press types, 0 for nothing */
};

static inline void xi_keys_put(struct XiKeys *k, int sc, int down)
{
	uint32_t t = k->tail;

	if (t - __atomic_load_n(&k->head, __ATOMIC_ACQUIRE) >= XI_KEYS_QUEUE)
		return;
	k->queue[t % XI_KEYS_QUEUE] = (uint16_t)(sc | (down ? 0x8000 : 0));
	__atomic_store_n(&k->tail, t + 1, __ATOMIC_RELEASE);
}

static inline int xi_keys_in(const uint8_t *rep, uint8_t key)
{
	return memchr(rep + 2, key, XI_KEYS_REPORT - 2) != NULL;
}

/* A report. Zeros let go of every key: the keyboard is gone. */
static inline void xi_keys_report(struct XiKeys *k, const uint8_t *rep)
{
	if (rep[2] >= 1 && rep[2] <= 3) /* too many keys at once */
		return;
	for (int i = 0; i < 8; ++i)
		if ((k->was[0] ^ rep[0]) & 1 << i)
			xi_keys_put(k, SDL_SCANCODE_LCTRL + i, rep[0] >> i & 1);
	for (int i = 2; i < XI_KEYS_REPORT; ++i)
		if (k->was[i] > 3 && !xi_keys_in(rep, k->was[i]))
			xi_keys_put(k, k->was[i], 0);
	for (int i = 2; i < XI_KEYS_REPORT; ++i)
		if (rep[i] > 3 && !xi_keys_in(k->was, rep[i]))
			xi_keys_put(k, rep[i], 1);
	memcpy(k->was, rep, XI_KEYS_REPORT);
}

static inline SDL_Keymod xi_keys_mod(const struct XiKeys *k)
{
	static const SDL_Keymod bit[8] = {
		SDL_KMOD_LCTRL, SDL_KMOD_LSHIFT, SDL_KMOD_LALT, SDL_KMOD_LGUI,
		SDL_KMOD_RCTRL, SDL_KMOD_RSHIFT, SDL_KMOD_RALT, SDL_KMOD_RGUI,
	};
	unsigned int m = SDL_KMOD_NONE;

	for (int i = 0; i < 8; ++i)
		if (k->held[SDL_SCANCODE_LCTRL + i])
			m |= bit[i];
	if (k->caps)
		m |= SDL_KMOD_CAPS;
	if (!k->num_off)
		m |= SDL_KMOD_NUM;
	return (SDL_Keymod)m;
}

/* The character a key types with these modifiers, 0 for none. */
static inline char xi_keys_char(int sc, SDL_Keymod mod)
{
	/* from SDL_SCANCODE_1 and SDL_SCANCODE_SPACE */
	static const char digit[2][11] = { "1234567890", "!@#$%^&*()" };
	static const char sign[2][14] = { " -=[]\\\\;'`,./", " _+{}||:\"~<>?" };
	/* from SDL_SCANCODE_KP_DIVIDE; Enter has none */
	static const char pad[] = "/*-+\n1234567890.";
	const int shift = (mod & SDL_KMOD_SHIFT) != 0;

	if (sc >= SDL_SCANCODE_A && sc <= SDL_SCANCODE_Z)
		return (char)((shift != ((mod & SDL_KMOD_CAPS) != 0) ? 'A' :
								       'a') +
			      sc - SDL_SCANCODE_A);
	if (sc >= SDL_SCANCODE_1 && sc <= SDL_SCANCODE_0)
		return digit[shift][sc - SDL_SCANCODE_1];
	if (sc >= SDL_SCANCODE_SPACE && sc <= SDL_SCANCODE_SLASH)
		return sign[shift][sc - SDL_SCANCODE_SPACE];
	if (sc == SDL_SCANCODE_NONUSBACKSLASH)
		return shift ? '|' : '\\';
	if (sc >= SDL_SCANCODE_KP_DIVIDE && sc <= SDL_SCANCODE_KP_PERIOD &&
	    sc != SDL_SCANCODE_KP_ENTER &&
	    (sc <= SDL_SCANCODE_KP_PLUS || (mod & SDL_KMOD_NUM)))
		return pad[sc - SDL_SCANCODE_KP_DIVIDE];
	return 0;
}

/* SDL's name for a key: its character, or a number made of the scancode. */
static inline SDL_Keycode xi_keys_code(int sc, SDL_Keymod mod)
{
	char c;

	switch (sc) {
	case SDL_SCANCODE_UNKNOWN:
		return SDLK_UNKNOWN;
	case SDL_SCANCODE_RETURN:
		return SDLK_RETURN;
	case SDL_SCANCODE_ESCAPE:
		return SDLK_ESCAPE;
	case SDL_SCANCODE_BACKSPACE:
		return SDLK_BACKSPACE;
	case SDL_SCANCODE_TAB:
		return SDLK_TAB;
	case SDL_SCANCODE_DELETE:
		return SDLK_DELETE;
	default:
		break;
	}
	c = sc < SDL_SCANCODE_CAPSLOCK || sc == SDL_SCANCODE_NONUSBACKSLASH ?
		    xi_keys_char(sc, mod) :
		    0;
	return c ? (SDL_Keycode)(unsigned char)c : SDL_SCANCODE_TO_KEYCODE(sc);
}

static inline void xi_keys_fill(const struct XiKeys *k, struct XiKeyEvent *e,
				int sc, int down, int repeat)
{
	e->scancode = sc;
	e->down = down;
	e->repeat = repeat;
	e->mod = xi_keys_mod(k);
	/* Ctrl and Alt make a shortcut of the key. */
	e->text = down && !(e->mod &
			    (SDL_KMOD_CTRL | SDL_KMOD_ALT | SDL_KMOD_GUI)) ?
			  xi_keys_char(sc, e->mod) :
			  0;
}

/* The next event at now_ms, in the order typed. 0: none for now. */
static inline int xi_keys_next(struct XiKeys *k, uint32_t now_ms,
			       struct XiKeyEvent *e)
{
	const uint32_t h = k->head;

	if (h != __atomic_load_n(&k->tail, __ATOMIC_ACQUIRE)) {
		const uint16_t q = k->queue[h % XI_KEYS_QUEUE];
		const int sc = q & 0x7FFF, down = q >> 15;

		if (!down && now_ms - k->since[sc] < XI_KEYS_HOLD_MS)
			return 0;
		__atomic_store_n(&k->head, h + 1, __ATOMIC_RELEASE);
		k->held[sc] = (uint8_t)down;
		if (down) {
			k->since[sc] = now_ms;
			k->caps ^= sc == SDL_SCANCODE_CAPSLOCK;
			k->num_off ^= sc == SDL_SCANCODE_NUMLOCKCLEAR;
		}
		if (down && sc < SDL_SCANCODE_LCTRL) {
			k->repeat = sc;
			k->repeat_at = now_ms + XI_KEYS_DELAY_MS;
		} else if (k->repeat == sc) {
			k->repeat = 0;
		}
		xi_keys_fill(k, e, sc, down, 0);
		return 1;
	}
	if (k->repeat && (int32_t)(now_ms - k->repeat_at) >= 0) {
		/* From now on, so a long frame makes one repeat, not many. */
		k->repeat_at = now_ms + XI_KEYS_EVERY_MS;
		xi_keys_fill(k, e, k->repeat, 1, 1);
		return 1;
	}
	return 0;
}
