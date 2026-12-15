/* SPDX-License-Identifier: MIT */
#include "basic.h"
#include <ctype.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

static void Clear(struct Basic *b)
{
	memset(b->cells, ' ', sizeof(b->cells));
	b->x = b->y = 0;
}

static void Put(struct Basic *b, char ch)
{
	if (ch != '\n') {
		b->cells[b->y][b->x++] = ch;
		if (b->x < COLS)
			return;
	}
	b->x = 0;
	if (++b->y == ROWS) {
		memmove(b->cells[0], b->cells[1], (ROWS - 1) * COLS);
		memset(b->cells[--b->y], ' ', COLS);
	}
}

static void Print(struct Basic *b, const char *s)
{
	while (*s)
		Put(b, *s++);
}

static void Number(struct Basic *b, int32_t value)
{
	char text[16];

	snprintf(text, sizeof(text), "%ld", (long)value);
	Print(b, text);
}

void BasicBoot(struct Basic *b)
{
	memset(b, 0, sizeof(*b));
	Clear(b);
	Print(b, "\n   **** RhodeIsland ePass basic ****\n\n");
	Print(b, "   40 X 25   128 PROGRAM LINES FREE\n\n");
	Print(b, "READY.\n");
}

struct Parser {
	struct Basic *basic;
	const char *p;
	const char *error;
};

static char Peek(struct Parser *s)
{
	while (*s->p == ' ')
		s->p++;
	return *s->p;
}

static bool Match(struct Parser *s, const char *word)
{
	size_t n = strlen(word);

	Peek(s);
	if (strncasecmp(s->p, word, n) || isalpha((unsigned char)s->p[n]))
		return false;
	s->p += n;
	return true;
}

static int32_t Checked(struct Parser *s, int64_t n)
{
	if (n < INT32_MIN || n > INT32_MAX) {
		s->error = "OVERFLOW";
		return 0;
	}
	return n;
}

static int32_t Expression(struct Parser *s);

static int32_t Factor(struct Parser *s)
{
	int c = Peek(s);
	int64_t value = 0;

	if (c == '(') {
		s->p++;
		value = Expression(s);
		if (Peek(s) != ')')
			s->error = "SYNTAX";
		else
			s->p++;
	} else if (c == '-' || c == '+') {
		s->p++;
		value = Factor(s);
		if (c == '-')
			value = -value;
	} else if (isalpha(c)) {
		s->p++;
		value = s->basic->vars[toupper(c) - 'A'];
	} else if (isdigit(c)) {
		while (isdigit((unsigned char)*s->p))
			value = Checked(s, value * 10 + (*s->p++ - '0'));
	} else {
		s->error = "SYNTAX";
	}
	return Checked(s, value);
}

static int32_t Product(struct Parser *s)
{
	int64_t value = Factor(s);

	while (!s->error && (Peek(s) == '*' || Peek(s) == '/')) {
		char op = *s->p++;
		int64_t rhs = Factor(s);

		if (s->error)
			break;
		if (op == '/' && !rhs) {
			s->error = "DIVISION BY ZERO";
			break;
		}
		value = Checked(s, op == '*' ? value * rhs : value / rhs);
	}
	return value;
}

static int32_t Expression(struct Parser *s)
{
	int64_t value = Product(s);

	while (!s->error && (Peek(s) == '+' || Peek(s) == '-')) {
		char op = *s->p++;
		int64_t rhs = Product(s);

		value = Checked(s, op == '+' ? value + rhs : value - rhs);
	}
	return value;
}

static int FindLine(const struct Basic *b, int number)
{
	int i = 0;

	while (i < b->count && b->program[i].number < number)
		i++;
	return i;
}

static const char *Edit(struct Basic *b, int number, const char *text)
{
	int i = FindLine(b, number);
	bool found = i < b->count && b->program[i].number == number;

	if (!*text) {
		if (found) {
			b->count--;
			memmove(&b->program[i], &b->program[i + 1],
				(b->count - i) * sizeof(*b->program));
		}
		return NULL;
	}
	if (!found) {
		if (b->count == MAX_LINES)
			return "OUT OF MEMORY";
		memmove(&b->program[i + 1], &b->program[i],
			(b->count - i) * sizeof(*b->program));
		b->count++;
	}
	b->program[i].number = number;
	strcpy(b->program[i].text, text);
	return NULL;
}

static void Statement(struct Parser *s, int *next)
{
	struct Basic *b = s->basic;
	int n;

	if (Match(s, "REM"))
		return;
	if (Match(s, "PRINT") || Peek(s) == '?') {
		if (*s->p == '?')
			s->p++;
		if (Peek(s) == '"') {
			const char *end = strchr(++s->p, '"');
			if (!end) {
				s->error = "SYNTAX";
				return;
			}
			while (s->p < end)
				Put(b, *s->p++);
			s->p++;
		} else if (Peek(s)) {
			n = Expression(s);
			if (!s->error && !Peek(s))
				Number(b, n);
		}
		if (b->x || !s->error)
			Put(b, '\n');
	} else if (Match(s, "CLS")) {
		Clear(b);
	} else if (next && Match(s, "END")) {
		*next = b->count;
	} else if (next && Match(s, "GOTO")) {
		n = Expression(s);
		if (!s->error) {
			*next = FindLine(b, n);
			if (*next == b->count || b->program[*next].number != n)
				s->error = "UNDEFINED LINE";
		}
	} else {
		Match(s, "LET");
		n = toupper((unsigned char)Peek(s)) - 'A';
		if (n < 0 || n >= 26) {
			s->error = "SYNTAX";
			return;
		}
		s->p++;
		if (Peek(s) != '=') {
			s->error = "SYNTAX";
			return;
		}
		s->p++;
		int32_t val = Expression(s);
		if (!s->error && !Peek(s))
			b->vars[n] = val;
	}
	if (!s->error && Peek(s))
		s->error = "SYNTAX";
}

static void Execute(struct Basic *b)
{
	struct Parser s = { .basic = b, .p = b->input };
	int line = 0;

	if (!Peek(&s))
		return;
	if (isdigit((unsigned char)*s.p)) {
		char *end;
		long number = strtol(s.p, &end, 10);
		s.p = end;
		Peek(&s);
		s.error = number > 63999 ? "LINE NUMBER" : Edit(b, number, s.p);
		if (!s.error)
			return;
	} else if (Match(&s, "RUN") && !Peek(&s)) {
		int pc = 0;
		memset(b->vars, 0, sizeof(b->vars));
		for (unsigned step = 0; pc < b->count && !s.error; step++) {
			line = b->program[pc].number;
			if (step == 10000) {
				s.error = "STEP LIMIT";
				break;
			}
			s.p = b->program[pc++].text;
			Statement(&s, &pc);
		}
	} else if (Match(&s, "LIST") && !Peek(&s)) {
		for (int i = 0; i < b->count; i++) {
			Number(b, b->program[i].number);
			Put(b, ' ');
			Print(b, b->program[i].text);
			Put(b, '\n');
		}
	} else if (Match(&s, "NEW") && !Peek(&s)) {
		b->count = 0;
		memset(b->vars, 0, sizeof(b->vars));
	} else if (Match(&s, "HELP") && !Peek(&s)) {
		Print(b, "PRINT  LET  CLS  LIST  RUN  NEW\n");
		Print(b, "GOTO   REM  END  + - * / ( )\n");
		Print(b, "10 PRINT \"HELLO\"\n20 PRINT 6*7\nRUN\n");
	} else {
		s.p = b->input;
		Statement(&s, NULL);
	}
	if (s.error) {
		Put(b, '?');
		Print(b, s.error);
		Print(b, " ERROR");
		if (line) {
			Print(b, " IN ");
			Number(b, line);
		}
		Put(b, '\n');
	}
	Print(b, "READY.\n");
}

void BasicKey(struct Basic *b, unsigned char key)
{
	bool skip = key == '\n' && b->cr;
	b->cr = key == '\r';
	if (skip)
		return;
	if (key == '\n' || key == '\r') {
		b->input[b->used] = 0;
		Put(b, '\n');
		Execute(b);
		b->used = 0;
	} else if (key == 8 || key == 127) {
		if (b->used) {
			b->used--;
			if (!b->x) {
				b->x = COLS;
				b->y--;
			}
			b->cells[b->y][--b->x] = ' ';
		}
	} else if (key >= 32 && key <= 126 && b->used < INPUT_SIZE - 1) {
		b->input[b->used++] = key;
		Put(b, key);
	}
}
