/* DirectSound 8 on SDL3 audio (dsound.c). */
#pragma once
#if defined(FFXI_WII) || defined(XI_WII_HOST_TEST)
#include <stdint.h>
#endif

/* Registers the shims (before the images are mapped). */
void dsound_init(void);
/* Builds the COM vtables in guest memory (once the guest heap is up). */
void dsound_setup(void);

/*
 * Silences this program, for a game that shares a window with others and is
 * not the active one (host/wall). Addon sounds check dsound_muted.
 */
void dsound_mute(int on);
int dsound_muted(void);

/* What the game has done with DirectSound, for the log: plain counters, updated where it happens. */
typedef struct DsStats {
	unsigned made, failed, live, peak_live, dups;
	unsigned plays, peak_playing, lock_failed, notifies, notify_refused;
	unsigned qi_missed,
		qi_last; /* QueryInterface asked for something we lack: the IID's first dword */
	unsigned fail_tag, fail_ch, fail_bits, fail_rate,
		fail_flags; /* the last buffer refused */
#if defined(FFXI_WII) || defined(XI_WII_HOST_TEST)
	/* The sample memory: live bytes, and the largest buffer made. */
	unsigned int live_bytes, largest;
	/*
	 * The direct output: buffers playing at the last block; buffer pages
	 * pinned now and at most; pins and unpins; plays left unpinned (over
	 * FFXI_WII_AUDIO_PIN_KB, or a pin failed); buffer-blocks played as
	 * silence (not pinned); frames walked owed (g_mix was busy);
	 * notifications deferred.
	 */
	unsigned int playing_now, pinned_bytes, pinned_peak, pins, unpins,
		pin_refused, silent, owed, deferred;
#endif
} DsStats;
void dsound_stats(DsStats *out);
#if defined(FFXI_WII) || defined(XI_WII_HOST_TEST)
/* The direct output: blocks its thread found g_mix busy for. */
unsigned int dsound_missed(void);
/*
 * The direct output, from a game thread: the playing buffers' cursors walk
 * frames output frames with nothing mixed, notifications and stops as the
 * mixer's. sdl_wii.c calls it while its output gives no blocks.
 */
void dsound_direct_walk(uint32_t frames);
/* The platform's (sdl_wii.c): what the output is given is dropped. */
int xi_audio_output_dropped(void);
#endif
/* From the main thread (user32's pump, user32_pump_hook): a [dsound] line every 10 s when something changed. On the Switch
 * always, elsewhere with FFXI_AUDIO_STATS=1. */
void dsound_report(void);

/* Pauses (1) or resumes (0) the game's audio output device. */
void dsound_pause_output(int pause);
/* iPhone (ios_hinge.m): the output muted (0) or heard (1) with the stream still running; opened again
 * after iOS resets its media services */
void dsound_set_gain(float gain);
void dsound_reopen_output(void);
/* The player's Mute (kept across launches, sound.txt in the app's data folder), on top of the gain above */
int dsound_muted(void);
void dsound_set_muted(int muted);
/* A hush for a while on top of both, 0 (silent) to 1, never kept: the iPhone's login cover */
void dsound_set_hush(float level);
float dsound_hush(void); /* (r17j) the hush now (1: none) */
/* The output's callbacks so far: when it stops advancing, the output has stopped */
unsigned dsound_output_ticks(void);
int dsound_output_open(void);
/* The output closed and opened again from scratch (Sound reset); 1 when it is open */
int dsound_reset_output(void);
