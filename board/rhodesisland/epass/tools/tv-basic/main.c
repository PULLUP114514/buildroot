// SPDX-License-Identifier: MIT
#include "basic.h"
#include <errno.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define FIFO "/run/tv-basic.in"
#define PIXELS (720 * 576)
#define BYTES (PIXELS * sizeof(uint16_t))

static int FindKeyboard(void)
{
	for (int i = 0; i < 32; i++) {
		char name[40];
		uint8_t keys[KEY_MAX / 8 + 1] = {0};
		snprintf(name, sizeof(name), "/dev/input/event%d", i);
		int fd = open(name, O_RDONLY | O_NONBLOCK);
		if (fd < 0)
			continue;
		if (ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keys)), keys) > 0 &&
		    (keys[KEY_A / 8] & (1 << (KEY_A % 8))) &&
		    (keys[KEY_Z / 8] & (1 << (KEY_Z % 8))) &&
		    (keys[KEY_ENTER / 8] & (1 << (KEY_ENTER % 8))))
			return fd;
		close(fd);
	}
	return -1;
}

static void KeyEvent(struct Basic *b, const struct input_event *e, unsigned *shift)
{
	static const char plain[] = "1234567890-=\b\tqwertyuiop[]\n asdfghjkl;'\x60 \\zxcvbnm,./";
	static const char upper[] = "!@#$%^&*()_+\b\tQWERTYUIOP{}\n ASDFGHJKL:\"~ |ZXCVBNM<>?";
	_Static_assert(sizeof(plain) == KEY_SLASH - KEY_1 + 2, "US keyboard");
	_Static_assert(sizeof(plain) == sizeof(upper), "shifted keyboard");
	if (e->type != EV_KEY)
		return;
	if (e->code == KEY_LEFTSHIFT || e->code == KEY_RIGHTSHIFT) {
		unsigned mask = e->code == KEY_LEFTSHIFT ? 1 : 2;
		*shift = e->value ? *shift | mask : *shift & ~mask;
		return;
	}
	if (!e->value)
		return;
	if (e->code == KEY_SPACE)
		BasicKey(b, ' ');
	else if (e->code == KEY_KPENTER)
		BasicKey(b, '\n');
	else if (e->code >= KEY_1 && e->code <= KEY_SLASH && e->code != KEY_LEFTCTRL)
		BasicKey(b, (*shift ? upper : plain)[e->code - KEY_1]);
}

static uint16_t *OpenTv(void)
{
	struct fb_fix_screeninfo f;
	struct fb_var_screeninfo v;
	int fd = open("/dev/fb1", O_RDWR);
	if (fd < 0)
		return MAP_FAILED;
	if (ioctl(fd, FBIOGET_FSCREENINFO, &f) || ioctl(fd, FBIOGET_VSCREENINFO, &v) ||
	    strncmp(f.id, "epass-tv", sizeof(f.id)) || f.line_length != 1440 ||
	    f.smem_len < BYTES || v.xres != 720 || v.yres != 576 || v.bits_per_pixel != 16 ||
	    v.red.offset != 11 || v.green.offset != 5 || v.blue.offset != 0) {
		close(fd);
		errno = ENODEV;
		return MAP_FAILED;
	}
	void *p = mmap(NULL, BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	close(fd);
	return p;
}

static int Preview(struct Basic *b, const char *option)
{
	int ch;
	while ((ch = getchar()) != EOF)
		BasicKey(b, ch);
	if (!strcmp(option, "--text")) {
		for (int y = 0; y < ROWS; y++)
			printf("%.*s\n", COLS, b->cells[y]);
	} else if (!strcmp(option, "--ppm")) {
		uint16_t *pixels = malloc(BYTES);
		if (!pixels)
			return 1;
		BasicDraw(b, pixels, true);
		puts("P6\n720 576\n255");
		for (int i = 0; i < PIXELS; i++) {
			unsigned c = pixels[i];
			putchar((c >> 11) * 255 / 31);
			putchar(((c >> 5) & 63) * 255 / 63);
			putchar((c & 31) * 255 / 31);
		}
		free(pixels);
	} else {
		fprintf(stderr, "usage: tv-basic [--text|--ppm]\n");
		return 2;
	}
	return ferror(stdout) != 0;
}

int main(int argc, char **argv)
{
	struct Basic b;
	struct stat st;
	bool cursor = true;
	unsigned shift = 0;
	BasicBoot(&b);
	if (argc > 1)
		return Preview(&b, argv[1]);

	uint16_t *pixels = OpenTv();
	if (pixels == MAP_FAILED) {
		perror("tv-basic /dev/fb1");
		return 1;
	}
	if (mkfifo(FIFO, 0600) && errno != EEXIST) {
		perror(FIFO);
		return 1;
	}
	struct pollfd fds[] = {
		{open(FIFO, O_RDWR | O_NONBLOCK | O_NOFOLLOW), POLLIN, 0},
		{-1, POLLIN, 0}
	};
	if (fstat(fds[0].fd, &st) || !S_ISFIFO(st.st_mode))
		return 1;
	BasicDraw(&b, pixels, true);
	for (;;) {
		if (fds[1].fd < 0)
			fds[1].fd = FindKeyboard();
		int n = poll(fds, 2, 500);
		if (n < 0) {
			if (errno == EINTR)
				continue;
			return 1;
		}
		if (!n) {
			cursor = !cursor;
			BasicCursor(&b, pixels, cursor);
			continue;
		}
		char before[ROWS][COLS];
		memcpy(before, b.cells, sizeof(before));
		before[b.y][b.x] = 0; /* erase the old cursor too */
		if (fds[0].revents & POLLIN) {
			unsigned char data[256];
			ssize_t len = read(fds[0].fd, data, sizeof(data));
			for (ssize_t i = 0; i < len; i++)
				BasicKey(&b, data[i]);
		}
		if (fds[1].revents & POLLIN) {
			struct input_event events[32];
			ssize_t len = read(fds[1].fd, events, sizeof(events));
			for (int i = 0; i < len / (int)sizeof(events[0]); i++)
				KeyEvent(&b, &events[i], &shift);
		}
		if (fds[1].revents & (POLLHUP | POLLERR | POLLNVAL)) {
			close(fds[1].fd);
			fds[1].fd = -1;
			shift = 0;
		}
		cursor = true;
		BasicRefresh(&b, pixels, before);
	}
}
