/* SPDX-License-Identifier: MIT */
#ifndef EPASS_TV_BASIC_H
#define EPASS_TV_BASIC_H
#include <stdbool.h>
#include <stdint.h>

#define COLS 40
#define ROWS 25
#define MAX_LINES 128
#define INPUT_SIZE 96

struct SourceLine {
	int number;
	char text[INPUT_SIZE];
};

struct Basic {
	char cells[ROWS][COLS];
	int x, y;
	char input[INPUT_SIZE];
	int used;
	int count;
	struct SourceLine program[MAX_LINES];
	int32_t vars[26];
	bool cr;
};

void BasicBoot(struct Basic *b);
void BasicKey(struct Basic *b, unsigned char key);
void BasicDraw(const struct Basic *b, uint16_t *pixels, bool cursor);
void BasicCursor(const struct Basic *b, uint16_t *pixels, bool cursor);
void BasicRefresh(const struct Basic *b, uint16_t *pixels, const char before[ROWS][COLS]);
#endif
