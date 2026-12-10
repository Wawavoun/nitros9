/* wc.c - files and arguments test: count lines, words and characters.
 *
 *     c3 wc.c -f=wc
 *     wc wc.c sieve.c        (one line per file, then the total)
 *     list wc.c ! wc         (no file: reads the standard input)
 */
#include <stdio.h>

long tl, tw, tc;

count(fp, name)
FILE *fp;
char *name;
{
    int c, inword;
    long l, w, n;

    l = w = n = 0;
    inword = 0;
    while ((c = getc(fp)) != EOF) {
        n++;
        if (c == '\n' || c == '\r')     /* OS-9 ends lines with CR */
            l++;
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r')
            inword = 0;
        else if (!inword) {
            inword = 1;
            w++;
        }
    }
    printf("%8ld%8ld%8ld  %s\n", l, w, n, name);
    tl += l;
    tw += w;
    tc += n;
}

main(argc, argv)
int argc;
char **argv;
{
    FILE *fp;
    int i, err;

    err = 0;
    if (argc < 2) {
        count(stdin, "");
        return 0;
    }
    for (i = 1; i < argc; i++) {
        if ((fp = fopen(argv[i], "r")) == NULL) {
            fprintf(stderr, "wc: can't open %s\n", argv[i]);
            err = 1;
            continue;
        }
        count(fp, argv[i]);
        fclose(fp);
    }
    if (argc > 2)
        printf("%8ld%8ld%8ld  total\n", tl, tw, tc);
    return err;
}
