/* fpucmp.c - the Am9512 against FPO9, bit by bit.
 *
 *     load /h1/modules/fpo9            (once)
 *     c3 fpucmp.c -l=/h1/c3/lib/clibfpu.l -f=fpucmp
 *     fpucmp [count] [seed]            random pairs, 500 by default
 *
 * Every pair goes through + - * / with the chip, then with FPO9 alone.
 * "last bit" counts results that differ by one unit in the last of the 53
 * bits: rounding, not an error. "WRONG" is anything more.
 */
#include <stdio.h>

extern char _fpuok;             /* 0 = the library uses FPO9 only */

unsigned rs;

int rnd()
{
    rs = rs * 25173 + 13849;
    return (rs >> 8) & 255;
}

/* random double, exponent 2^-e to 2^e */
mkdbl(p, e)
char *p;
int e;
{
    int i, x;

    for (i = 0; i < 8; i++)
        p[i] = rnd();
    x = 1023 - e + (rnd() * 256 + rnd() & 0x7fff) % (2 * e);
    p[0] = (p[0] & 0x80) | (x >> 4);
    p[1] = (p[1] & 15) | (x << 4);
    if ((rnd() & 3) == 0)       /* short numbers: exact results, ties */
        for (i = 3; i < 8; i++)
            p[i] = 0;
}

/* distance in the last place: 0, 1, or 2 for more */
int dist(a, b)
char *a, *b;
{
    int i, d;

    d = 0;
    for (i = 0; i < 8; i++) {
        d = d * 256 + (a[i] & 255) - (b[i] & 255);
        if (d > 1 || d < -1)
            return 2;
    }
    return d != 0;
}

hex(p)
char *p;
{
    int i;

    for (i = 0; i < 8; i++)
        printf("%02x", p[i] & 255);
}

double calc(k, a, b)
int k;
double a, b;
{
    switch (k) {
    case 0: return a + b;
    case 1: return a - b;
    case 2: return a * b;
    }
    return a / b;
}

main(argc, argv)
int argc;
char **argv;
{
    double a, b, r, s;
    int i, k, n, d, wide, last[4], bad[4];

    n = argc > 1 ? atoi(argv[1]) : 500;
    rs = argc > 2 ? atoi(argv[2]) : 1;
    if (!_fpuok) {
        printf("No Am9512 found: the library uses FPO9\n");
        return 1;
    }
    for (k = 0; k < 4; k++)
        last[k] = bad[k] = 0;
    for (i = 0; i < n; i++) {
        wide = (i & 7) == 7 ? 1000 : 30;
        mkdbl(&a, wide);
        mkdbl(&b, wide);
        for (k = 0; k < 4; k++) {
            _fpuok = 1;
            r = calc(k, a, b);
            _fpuok = 0;
            s = calc(k, a, b);
            _fpuok = 1;
            d = dist(&r, &s);
            if (d == 1)
                last[k]++;
            if (d > 1) {
                if (bad[k]++ < 3) {
                    hex(&a);
                    printf(" %c ", "+-*/"[k]);
                    hex(&b);
                    printf("\n  Am9512 ");
                    hex(&r);
                    printf("  FPO9 ");
                    hex(&s);
                    printf("\n");
                }
            }
        }
    }
    printf("%d pairs    same  last bit  WRONG\n", n);
    d = 0;
    for (k = 0; k < 4; k++) {
        printf("  %c      %6d  %6d  %6d\n", "+-*/"[k],
            n - last[k] - bad[k], last[k], bad[k]);
        d += bad[k];
    }
    printf(d ? "*** ERRORS\n" : "ALL OK\n");
    return 0;
}
