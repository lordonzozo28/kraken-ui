/*
 * A USB keyboard through IOS, in the boot protocol every plain keyboard
 * knows. libogc's own driver waits for a key press before it can stop, so
 * the way out would hang. Here a thread looks for a keyboard and each read
 * is a request IOS answers later: no call is left waiting inside IOS, which
 * the way out checks for (xi_ios_busy_others).
 */
#include "usb_kbd.h"

#include <stdlib.h>

#include <ogc/cache.h>
#include <ogc/lwp.h>
#include <ogc/semaphore.h>
#include <ogc/usb.h>
#include <unistd.h>

#include "app_wii.h"
#include "exit_wii.h"

#define KBD_PRIO (XI_WII_GAME_PRIORITY + 2)
#define LOOK_US 2000000u
#define LOOK_MAX 8 /* devices looked at */

struct KbdPort {
	uint8_t endpoint, interface, alternate, config;
};

static uint8_t g_stack[16 * 1024] __attribute__((aligned(32)));
static lwp_t g_thread = LWP_THREAD_NULL;
static sem_t g_sem = LWP_SEM_NULL;
static struct XiKeys g_keys;
/* IOS writes here, so no other data shares its cache lines. */
static uint8_t g_report[32] __attribute__((aligned(32)));
static s32 g_read; /* the last read's result */
static s32 g_fd = -1;
static int g_quit;

/* Runs in the interrupt that brings IOS's answer. */
static s32 read_done(s32 result, void *arg)
{
	(void)arg;
	__atomic_store_n(&g_read, result, __ATOMIC_RELEASE);
	LWP_SemPost(g_sem);
	return 0;
}

/* The device's keyboard interface, if it has one. */
static int find_port(s32 fd, struct KbdPort *p)
{
	usb_devdesc d;
	int found = 0;

	if (USB_GetDescriptors(fd, &d) < 0)
		return 0;
	for (int c = 0; c < d.bNumConfigurations && !found; ++c) {
		const usb_configurationdesc *conf = &d.configurations[c];

		for (int i = 0; i < conf->bNumInterfaces && !found; ++i) {
			const usb_interfacedesc *f = &conf->interfaces[i];

			if (f->bInterfaceClass != USB_CLASS_HID ||
			    f->bInterfaceSubClass != USB_SUBCLASS_BOOT ||
			    f->bInterfaceProtocol != USB_PROTOCOL_KEYBOARD)
				continue;
			for (int n = 0; n < f->bNumEndpoints && !found; ++n) {
				const usb_endpointdesc *e = &f->endpoints[n];

				if (e->bmAttributes != USB_ENDPOINT_INTERRUPT ||
				    !(e->bEndpointAddress & USB_ENDPOINT_IN))
					continue;
				p->endpoint = e->bEndpointAddress;
				p->interface = f->bInterfaceNumber;
				p->alternate = f->bAlternateSetting;
				p->config = conf->bConfigurationValue;
				found = 1;
			}
		}
	}
	USB_FreeDescriptors(&d);
	return found;
}

static int set_up(s32 fd, const struct KbdPort *p)
{
	u8 config = 0;

	if (USB_GetConfiguration(fd, &config) < 0)
		return 0;
	if (config != p->config && USB_SetConfiguration(fd, p->config) < 0)
		return 0;
	if (p->alternate &&
	    USB_SetAlternativeInterface(fd, p->interface, p->alternate) < 0)
		return 0;
	/* 0: the boot protocol */
	return USB_WriteCtrlMsg(fd, USB_REQTYPE_INTERFACE_SET,
				USB_REQ_SETPROTOCOL, 0, p->interface, 0,
				NULL) >= 0;
}

/* Opens the first keyboard found. */
static int open_one(struct KbdPort *p)
{
	static usb_device_entry dev[LOOK_MAX] __attribute__((aligned(32)));
	u8 n = 0;

	memset(dev, 0, sizeof(dev));
	if (USB_GetDeviceList(dev, LOOK_MAX, USB_CLASS_HID, &n) < 0)
		return 0;
	for (int i = 0; i < n && i < LOOK_MAX; ++i) {
		s32 fd = -1;

		if (!dev[i].vid || USB_OpenDevice(dev[i].device_id, dev[i].vid,
						  dev[i].pid, &fd) < 0)
			continue;
		if (find_port(fd, p) && set_up(fd, p)) {
			__atomic_store_n(&g_fd, fd, __ATOMIC_RELEASE);
			return 1;
		}
		USB_CloseDevice(&fd);
	}
	return 0;
}

/* The thread and the way out may both come here: one of them closes it. */
static void close_it(void)
{
	s32 fd = __atomic_exchange_n(&g_fd, -1, __ATOMIC_ACQ_REL);

	if (fd >= 0)
		USB_CloseDevice(&fd);
}

static int quitting(void)
{
	return __atomic_load_n(&g_quit, __ATOMIC_ACQUIRE) || xi_wii_exiting();
}

static void read_reports(const struct KbdPort *p)
{
	static const uint8_t none[XI_KEYS_REPORT];

	while (!quitting()) {
		s32 fd = __atomic_load_n(&g_fd, __ATOMIC_ACQUIRE);

		if (fd < 0 ||
		    USB_ReadIntrMsgAsync(fd, p->endpoint, XI_KEYS_REPORT,
					 g_report, read_done, NULL) < 0)
			break;
		LWP_SemWait(g_sem);
		if (__atomic_load_n(&g_read, __ATOMIC_ACQUIRE) < 0)
			break;
		DCInvalidateRange(g_report, sizeof(g_report));
		xi_keys_report(&g_keys, g_report);
	}
	xi_keys_report(&g_keys, none);
}

static void *kbd_main(void *arg)
{
	struct KbdPort p;

	(void)arg;
	/* It ends by itself, so the way out need not park it. */
	xi_wii_exit_thread();
	while (!quitting()) {
		if (open_one(&p)) {
			xi_logf("[keyboard] a USB keyboard is connected");
			read_reports(&p);
			close_it();
			xi_logf("[keyboard] the USB keyboard is gone (%d)",
				(int)g_read);
		}
		usleep(LOOK_US);
	}
	return NULL;
}

/*
 * For the way out: IOS must write no report into this memory once another
 * program has it.
 */
static void kbd_stop(void)
{
	__atomic_store_n(&g_quit, 1, __ATOMIC_RELEASE);
	close_it();
}

void xi_usb_kbd_start(void)
{
	const char *e = getenv("FFXI_WII_KBD");

	if (e && *e == '0')
		return;
	xi_wii_exit_keyboard = kbd_stop;
	if (USB_Initialize() < 0 || LWP_SemInit(&g_sem, 0, 1) < 0 ||
	    LWP_CreateThread(&g_thread, kbd_main, NULL, g_stack,
			     sizeof(g_stack), KBD_PRIO) < 0)
		xi_logf("[keyboard] USB keyboards are off: the thread did not start");
}

int xi_usb_kbd_next(uint32_t now_ms, struct XiKeyEvent *e)
{
	return xi_keys_next(&g_keys, now_ms, e);
}

SDL_Keymod xi_usb_kbd_mod(void)
{
	return xi_keys_mod(&g_keys);
}
