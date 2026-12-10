/* fptest.c - floating point test (FPO9, the MC6839 package).
 *
 *     load /h1/modules/fpo9            (once, see DOC/README)
 *     c3 fptest.c -l=/h1/c3/lib/clibf.l -f=fptest
 *     fptest
 *
 * Each line prints the result and the value it should have.
 */
#include <stdio.h>
#include <math.h>

show(name, got, want)
char *name;
double got, want;
{
    double d;

    d = got - want;
    if (d < 0)
        d = -d;
    printf("%-14s %14.8f  expected %14.8f  %s\n", name, got, want,
           d < 1e-6 ? "ok" : "WRONG");
}

main()
{
    double a, b, s, pi;
    int i;

    a = 1.5;
    b = 0.25;
    show("1.5 + 0.25", a + b, 1.75);
    show("1.5 - 0.25", a - b, 1.25);
    show("1.5 * 0.25", a * b, 0.375);
    show("1.5 / 0.25", a / b, 6.0);
    show("(double)7/3", (double)7 / 3, 2.33333333);
    i = 2.75 * 4;
    printf("%-14s %14d  expected %14d  %s\n", "(int)(2.75*4)", i, 11,
           i == 11 ? "ok" : "WRONG");

    show("sqrt(2)", sqrt(2.0), 1.41421356);
    show("exp(1)", exp(1.0), 2.71828183);
    show("log(10)", log(10.0), 2.30258509);
    show("pow(2,10)", pow(2.0, 10.0), 1024.0);

    pi = 4.0 * atan(1.0);
    show("4*atan(1)", pi, 3.14159265);
    show("sin(pi/6)", sin(pi / 6), 0.5);
    show("cos(pi/3)", cos(pi / 3), 0.5);

    /* pi from the Leibniz series: slow on purpose, about 2000 divisions */
    s = 0;
    for (i = 0; i < 2000; i++)
        s += (i & 1 ? -4.0 : 4.0) / (2 * i + 1);
    show("Leibniz 2000", s, 3.14109265);

    printf("printf %%e: %e   %%g: %g\n", 12345.678, 0.000125);
    return 0;
}
