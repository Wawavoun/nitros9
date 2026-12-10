/* mandel.c - floating point demo: the Mandelbrot set in characters.
 *
 *     load /h1/modules/fpo9            (once, see DOC/README)
 *     c3 mandel.c -l=/h1/c3/lib/clibf.l -f=mandel
 *     mandel
 *
 * 64 x 22 characters, up to 30 iterations per point: a few minutes on
 * a 6809, a good way to see the FPO9 package working.
 */
#include <stdio.h>

#define W 64
#define H 22
#define MAXIT 30

char shade[] = " .:-=+*#%@";

main()
{
    double x0, y0, x, y, xx, yy;
    int row, col, it;

    for (row = 0; row < H; row++) {
        y0 = -1.2 + 2.4 * row / (H - 1);
        for (col = 0; col < W; col++) {
            x0 = -2.1 + 2.9 * col / (W - 1);
            x = y = 0;
            for (it = 0; it < MAXIT; it++) {
                xx = x * x;
                yy = y * y;
                if (xx + yy > 4.0)
                    break;
                y = 2 * x * y + y0;
                x = xx - yy + x0;
            }
            putchar(it == MAXIT ? '@' : shade[it % 9]);
        }
        putchar('\n');
    }
    return 0;
}
