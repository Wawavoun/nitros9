/* sieve.c - integer test: the Byte magazine sieve of Eratosthenes.
 *
 *     c3 sieve.c -f=sieve
 *     sieve          (10 passes, 1899 primes each)
 *     sieve 50       (50 passes, to time it with a watch)
 */
#include <stdio.h>

#define SIZE 8190

char flags[SIZE + 1];

main(argc, argv)
int argc;
char **argv;
{
    int i, k, prime, count, iter, passes;

    passes = 10;
    if (argc > 1)
        passes = atoi(argv[1]);
    printf("%d passes\n", passes);
    for (iter = 1; iter <= passes; iter++) {
        count = 0;
        for (i = 0; i <= SIZE; i++)
            flags[i] = 1;
        for (i = 0; i <= SIZE; i++) {
            if (flags[i]) {
                prime = i + i + 3;
                for (k = i + prime; k <= SIZE; k += prime)
                    flags[k] = 0;
                count++;
            }
        }
    }
    printf("%d primes (expected 1899)\n", count);
    return 0;
}
